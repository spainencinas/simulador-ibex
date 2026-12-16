// El stop que sube con el precio. Cada operación empieza con su stop inicial; cuando al
// cierre ya gana lo que arriesgaba, el stop sube detrás del precio (a la misma distancia
// que tenía al principio) y no vuelve a bajar. El historial guarda el stop inicial, el
// que había al vender y cada subida.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/simulador/aprendizaje.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/aprendizaje.dart' show frenteAlStopFijo;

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

  /// Guarda la serie de [simbolo]: 320 sesiones tranquilas que acaban el lunes cerrando
  /// a [cierreLunes], más las velas que se le pasen (las de los días siguientes).
  void poner(String simbolo, double cierreLunes, [List<Vela> despues = const []]) {
    final rng = math.Random(7);
    final fechas = <DateTime>[];
    var d = lunes;
    while (fechas.length < 320) {
      if (d.weekday <= 5) fechas.add(d);
      d = DateTime(d.year, d.month, d.day - 1);
    }
    final cierres = <double>[cierreLunes];
    for (var k = 1; k < 320; k++) {
      cierres.add(cierres.last / (1 + (rng.nextDouble() - 0.5) * 0.004));
    }
    final velas = <Vela>[];
    for (var k = 319; k >= 0; k--) {
      final c = cierres[k];
      final a = k + 1 < 320 ? cierres[k + 1] : c;
      velas.add(Vela(fechas[k], a, math.max(a, c) * 1.001, math.min(a, c) * 0.999, c, 400000));
    }
    al.guardarSerie(Serie(simbolo, [...velas, ...despues], []));
  }

  Vela vela(DateTime dia, double apertura, double maximo, double minimo, double cierre) =>
      Vela(dia, apertura, maximo, minimo, cierre, 300000);

  /// Comprada el lunes a 10,00 con el stop en 9,70 (arriesga 0,30) y objetivo en 10,60.
  Posicion posicion({String simbolo = 'SAN.MC', String empresa = 'Banco Santander'}) => Posicion(
        simbolo: simbolo,
        empresa: empresa,
        fechaSenal: DateTime(2026, 12, 11),
        fechaEntrada: lunes,
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 10.6,
        coste: 200 * 10.0 * 1.001,
        puntuacion: 6,
        acciones: 200,
        condiciones: const {'tendencia_alcista': true},
        motivos: const ['+ Tendencia de fondo alcista'],
        stop: 9.7,
        ultimoPrecio: 10.0,
        sesiones: 1,
        ultimaRevisada: lunes,
      );

  Cartera cartera() =>
      Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);

  setUp(() {
    al = Almacen(Directory.systemTemp.createTempSync('stop').path);
    motor = Motor(al);
    poner('^IBEX', 15000);
  });

  group('la regla', () {
    double stop(double cierre, {double actual = 9.7}) => stopDeSeguimiento(
        entrada: 10.0, stopInicial: 9.7, stopActual: actual, cierre: cierre);

    test('no se mueve mientras la operación no gana al cierre lo que arriesgaba', () {
      expect(stop(10.0), 9.7);
      expect(stop(10.29), 9.7);
      expect(stop(9.80), 9.7);
    });

    test('desde ahí sigue al cierre, a la distancia del stop inicial', () {
      expect(stop(10.30), 10.0); // gana justo lo que arriesgaba: al precio de compra
      expect(stop(10.45), 10.15);
      expect(stop(10.58, actual: 10.15), 10.28);
    });

    test('nunca baja', () {
      expect(stop(10.32, actual: 10.15), 10.15);
      expect(stop(9.90, actual: 10.15), 10.15);
    });

    test('se redondea a los decimales con los que cotiza el valor', () {
      // Un valor de menos de 10 €: tres decimales
      expect(
          stopDeSeguimiento(entrada: 3.574, stopInicial: 3.434, stopActual: 3.434, cierre: 3.7213),
          3.581);
      // En dólares: dos decimales
      expect(
          stopDeSeguimiento(
              entrada: 100.004, stopInicial: 95.004, stopActual: 95.004, cierre: 106.129, usd: true),
          101.13);
    });
  });

  test('si al cierre no gana lo que arriesgaba, el stop se queda en el inicial', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.02, 10.28, 9.98, 10.25)]);
    final c = cartera()..posiciones.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    final p = c.posiciones.single;
    expect(p.stop, 9.7);
    expect(p.stopSubido, isFalse);
    expect(p.cambiosStop, isEmpty);
    expect(p.sesiones, 2);
    expect(avisos, isEmpty);
  });

  test('el stop sube detrás del precio, avisa, no baja y la venta queda en el historial', () async {
    // Martes: cierra a 10,35 (gana más de los 0,30 que arriesgaba): el stop sube a 10,05
    final v2 = vela(martes, 10.05, 10.40, 10.02, 10.35);
    poner('SAN.MC', 10.0, [v2]);
    final c = cartera()..posiciones.add(posicion());
    var avisos = await motor.probarOrdenes(c, madrid(15, 18));
    var p = c.posiciones.single;
    expect(p.stop, 10.05);
    expect(p.stopInicial, 9.7);
    expect(p.cambiosStop.single.fecha, martes);
    expect(p.cambiosStop.single.stop, 10.05);
    expect(avisos.single.tipo, 'subestop');
    expect(avisos.single.titulo, 'Subo el stop de Banco Santander');
    expect(avisos.single.texto, contains('Cerró a 10,350 €: ya gana lo que arriesgaba'));
    expect(avisos.single.texto, contains('Subo el stop de 9,700 € a 10,050 €'));
    expect(avisos.single.texto, contains('acaba ganando alrededor de un 0,25 %'));
    expect(avisos.single.texto, endsWith('El stop solo sube: nunca lo bajo.'));

    // Miércoles a media sesión (10,48): el stop solo se revisa al cierre
    poner('SAN.MC', 10.0, [v2, vela(miercoles, 10.36, 10.50, 10.30, 10.48)]);
    avisos = await motor.probarOrdenes(c, madrid(16, 11));
    expect(c.posiciones.single.stop, 10.05);
    expect(avisos, isEmpty);

    // Miércoles al cierre (10,50): sube a 10,20 y dice desde dónde venía
    final v3 = vela(miercoles, 10.36, 10.55, 10.30, 10.50);
    poner('SAN.MC', 10.0, [v2, v3]);
    avisos = await motor.probarOrdenes(c, madrid(16, 18));
    p = c.posiciones.single;
    expect(p.stop, 10.2);
    expect(p.cambiosStop, hasLength(2));
    expect(avisos.single.texto, contains('Cerró a 10,500 €: sigue subiendo'));
    expect(avisos.single.texto, contains('Subo el stop de 10,050 € a 10,200 € (el inicial era 9,700 €)'));
    expect(avisos.single.texto, contains('acaba ganando alrededor de un'));

    // Jueves: cierra más abajo (10,32) sin tocar el stop: el stop no baja ni se avisa
    final v4 = vela(jueves, 10.45, 10.47, 10.25, 10.32);
    poner('SAN.MC', 10.0, [v2, v3, v4]);
    avisos = await motor.probarOrdenes(c, madrid(17, 18));
    expect(c.posiciones.single.stop, 10.2);
    expect(c.posiciones.single.cambiosStop, hasLength(2));
    expect(avisos, isEmpty);

    // Viernes: baja a 10,15. Se vende en el stop subido (10,20), con ganancia
    poner('SAN.MC', 10.0, [v2, v3, v4, vela(viernes, 10.30, 10.31, 10.15, 10.18)]);
    avisos = await motor.probarOrdenes(c, madrid(18, 11));
    expect(c.posiciones, isEmpty);
    final o = c.operaciones.single;
    expect(o.motivoSalida, 'stop subido');
    expect(o.acierto, isTrue);
    expect(o.stopInicial, 9.7);
    expect(o.stopFinal, 10.2);
    expect(o.stopAlVender, 10.2);
    expect(o.stopSubido, isTrue);
    expect(o.subidasStop, 2);
    expect(o.salida, closeTo(10.2 * (1 - Riesgo.deslizamiento), 1e-9));
    expect(o.leccion, contains('stop que había ido subiendo'));
    expect(avisos.single.tipo, 'venta');
    expect(avisos.single.texto, contains('Motivo: stop subido'));
    expect(avisos.single.texto,
        contains('Stop inicial 9,700 €; al vender estaba subido a 10,200 €'));

    // Y se conserva al guardar y volver a abrir
    motor.guardarCartera(c);
    final guardada = motor.cargarCartera().operaciones.single;
    expect(guardada.stopInicial, 9.7);
    expect(guardada.stopFinal, 10.2);
    expect([for (final x in guardada.cambiosStop) x.stop], [10.05, 10.2]);
    expect([for (final x in guardada.cambiosStop) x.fecha], [martes, miercoles]);
  });

  test('una posición abierta conserva sus subidas al guardar y volver a abrir', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.40, 10.02, 10.35)]);
    final c = cartera()..posiciones.add(posicion());
    await motor.probarOrdenes(c, madrid(15, 18));
    motor.guardarCartera(c);
    final p = motor.cargarCartera().posiciones.single;
    expect(p.stop, 10.05);
    expect(p.stopInicial, 9.7);
    expect(p.cambiosStop.single.stop, 10.05);
    expect(p.cambiosStop.single.fecha, martes);
  });

  test('si gana justo lo que arriesgaba, el stop queda en el precio de compra', () async {
    final v2 = vela(martes, 10.05, 10.33, 10.02, 10.30);
    poner('SAN.MC', 10.0, [v2]);
    final c = cartera()..posiciones.add(posicion());
    final alSubir = await motor.probarOrdenes(c, madrid(15, 18));
    expect(c.posiciones.single.stop, 10.0);
    expect(alSubir.single.texto, contains('casi en tablas (−0,25 %, por las comisiones)'));
    // Se da la vuelta: sale en el precio de compra y solo pierde las comisiones
    poner('SAN.MC', 10.0, [v2, vela(miercoles, 10.20, 10.22, 9.95, 9.98)]);
    final avisos = await motor.probarOrdenes(c, madrid(16, 11));
    final o = c.operaciones.single;
    expect(o.motivoSalida, 'stop en precio de entrada');
    expect(o.stopFinal, 10.0);
    expect(o.resultadoPct, lessThan(0));
    expect(o.resultadoPct, greaterThan(-0.5));
    expect(o.leccion, startsWith('Sin acierto, pero sin daño'));
    expect(avisos.single.tipo, 'stop');
  });

  test('sin subir el stop, la venta sigue siendo un stop loss normal', () async {
    poner('SAN.MC', 10.0, [vela(martes, 9.95, 9.97, 9.60, 9.65)]);
    final c = cartera()..posiciones.add(posicion());
    await motor.probarOrdenes(c, madrid(15, 11));
    final o = c.operaciones.single;
    expect(o.motivoSalida, 'stop loss');
    expect(o.stopFinal, 9.7);
    expect(o.stopSubido, isFalse);
    expect(o.subidasStop, 0);
    expect(o.cambiosStop, isEmpty);
  });

  test('si se pasan varios días sin abrir la app, repasa cada cierre en orden', () async {
    // Tres sesiones de golpe: sube el stop el martes y el miércoles; el jueves lo toca
    poner('SAN.MC', 10.0, [
      vela(martes, 10.05, 10.40, 10.02, 10.35),
      vela(miercoles, 10.36, 10.55, 10.30, 10.50),
      vela(jueves, 10.45, 10.47, 10.10, 10.12),
    ]);
    final c = cartera()..posiciones.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(18, 11));
    final o = c.operaciones.single;
    expect(o.fechaSalida, jueves);
    expect(o.motivoSalida, 'stop subido');
    expect(o.stopFinal, 10.2);
    expect(o.subidasStop, 2);
    // Vendida en la misma pasada: no hace falta avisar de las subidas, solo de la venta
    expect(avisos.single.tipo, 'venta');
  });

  test('varias operaciones a la vez: un solo aviso con todas', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.40, 10.02, 10.35)]);
    poner('BBVA.MC', 10.0, [vela(martes, 10.05, 10.50, 10.02, 10.45)]);
    final c = cartera()
      ..posiciones.add(posicion())
      ..posiciones.add(posicion(simbolo: 'BBVA.MC', empresa: 'BBVA'));
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    expect(avisos.single.titulo, 'Subo el stop de 2 operaciones');
    expect(avisos.single.texto, contains('Banco Santander: de 9,700 € a 10,050 €'));
    expect(avisos.single.texto, contains('BBVA: de 9,700 € a 10,150 €'));
    expect([for (final p in c.posiciones) p.stop], [10.05, 10.15]);
  });

  test('fuera de la cartera el stop sube igual, pero sin avisar', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.40, 10.02, 10.35)]);
    final c = cartera()..posicionesSombra.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    expect(c.posicionesSombra.single.stop, 10.05);
    expect(c.posicionesSombra.single.cambiosStop, hasLength(1));
    expect(avisos, isEmpty);
  });

  group('lo guardado por versiones anteriores', () {
    Operacion vieja(String motivo) {
      final j = Operacion(
        simbolo: 'SAN.MC',
        empresa: 'Banco Santander',
        fechaEntrada: lunes,
        fechaSalida: jueves,
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 10.6,
        salida: 10.0,
        coste: 2002,
        resultadoEur: -5,
        resultadoPct: -0.25,
        puntuacion: 6,
        acciones: 200,
        sesiones: 4,
        motivoSalida: motivo,
        leccion: '',
        condiciones: const {},
      ).toJson();
      expect(j.containsKey('stopFinal'), isFalse);
      expect(j.containsKey('cambiosStop'), isFalse);
      return Operacion.fromJson(j);
    }

    test('una venta en el stop dice dónde estaba el stop', () {
      final enEntrada = vieja('stop en precio de entrada');
      expect(enEntrada.stopAlVender, 10.0);
      expect(enEntrada.stopSubido, isTrue);
      expect(enEntrada.subidasStop, 1);
      final normal = vieja('stop loss');
      expect(normal.stopAlVender, 9.7);
      expect(normal.stopSubido, isFalse);
      expect(normal.subidasStop, 0);
    });

    test('en las demás ventas no se sabe si se movió', () {
      final o = vieja('objetivo alcanzado');
      expect(o.stopAlVender, isNull);
      expect(o.stopSubido, isNull);
      expect(o.subidasStop, 0);
    });

    test('una posición con el stop ya subido al precio de compra apunta esa subida', () {
      final j = (posicion()..stop = 10.0).toJson();
      expect(j.containsKey('cambiosStop'), isFalse);
      final p = Posicion.fromJson(j);
      expect(p.stopSubido, isTrue);
      expect(p.cambiosStop.single.stop, 10.0);
      expect(p.cambiosStop.single.fecha, lunes);
      // Y con el stop sin mover no se inventa ninguna
      expect(Posicion.fromJson(posicion().toJson()).cambiosStop, isEmpty);
    });
  });

  test('la comparación con el stop fijo se dice con las cifras del último repaso', () {
    expect(
        frenteAlStopFijo(
            {'aciertosPct': 43.5, 'mediaPct': 0.10}, {'aciertosPct': 45.7, 'mediaPct': 0.04}),
        'Subirlo como lo hago, frente a dejarlo fijo: 2 más en ganancia de cada 100 operaciones '
        'y 0,06 puntos menos de resultado medio por operación.');
    expect(
        frenteAlStopFijo(
            {'aciertosPct': 44.0, 'mediaPct': 0.20}, {'aciertosPct': 41.4, 'mediaPct': 0.31}),
        'Subirlo como lo hago, frente a dejarlo fijo: 3 menos en ganancia de cada 100 operaciones '
        'y 0,11 puntos más de resultado medio por operación.');
    expect(
        frenteAlStopFijo(
            {'aciertosPct': 44.0, 'mediaPct': 0.20}, {'aciertosPct': 44.2, 'mediaPct': 0.202}),
        'Subirlo como lo hago, frente a dejarlo fijo: las mismas operaciones en ganancia y el '
        'mismo resultado medio por operación.');
  });

  test('la lección explica las ventas en un stop subido', () {
    String leccion(bool acierto, String motivo) => Aprendizaje.leccion(
        acierto: acierto,
        motivoSalida: motivo,
        variacionIbexPct: 0,
        condiciones: const {'tendencia_alcista': true},
        pesos: Map.of(pesosIniciales));
    expect(leccion(true, 'stop subido'), startsWith('Acierto parcial: iba ganando más'));
    expect(leccion(false, 'stop subido'), startsWith('Sin acierto, pero sin daño'));
    expect(leccion(false, 'stop en precio de entrada'), startsWith('Sin acierto, pero sin daño'));
    expect(leccion(false, 'stop loss'), startsWith('Error:'));
    expect(leccion(true, 'objetivo alcanzado'), startsWith('Acierto completo'));
  });
}
