// Las reglas de la 0.7.8:
//  - el objetivo (precio de venta) sube mientras el valor sigue con buen ritmo;
//  - cumplido el plazo, la operación sigue mientras vaya ganando;
//  - desde que gana cuatro veces lo arriesgado, el stop sube más deprisa;
//  - «Compradas por mí»: lo que el usuario compra de verdad se sigue con las mismas
//    reglas, pero la app no vende por él: avisa con alarma.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/servicios/notificaciones.dart' show enOrdenDeAviso;
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/operacion.dart';
import 'package:simulador_ibex/ui/reales.dart';

void main() {
  final lunes = DateTime(2026, 12, 14);
  final martes = DateTime(2026, 12, 15);
  final miercoles = DateTime(2026, 12, 16);
  final jueves = DateTime(2026, 12, 17);
  final viernes = DateTime(2026, 12, 18);
  // Horas de Madrid de esa semana de diciembre de 2026 (una hora menos en UTC)
  DateTime madrid(int dia, int hora, [int minuto = 0]) =>
      DateTime.utc(2026, 12, dia, hora - 1, minuto);

  late Almacen al;
  late Motor motor;

  /// Una serie plana: 320 sesiones cerrando a 10,00 hasta el lunes, y luego [despues].
  Serie plana(String simbolo, [List<Vela> despues = const []]) {
    final fechas = <DateTime>[];
    var d = lunes;
    while (fechas.length < 320) {
      if (d.weekday <= 5) fechas.add(d);
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return Serie(simbolo, [
      for (final f in fechas.reversed) Vela(f, 10.0, 10.01, 9.99, 10.0, 400000),
      ...despues,
    ], []);
  }

  void poner(String simbolo, [List<Vela> despues = const []]) =>
      al.guardarSerie(plana(simbolo, despues));

  Vela vela(DateTime dia, double apertura, double maximo, double minimo, double cierre) =>
      Vela(dia, apertura, maximo, minimo, cierre, 300000);

  /// Comprada el lunes a 10,00 con el stop en 9,70 (arriesga 0,30) y el objetivo en
  /// 11,20 (cuatro veces lo arriesgado), con las reglas de la 0.7.8.
  Posicion posicion({int sesiones = 1, bool movil = true, double stop = 9.7}) => Posicion(
        simbolo: 'SAN.MC',
        empresa: 'Banco Santander',
        fechaSenal: DateTime(2026, 12, 11),
        fechaEntrada: lunes,
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 11.2,
        coste: 200 * 10.0 * 1.001,
        puntuacion: 6,
        acciones: 200,
        condiciones: const {'tendencia_alcista': true},
        motivos: const ['+ Tendencia de fondo alcista'],
        stop: stop,
        ultimoPrecio: 10.0,
        sesiones: sesiones,
        ultimaRevisada: lunes,
        maxSesiones: Riesgo.sesionesMaximas,
        objetivoMovil: movil,
      );

  Cartera cartera() =>
      Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);

  setUp(() {
    al = Almacen(Directory.systemTemp.createTempSync('reglas078').path);
    motor = Motor(al);
    poner('^IBEX');
  });

  group('la regla', () {
    double stop(double cierre) =>
        stopDeSeguimiento(entrada: 10.0, stopInicial: 9.7, stopActual: 9.7, cierre: cierre);

    test('hasta ganar cuatro veces lo arriesgado el stop sube la mitad, como antes', () {
      expect(stop(10.60), 10.15);
      expect(stop(10.90), 10.30);
      expect(stop(11.19), 10.42);
      expect(stop(11.20), 10.45);
    });

    test('desde ahí sube tres cuartos de lo que suba el valor', () {
      expect(stop(11.26), 10.48);
      expect(stop(11.50), 10.66); // sube 0,30 más: el stop, casi 0,225 (escalones de 0,03)
      expect(stop(12.10), 11.11);
      expect(stop(13.00), 11.80);
      expect(
          stopDeSeguimiento(
              entrada: 100.004, stopInicial: 95.004, stopActual: 95.004, cierre: 130.0, usd: true),
          114.5);
    });

    test('el objetivo queda a tres veces lo arriesgado del cierre, en escalones de medio', () {
      double objetivo(double cierre) =>
          nivelDeObjetivo(entrada: 10.0, stopInicial: 9.7, cierre: cierre);
      expect(objetivo(10.20), closeTo(11.05, 1e-9));
      expect(objetivo(10.31), closeTo(11.20, 1e-9));
      expect(objetivo(10.45), closeTo(11.35, 1e-9));
      expect(objetivo(10.47), closeTo(11.35, 1e-9));
      expect(objetivo(10.62), closeTo(11.50, 1e-9));
      expect(objetivo(12.00), closeTo(12.85, 1e-9));
    });

    test('la revisión de cada cierre', () {
      RevisionAlCierre revisar(double cierre,
              {double stop = 9.7,
              double objetivo = 11.2,
              int sesiones = 2,
              bool conRitmo = true,
              bool movil = true}) =>
          revisarAlCierre(
              entrada: 10.0,
              stopInicial: 9.7,
              stop: stop,
              objetivo: objetivo,
              cierre: cierre,
              sesiones: sesiones,
              plazo: 40,
              conRitmo: conRitmo,
              movil: movil);
      // Con buen ritmo suben el stop y el objetivo; sin él, solo el stop
      var r = revisar(10.45);
      expect([r.vender, r.stop, r.objetivo], [false, 10.06, 11.35]);
      r = revisar(10.45, conRitmo: false);
      expect([r.vender, r.stop, r.objetivo], [false, 10.06, 11.2]);
      r = revisar(10.62, stop: 10.06, objetivo: 11.35, sesiones: 4);
      expect([r.vender, r.stop, r.objetivo], [false, 10.15, 11.5]);
      // El objetivo nunca baja
      r = revisar(10.20, objetivo: 11.5);
      expect(r.objetivo, 11.5);
      // Cumplido el plazo: sigue si va ganando; si no, vende
      expect(revisar(10.02, sesiones: 40).vender, isFalse);
      expect(revisar(9.98, sesiones: 41).vender, isTrue);
      expect(revisar(10.0, sesiones: 40).vender, isTrue);
      // Sin las reglas nuevas (operaciones de antes, subidas fuertes, noticias): plazo fijo
      expect(revisar(10.02, sesiones: 40, movil: false).vender, isTrue);
      r = revisar(10.45, movil: false);
      expect([r.vender, r.stop, r.objetivo], [false, 10.06, 11.2]);
      // Y como mucho hasta el tope de sesiones, aunque vaya ganando
      expect(revisar(10.9, stop: 10.2, objetivo: 12.0, sesiones: 119).vender, isFalse);
      expect(revisar(10.9, stop: 10.2, objetivo: 12.0, sesiones: 120).vender, isTrue);
    });

    test('buen ritmo: cierra sobre su media de 14 sesiones y esa media sube', () {
      final s = plana('X', [
        vela(martes, 10.0, 10.5, 10.0, 10.45),
        vela(miercoles, 10.4, 10.45, 9.9, 9.95),
      ]);
      final ind = Indicadores.de(s);
      final n = s.velas.length;
      expect(sigueConRitmo(s, ind, n - 3), isFalse); // lunes: plana, no sube
      expect(sigueConRitmo(s, ind, n - 2), isTrue); // martes: sube con fuerza
      expect(sigueConRitmo(s, ind, n - 1), isFalse); // miércoles: cierra bajo su media
    });
  });

  group('en el simulador', () {
    test('el objetivo sube con el valor, avisa y queda en el historial', () async {
      // Martes: cierra a 10,45. Stop de 9,70 a 10,06 y objetivo de 11,20 a 11,35
      final v2 = vela(martes, 10.05, 10.50, 10.02, 10.45);
      poner('SAN.MC', [v2]);
      final c = cartera()..posiciones.add(posicion());
      var avisos = await motor.probarOrdenes(c, madrid(15, 18));
      var p = c.posiciones.single;
      expect(p.stop, 10.06);
      expect(p.objetivo, 11.35);
      expect(p.objetivoInicial, 11.2);
      expect(p.objetivoSubido, isTrue);
      expect(p.cambiosObjetivo.single.fecha, martes);
      expect(p.cambiosObjetivo.single.stop, 11.35);
      expect(avisos.single.tipo, 'subestop');
      expect(avisos.single.titulo, 'Subo el stop y el objetivo de Banco Santander');
      expect(avisos.single.texto, contains('Subo el stop de 9,700 € a 10,060 €.'));
      expect(
          avisos.single.texto,
          endsWith('Y como sigue con buen ritmo (cierra por encima de su media de 14 sesiones, '
              'que va subiendo), subo también el precio de venta de 11,200 € a 11,350 €.'));

      // Miércoles: sube un poco (10,47): ni el stop ni el objetivo llegan al escalón
      final v3 = vela(miercoles, 10.44, 10.50, 10.40, 10.47);
      poner('SAN.MC', [v2, v3]);
      avisos = await motor.probarOrdenes(c, madrid(16, 18));
      expect(c.posiciones.single.stop, 10.06);
      expect(c.posiciones.single.objetivo, 11.35);
      expect(avisos, isEmpty);

      // Jueves: cierra a 10,62: stop a 10,15 y objetivo a 11,50
      final v4 = vela(jueves, 10.48, 10.65, 10.45, 10.62);
      poner('SAN.MC', [v2, v3, v4]);
      avisos = await motor.probarOrdenes(c, madrid(17, 18));
      p = c.posiciones.single;
      expect(p.stop, 10.15);
      expect(p.objetivo, 11.5);
      expect(avisos.single.texto, contains('de 11,350 € a 11,500 €'));

      // Se conserva al guardar y volver a abrir
      motor.guardarCartera(c);
      final guardada = motor.cargarCartera().posiciones.single;
      expect(guardada.objetivoMovil, isTrue);
      expect(guardada.objetivo, 11.5);
      expect(guardada.objetivoInicial, 11.2);
      expect([for (final x in guardada.cambiosObjetivo) x.stop], [11.35, 11.5]);
      expect(subidasDelObjetivo(guardada),
          ['15/12 · de 11,200 € a 11,350 €', '17/12 · de 11,350 € a 11,500 €']);
      expect(fraseDelObjetivo(guardada), startsWith('He subido el objetivo 2 veces'));

      // Viernes: llega a 11,55: se vende en el objetivo subido (11,50), no en el inicial
      poner('SAN.MC', [v2, v3, v4, vela(viernes, 10.70, 11.55, 10.68, 11.40)]);
      avisos = await motor.probarOrdenes(c, madrid(18, 12));
      final o = c.operaciones.single;
      expect(o.motivoSalida, 'objetivo alcanzado');
      expect(o.objetivo, 11.5);
      expect(o.objetivoInicial, 11.2);
      expect(o.objetivoSubido, isTrue);
      expect(o.cambiosObjetivo, hasLength(2));
      expect(o.salida, closeTo(11.5 * (1 - Riesgo.deslizamiento), 1e-9));
      motor.guardarCartera(c);
      final cerrada = motor.cargarCartera().operaciones.single;
      expect(cerrada.objetivoInicial, 11.2);
      expect([for (final x in cerrada.cambiosObjetivo) x.stop], [11.35, 11.5]);
    });

    test('las operaciones sin las reglas nuevas conservan su objetivo', () async {
      poner('SAN.MC', [vela(martes, 10.05, 10.50, 10.02, 10.45)]);
      final c = cartera()..posiciones.add(posicion(movil: false));
      final avisos = await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.posiciones.single.stop, 10.06);
      expect(c.posiciones.single.objetivo, 11.2);
      expect(c.posiciones.single.objetivoSubido, isFalse);
      expect(avisos.single.titulo, 'Subo el stop de Banco Santander');
      expect(avisos.single.texto, endsWith('El stop solo sube: nunca lo bajo.'));
      expect(fraseDelObjetivo(c.posiciones.single), startsWith('El objetivo de esta operación es fijo'));
    });

    test('cumplido el plazo, sigue mientras va ganando y se vende cuando deja de ganar', () async {
      // Sesión 40: cierra a 10,02, por encima de la compra: sigue
      final v2 = vela(martes, 10.01, 10.04, 9.98, 10.02);
      poner('SAN.MC', [v2]);
      final c = cartera()..posiciones.add(posicion(sesiones: 39));
      var avisos = await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.operaciones, isEmpty);
      final p = c.posiciones.single;
      expect(p.sesiones, 40);
      expect(p.pasadaDePlazo, isTrue);
      expect(avisos.single.tipo, 'info');
      expect(avisos.single.titulo, 'Mantengo Banco Santander pasado el plazo');
      expect(
          avisos.single.texto,
          contains('Ha cumplido las 40 sesiones de plazo y sigue por encima del precio de compra '
              '(cerró a 10,020 €; la compré a 10,000 €)'));
      expect(fraseDelPlazo(p.sesiones, p.plazo, movil: true),
          startsWith('Lleva 40 sesiones: ha cumplido su plazo de 40 y la mantengo'));

      // Sesión 41: cierra a 9,98, por debajo de la compra: se vende por tiempo
      poner('SAN.MC', [v2, vela(miercoles, 10.01, 10.03, 9.95, 9.98)]);
      avisos = await motor.probarOrdenes(c, madrid(16, 18));
      expect(c.posiciones, isEmpty);
      expect(c.operaciones.single.motivoSalida, 'tiempo máximo');
      expect(c.operaciones.single.sesiones, 41);
    });

    test('sin las reglas nuevas se vende al cumplir el plazo aunque vaya ganando', () async {
      poner('SAN.MC', [vela(martes, 10.01, 10.04, 9.98, 10.02)]);
      final c = cartera()..posiciones.add(posicion(sesiones: 39, movil: false));
      await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.operaciones.single.motivoSalida, 'tiempo máximo');
      expect(c.operaciones.single.sesiones, 40);
    });

    test('como mucho, 120 sesiones', () async {
      poner('SAN.MC', [vela(martes, 10.45, 10.55, 10.30, 10.50)]);
      final c = cartera()..posiciones.add(posicion(sesiones: 119, stop: 10.0));
      await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.operaciones.single.motivoSalida, 'tiempo máximo');
      expect(c.operaciones.single.sesiones, 120);
      expect(c.operaciones.single.acierto, isTrue);
    });

    test('las abiertas con la 0.7.6 o la 0.7.7 por señal técnica pasan a las reglas nuevas', () {
      Map<String, dynamic> vieja(void Function(Map<String, dynamic>) cambiar) {
        final j = posicion().toJson()
          ..remove('movil')
          ..remove('objetivoInicial');
        cambiar(j);
        return j;
      }

      expect(Posicion.fromJson(vieja((_) {})).objetivoMovil, isTrue);
      expect(Posicion.fromJson(vieja((_) {})).objetivoInicial, 11.2);
      expect(Posicion.fromJson(vieja((j) => j['maxSesiones'] = 20)).objetivoMovil, isFalse);
      expect(Posicion.fromJson(vieja((j) => j.remove('maxSesiones'))).objetivoMovil, isFalse);
      expect(Posicion.fromJson(vieja((j) => j['ruptura'] = true)).objetivoMovil, isFalse);
      expect(Posicion.fromJson(vieja((j) => j['origen'] = 'noticia')).objetivoMovil, isFalse);
      // Y lo que se guarda con esta versión se respeta tal cual
      expect(Posicion.fromJson(posicion(movil: false).toJson()).objetivoMovil, isFalse);
    });
  });

  group('compradas por mí', () {
    test('copia el plan de la operación del simulador y avisa con alarma, sin vender', () async {
      poner('SAN.MC');
      var c = cartera()..posiciones.add(posicion());
      motor.guardarCartera(c);
      expect(motor.marcarComprada('SAN.MC', precio: 0, acciones: 150),
          'Pon el precio y el número de acciones.');
      expect(motor.marcarComprada('SAN.MC', precio: 10.10, acciones: 150, ahora: madrid(15, 10)),
          isNull);
      expect(motor.marcarComprada('SAN.MC', precio: 10.10, acciones: 150),
          'Ya la tienes apuntada como comprada.');
      c = motor.cargarCartera();
      var real = c.reales.single;
      expect(real.real, isTrue);
      expect(real.precioReal, 10.10);
      expect(real.precioCompra, 10.10);
      expect(real.acciones, 150);
      expect(real.coste, closeTo(1515.0, 1e-9));
      // El plan es el del simulador: su entrada, su stop y su objetivo
      expect([real.entrada, real.stopInicial, real.stop, real.objetivo], [10.0, 9.7, 9.7, 11.2]);
      expect(real.objetivoMovil, isTrue);
      expect(c.avisos.first.titulo, 'Apuntada como comprada: Banco Santander');
      expect(c.avisos.first.texto, contains('150 acciones a 10,100 € (1.515,00 €)'));
      expect(c.invertidoReal, closeTo(1515.0, 1e-9));
      expect(c.caja, 10000); // no toca el dinero de la cartera simulada

      // Martes: cierra a 10,45: alarma para subir el stop y el precio de venta
      final v2 = vela(martes, 10.05, 10.50, 10.02, 10.45);
      poner('SAN.MC', [v2]);
      var avisos = await motor.probarOrdenes(c, madrid(15, 18));
      expect([for (final a in avisos) a.tipo], ['subestop', 'alarma']);
      expect(avisos.last.titulo,
          'SUBE EL STOP de Banco Santander a 10,060 € y la venta a 11,350 €');
      expect(avisos.last.texto, contains('Tu compra de Banco Santander cerró a 10,450 €.'));
      expect(avisos.last.texto, contains('el stop pasa de 9,700 € a 10,060 €'));
      expect(avisos.last.texto, contains('el precio de venta pasa de 11,200 € a 11,350 €'));
      real = c.reales.single;
      expect([real.stop, real.objetivo], [10.06, 11.35]);

      // Miércoles: baja a 10,00 y toca el stop (10,06). El simulador vende; la comprada
      // de verdad no se vende sola: alarma de venta y se queda pendiente
      final v3 = vela(miercoles, 10.40, 10.42, 10.00, 10.05);
      poner('SAN.MC', [v2, v3]);
      avisos = await motor.probarOrdenes(c, madrid(16, 11));
      expect(c.posiciones, isEmpty);
      expect(c.operaciones.single.motivoSalida, 'stop subido');
      real = c.reales.single;
      expect(real.tocaVender, isTrue);
      expect(real.ventaMotivo, 'stop subido');
      expect(real.ventaPrecio, 10.06);
      expect(real.ventaFecha, miercoles);
      final alarma = avisos.singleWhere((a) => a.tipo == 'alarma');
      expect(alarma.titulo, 'VENDE Banco Santander: ha tocado el stop');
      expect(alarma.texto,
          contains('Tu compra de Banco Santander (150 acciones a 10,100 €): ha tocado el stop '
              '(10,060 €, sesión del 16/12/2026).'));
      expect(alarma.texto, contains('Según las reglas del simulador, toca vender.'));

      // En el análisis siguiente no repite la alarma...
      avisos = await motor.probarOrdenes(c, madrid(16, 12));
      expect(avisos, isEmpty);
      expect(c.reales.single.ultimoPrecio, 10.05);
      // ...pero al día siguiente, si sigue sin vender, la recuerda una vez
      avisos = await motor.probarOrdenes(c, madrid(17, 16));
      expect(avisos.single.tipo, 'alarma');
      expect(avisos.single.titulo, 'SIGUE PENDIENTE: vende Banco Santander: ha tocado el stop');
      avisos = await motor.probarOrdenes(c, madrid(17, 17));
      expect(avisos, isEmpty);

      // Apunta la venta: pasa a sus operaciones de verdad con su resultado
      motor.guardarCartera(c);
      expect(motor.marcarVendida('SAN.MC', precio: 0), 'Pon el precio al que has vendido.');
      expect(motor.marcarVendida('SAN.MC', precio: 10.04, ahora: madrid(17, 17, 30)), isNull);
      c = motor.cargarCartera();
      expect(c.reales, isEmpty);
      final o = c.operacionesReales.single;
      expect(o.real, isTrue);
      expect(o.entrada, 10.10);
      expect(o.salida, 10.04);
      expect(o.acciones, 150);
      expect(o.resultadoEur, closeTo(150 * 10.04 - 1515.0, 1e-9));
      expect(o.motivoSalida, 'stop subido');
      expect(o.fechaSalida, jueves);
      expect(c.avisos.first.titulo, 'Apuntada como vendida: Banco Santander');
      expect(c.avisos.first.texto, contains('Resultado: −9,00 € (−0,59 %)'));
      expect(motor.marcarVendida('SAN.MC', precio: 10.04), 'No la tengo apuntada como comprada.');
    });

    test('con solo la orden de compra, usa el stop de la orden', () async {
      // Martes a media sesión: ha bajado a 9,95 y está en 10,02
      poner('SAN.MC', [vela(martes, 10.0, 10.05, 9.95, 10.02)]);
      final c = cartera()
        ..ordenes.add(Orden(
          simbolo: 'SAN.MC',
          empresa: 'Banco Santander',
          fechaSenal: lunes,
          validaDesde: martes,
          atr: 0.15,
          puntuacion: 6,
          precioReferencia: 10.0,
          entrada: 9.90,
          stop: 9.60,
          objetivo: 11.10,
          condiciones: const {'tendencia_alcista': true},
          motivos: const ['+ Tendencia de fondo alcista'],
        ))
        ..vigiladas.add('SAN.MC');
      motor.guardarCartera(c);
      expect(motor.marcarComprada('SAN.MC', precio: 10.02, acciones: 100, ahora: madrid(15, 11)),
          isNull);
      final d = motor.cargarCartera();
      final real = d.reales.single;
      // El objetivo, a cuatro veces lo arriesgado desde el precio que ha pagado
      expect([real.entrada, real.stopInicial, real.objetivo], [10.02, 9.60, 11.70]);
      expect(real.fechaEntrada, martes);
      expect(real.intradia, isTrue);
      expect(real.minimoEntrada, 9.95);
      expect(real.ultimaRevisada, isNull);
      expect(real.objetivoMovil, isTrue);
      expect(d.vigiladas, isEmpty); // ya la ha comprado: sobra la alarma de compra
      expect(d.avisos.first.texto, contains('Lleva el stop de la orden de compra y el objetivo a 4 veces'));
      // El mínimo de antes de comprar no cuenta y al cierre se apunta la primera sesión
      poner('SAN.MC', [vela(martes, 10.0, 10.05, 9.95, 10.03)]);
      final avisos = await motor.probarOrdenes(d, madrid(15, 18));
      expect(avisos.where((a) => a.tipo == 'alarma'), isEmpty);
      expect(d.reales.single.sesiones, 1);
      expect(d.reales.single.tocaVender, isFalse);
    });

    test('sin operación ni orden, pone el stop a la distancia de siempre de su precio', () {
      poner('SAN.MC');
      motor.guardarCartera(cartera());
      // El lunes por la noche, con la sesión ya cerrada
      expect(motor.marcarComprada('SAN.MC', precio: 10.0, acciones: 50, ahora: madrid(14, 21)),
          isNull);
      final real = motor.cargarCartera().reales.single;
      final atr = Indicadores.de(plana('SAN.MC')).atr14.last!;
      expect(real.stopInicial, redondearPrecio(10.0 - Riesgo.multiplicadorAtrStop * atr));
      expect(real.objetivo,
          redondearPrecio(10.0 + Riesgo.ratioBeneficioRiesgo * (10.0 - real.stopInicial)));
      expect(real.fechaEntrada, lunes);
      expect(real.ultimaRevisada, lunes); // esa sesión ya no cuenta: se sigue desde la siguiente
      expect(real.intradia, isFalse);
    });

    test('si el análisis está trabajando, pide esperar', () {
      poner('SAN.MC');
      motor.guardarCartera(cartera());
      expect(al.cogerBloqueo(), isTrue);
      expect(motor.marcarComprada('SAN.MC', precio: 10.0, acciones: 50),
          'El análisis está trabajando ahora mismo. Prueba en un momento.');
      expect(motor.vigilarCompra('SAN.MC', true),
          'El análisis está trabajando ahora mismo. Prueba en un momento.');
      al.soltarBloqueo();
      expect(motor.vigilarCompra('SAN.MC', true), isNull);
      expect(motor.cargarCartera().vigiladas, ['SAN.MC']);
      expect(motor.vigilarCompra('SAN.MC', false), isNull);
      expect(motor.cargarCartera().vigiladas, isEmpty);
    });

    test('dejar de seguirla la quita sin apuntar ninguna venta', () {
      poner('SAN.MC');
      motor.guardarCartera(cartera()..posiciones.add(posicion()));
      expect(motor.marcarComprada('SAN.MC', precio: 10.0, acciones: 10), isNull);
      expect(motor.dejarDeSeguir('SAN.MC'), isNull);
      final c = motor.cargarCartera();
      expect(c.reales, isEmpty);
      expect(c.operacionesReales, isEmpty);
      expect(c.posiciones, hasLength(1)); // la del simulador sigue
    });

    test('las alarmas van las primeras al notificar', () {
      final t = DateTime(2026, 12, 15, 18);
      final avisos = [
        Aviso(t, 'info', 'a', ''),
        Aviso(t, 'subestop', 'b', ''),
        Aviso(t, 'compra', 'c', ''),
        Aviso(t, 'alarma', 'd', ''),
      ];
      expect([for (final a in enOrdenDeAviso(avisos)) a.titulo], ['d', 'c', 'b', 'a']);
    });

    test('los números se pueden escribir con coma o con punto', () {
      expect(leerNumero('13,45'), 13.45);
      expect(leerNumero('13.45'), 13.45);
      expect(leerNumero('1.250,5 €'), 1250.5);
      expect(leerNumero(''), isNull);
      expect(leerNumero('abc'), isNull);
    });

    testWidgets('la sección enseña lo comprado y lo que toca vender', (tester) async {
      tester.view.physicalSize = const Size(1600, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final almacen = Almacen(Directory.systemTemp.createTempSync('reales').path);
      final real = Posicion(
        simbolo: 'SAN.MC',
        empresa: 'Banco Santander',
        fechaSenal: lunes,
        fechaEntrada: lunes,
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 11.35,
        objetivoInicial: 11.2,
        coste: 1515.0,
        puntuacion: 6,
        acciones: 150,
        condiciones: const {},
        motivos: const [],
        stop: 10.06,
        ultimoPrecio: 10.05,
        sesiones: 2,
        maxSesiones: 40,
        objetivoMovil: true,
        real: true,
        precioReal: 10.10,
        ventaMotivo: 'stop subido',
        ventaPrecio: 10.06,
        ventaFecha: miercoles,
      );
      final c = cartera()..reales.add(real);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListView(children: [
        SeccionReales(cartera: c, almacen: almacen, motor: Motor(almacen)),
      ]))));
      expect(find.text('COMPRADAS POR MÍ (1)'), findsOneWidget);
      expect(find.text('Hay 1 que, según las reglas, toca vender.'), findsOneWidget);
      expect(find.text('Toca vender: ha tocado el stop (10,060 €, el 16/12/2026).'),
          findsOneWidget);
      expect(find.text('150 acciones a 10,100 € · sesión 2/40'), findsOneWidget);
      expect(find.text('La he vendido'), findsOneWidget);
      expect(find.text('Dejar de seguirla'), findsOneWidget);
      expect(find.text('Venta subida'), findsOneWidget);
      expect(fraseDeLasReales(c), startsWith('1.515,00 € en 1 valor, sin vender. Si lo vendieras ahora: '));
      expect(tester.takeException(), isNull);

      // Sin nada comprado de verdad, la sección no aparece
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SeccionReales(cartera: cartera(), almacen: almacen))));
      expect(find.textContaining('Compradas por mí'), findsNothing);
    });
  });
}
