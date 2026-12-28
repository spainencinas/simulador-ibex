// Cambio de un valor que ha perdido fuerza por otro que la tiene (con la cartera llena).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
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
    expect(avisos.first.titulo, 'Cambio Repsol por Inditex');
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

  test('si está puesto que solo lo proponga, avisa una vez al día y no vende', () {
    final c = llena(rotacion: 'avisar');
    final avisos = motor.probarRotacion(c, Mercado.espana, analisis, ahora);
    expect(c.posiciones, hasLength(1));
    expect(c.operaciones, isEmpty);
    expect(avisos.single.titulo, 'Propongo cambiar Repsol por Inditex');
    expect(motor.probarRotacion(c, Mercado.espana, analisis, ahora), isEmpty);
    expect(Cartera.fromJson(c.toJson()).rotacion, 'avisar');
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
