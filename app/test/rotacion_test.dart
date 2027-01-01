// Cambio de un valor que ha perdido fuerza por otro que la tiene (con la cartera llena).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';

Posicion repsol({int sesiones = 6}) => Posicion(
      simbolo: 'REP.MC',
      empresa: 'Repsol',
      fechaSenal: DateTime(2026, 10, 29),
      fechaEntrada: DateTime(2026, 10, 30),
      entrada: 14.0,
      stopInicial: 13.4,
      objetivo: 16.4,
      coste: 1401,
      puntuacion: 6,
      acciones: 100,
      condiciones: const {},
      motivos: const [],
      stop: 13.4,
      ultimoPrecio: 14.1,
    )..sesiones = sesiones;

Map<String, dynamic> valor(String s, String e, double punt, double cierre) =>
    {'simbolo': s, 'empresa': e, 'punt': punt, 'cierre': cierre};

void main() {
  late Motor motor;
  final ahora = DateTime(2026, 11, 10, 18);
  setUp(() => motor = Motor(Almacen(Directory.systemTemp.createTempSync('rotacion').path)));

  Cartera llena({int sesiones = 6, String rotacion = 'vender'}) =>
      Cartera(capitalInicial: 2000, importePorOperacion: 2000, maxOperaciones: 1, caja: 599)
        ..rotacion = rotacion
        ..posiciones.add(repsol(sesiones: sesiones));
  final analisis = [
    valor('ITX.MC', 'Inditex', 7.0, 50),
    valor('IBE.MC', 'Iberdrola', 5.0, 18),
    valor('REP.MC', 'Repsol', 3.0, 14.2),
  ];

  test('vende lo que ha perdido fuerza para dejar sitio a otro con más', () {
    final c = llena();
    expect(c.umbral, umbralInicial);
    final avisos = motor.probarRotacion(c, Mercado.espana, analisis, ahora);
    expect(c.posiciones, isEmpty);
    expect(c.operaciones.single.motivoSalida, Motor.motivoSinFuerza);
    expect(c.caja, greaterThan(599 + 1400));
    expect(avisos.first.titulo, 'Vendo Repsol para comprar Inditex');
    expect(avisos.first.texto, contains('Primero la venta'));
    expect(avisos.first.texto, contains('se compró con 6.0 puntos y hoy tiene 3.0'));
    expect(avisos.first.texto, contains('no ha dado más que esperar'));
    expect(avisos.last.titulo, startsWith('Vendido con ganancia: Repsol'));
    expect(c.rotaciones.single['s'], 'REP.MC');
    expect(c.rotaciones.single['por'], 'Inditex');
    // Se guarda y se lee
    final copia = Cartera.fromJson(c.toJson());
    expect(copia.rotacion, 'vender');
    expect(copia.rotaciones.single['p'], 14.2);
  });

  test('con la bolsa cerrada: orden de venta para la apertura y la compra, después', () {
    final c = llena();
    final noche = DateTime(2026, 11, 10, 22); // martes, bolsa cerrada
    final tras = DateTime(2026, 11, 10);
    final avisos = motor.probarRotacion(c, Mercado.espana, analisis, noche, tras: tras);
    expect(avisos.single.titulo, 'Orden de venta: Repsol, para comprar Inditex');
    expect(avisos.single.texto, contains('se vende en la apertura de la próxima sesión'));
    // Sigue en cartera, pero su sitio ya cuenta como libre para la orden de compra
    expect(c.posiciones.single.enVenta, isTrue);
    expect(c.operaciones, isEmpty);
    expect(c.ocupadas, 0);
    expect(c.huecos, 1);
    expect(c.caja, 599);
    // No se ordena dos veces
    expect(motor.probarRotacion(c, Mercado.espana, analisis, noche, tras: tras), isEmpty);
    // Se guarda y se lee
    final copia = Cartera.fromJson(c.toJson());
    expect(copia.posiciones.single.cambioTras, tras);
    expect(copia.posiciones.single.cambioPor, 'Inditex');
    // Sin sesión nueva no se vende
    Serie velas(List<Vela> v) => Serie('REP.MC', v, const []);
    final hasta = [Vela(tras, 14.0, 14.3, 13.9, 14.2, 1000)];
    expect(motor.probarVentasProgramadas(c, {'REP.MC': velas(hasta)}, noche), isEmpty);
    expect(c.posiciones, hasLength(1));
    // Al abrir la sesión siguiente se vende a la apertura
    final abre = [...hasta, Vela(DateTime(2026, 11, 11), 14.5, 14.6, 14.4, 14.55, 500)];
    final venta = motor.probarVentasProgramadas(
        c, {'REP.MC': velas(abre)}, DateTime(2026, 11, 11, 9, 10));
    expect(venta.single.titulo, startsWith('Vendido con ganancia: Repsol'));
    expect(c.posiciones, isEmpty);
    expect(c.operaciones.single.motivoSalida, Motor.motivoSinFuerza);
    expect(c.operaciones.single.salida, closeTo(14.5 * (1 - Riesgo.deslizamiento), 1e-9));
    expect(c.caja, greaterThan(599 + 1400));
    expect(c.rotaciones.single['p'], 14.5);
    expect(c.rotaciones.single['por'], 'Inditex');
  });

  test('si está puesto que solo lo proponga, avisa una vez al día y no vende', () {
    final c = llena(rotacion: 'avisar');
    final avisos = motor.probarRotacion(c, Mercado.espana, analisis, ahora);
    expect(c.posiciones, hasLength(1));
    expect(c.operaciones, isEmpty);
    expect(avisos.single.titulo, 'Propongo cambiar Repsol por Inditex');
    expect(motor.probarRotacion(c, Mercado.espana, analisis, ahora), isEmpty);
    expect(Cartera.fromJson(c.toJson()).rotacion, 'avisar');
  });

  test('con la cartera completa, el dinero libre da para una compra más', () {
    // Completa y con poco dinero: no cabe nada
    expect(llena().huecos, 0);
    // Completa, pero queda libre más de media operación: cabe una más
    final conDinero = llena()..caja = 1200;
    expect(conDinero.huecos, 1);
    // Ese dinero ya está comprometido en una orden puesta
    conDinero.maxOperaciones = 2;
    expect(conDinero.huecos, 1);
    final justo = llena()..caja = 999;
    expect(justo.huecos, 0);
  });

  test('no cambia nada si no toca', () {
    // Apagado
    expect(motor.probarRotacion(llena(rotacion: 'no'), Mercado.espana, analisis, ahora), isEmpty);
    // Recién comprado
    final nueva = llena(sesiones: Riesgo.rotarDesde - 1);
    expect(motor.probarRotacion(nueva, Mercado.espana, analisis, ahora), isEmpty);
    expect(nueva.posiciones, hasLength(1));
    // Sigue teniendo fuerza (por encima del umbral)
    final fuerte = [valor('ITX.MC', 'Inditex', 7.0, 50), valor('REP.MC', 'Repsol', 5.0, 14.2)];
    expect(motor.probarRotacion(llena(), Mercado.espana, fuerte, ahora), isEmpty);
    // Nadie esperando con puntos para comprar
    final nadie = [valor('ITX.MC', 'Inditex', 4.0, 50), valor('REP.MC', 'Repsol', 3.0, 14.2)];
    expect(motor.probarRotacion(llena(), Mercado.espana, nadie, ahora), isEmpty);
    // Hay sitio libre: el otro entra sin vender nada
    final conSitio = llena()..maxOperaciones = 2;
    expect(motor.probarRotacion(conSitio, Mercado.espana, analisis.take(1).toList() + [analisis.last], ahora),
        isEmpty);
    expect(conSitio.posiciones, hasLength(1));
    // Es de otra bolsa
    expect(motor.probarRotacion(llena(), Mercado.eeuu, [valor('NVDA', 'Nvidia', 8.0, 150)], ahora),
        isEmpty);
    // Una cartera guardada antes de esta versión: por defecto, vender
    final vieja = llena().toJson()..remove('rotacion');
    expect(Cartera.fromJson(vieja).rotacion, 'vender');
  });
}
