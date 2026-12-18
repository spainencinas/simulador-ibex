// El stop que sube en función de la subida. Cada operación empieza con su stop inicial;
// desde el primer cierre por encima de la compra, el stop sube la mitad de lo que sube el
// valor; cuando la operación ya gana lo que arriesgaba pasa al precio de compra y sigue
// subiendo la mitad de lo que suba el valor. Nunca baja. El historial guarda el stop
// inicial, el que había al vender y cada subida.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/simulador/aprendizaje.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/aprendizaje.dart' show frenteA;
import 'package:simulador_ibex/ui/historial.dart' show subidasDeStop;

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

  /// Comprada el lunes a 10,00 con el stop en 9,70 (arriesga 0,30) y el objetivo en
  /// 11,20 (cuatro veces lo arriesgado).
  Posicion posicion({
    String simbolo = 'SAN.MC',
    String empresa = 'Banco Santander',
    int sesiones = 1,
    int? maxSesiones = Riesgo.sesionesMaximas,
  }) =>
      Posicion(
        simbolo: simbolo,
        empresa: empresa,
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
        stop: 9.7,
        ultimoPrecio: 10.0,
        sesiones: sesiones,
        ultimaRevisada: lunes,
        maxSesiones: maxSesiones,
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

    test('sin cerrar por encima de la compra, el stop no se mueve', () {
      expect(stop(10.0), 9.7);
      expect(stop(9.80), 9.7);
      // Y una subida mínima tampoco lo mueve: va en escalones de una décima del riesgo
      expect(stop(10.05), 9.7);
    });

    test('desde el primer cierre por encima, sube la mitad de lo que sube el valor', () {
      expect(stop(10.06), 9.73); // sube 0,06: el stop, 0,03
      expect(stop(10.10), 9.73);
      expect(stop(10.20), 9.79); // sube 0,20: el stop, casi 0,10 (tres escalones de 0,03)
      expect(stop(10.29), 9.82);
    });

    test('cuando gana lo que arriesgaba, pasa al precio de compra', () {
      expect(stop(10.30), 10.0);
      expect(stop(10.35), 10.0);
    });

    test('y desde ahí sigue subiendo la mitad de lo que suba el valor', () {
      expect(stop(10.36), 10.03);
      expect(stop(10.60), 10.15); // gana el doble de lo que arriesgaba: asegura la mitad
      expect(stop(10.90), 10.30);
    });

    test('nunca baja', () {
      expect(stop(10.10, actual: 9.79), 9.79);
      expect(stop(9.90, actual: 10.15), 10.15);
      // Un stop que ya había subido más con la regla de la versión anterior se respeta
      expect(stop(10.40, actual: 10.05), 10.05);
    });

    test('se redondea a los decimales con los que cotiza el valor', () {
      // Un valor de menos de 10 €: tres decimales
      expect(
          stopDeSeguimiento(entrada: 3.574, stopInicial: 3.434, stopActual: 3.434, cierre: 3.80),
          3.616);
      // En dólares: dos decimales
      expect(
          stopDeSeguimiento(
              entrada: 100.004, stopInicial: 95.004, stopActual: 95.004, cierre: 112.0, usd: true),
          103.0);
    });

    test('las formas de llevar el stop que se comparan en el histórico', () {
      double nivel(double cierre,
              {double potencia = 1.0,
              double factor = 1.0,
              double distancia = 1.0,
              double ritmo = 1.0}) =>
          nivelDeStop(
              entrada: 10.0,
              stopInicial: 9.7,
              mejorCierre: cierre,
              potencia: potencia,
              factor: factor,
              distancia: distancia,
              ritmo: ritmo);
      // Como la 0.7.5: nada hasta ganar lo arriesgado; luego, a la par
      expect(nivel(10.29, potencia: 0), 9.7);
      expect(nivel(10.45, potencia: 0), closeTo(10.15, 1e-9));
      // A la par desde el primer día
      expect(nivel(10.15), closeTo(9.85, 1e-9));
      // La mitad de la subida, sin escalones
      expect(nivel(10.15, factor: 0.5, ritmo: 0.5), closeTo(9.775, 1e-9));
      expect(nivel(10.60, factor: 0.5, ritmo: 0.5), closeTo(10.15, 1e-9));
      // Despacio al principio y más deprisa al acercarse a ganar lo arriesgado
      expect(nivel(10.15, potencia: 2), closeTo(9.775, 1e-9));
      // Más holgado después: a vez y media del riesgo
      expect(nivel(10.30, potencia: 0, distancia: 1.5), closeTo(9.85, 1e-9));
      expect(nivel(10.60, potencia: 0, distancia: 1.5), closeTo(10.15, 1e-9));
    });
  });

  test('al vender dice lo que había invertido y lo que queda en los demás valores', () async {
    // El martes Santander baja hasta 9,60 (stop en 9,70); Repsol no se mueve
    poner('SAN.MC', 10.0, [vela(martes, 9.95, 9.98, 9.60, 9.65)]);
    poner('REP.MC', 10.0, [vela(martes, 10.0, 10.04, 9.96, 10.0)]);
    final c = cartera()
      ..posiciones.add(posicion())
      ..posiciones.add(posicion(simbolo: 'REP.MC', empresa: 'Repsol'));
    final avisos = await motor.probarOrdenes(c, madrid(15, 18, 30));
    expect(c.posiciones.single.simbolo, 'REP.MC');
    final venta = avisos.singleWhere((a) => a.tipo == 'stop');
    expect(venta.titulo, 'Vendido con pérdida: Banco Santander');
    expect(venta.texto, contains('sobre 2.002,00 € invertidos.'));
    expect(
        venta.texto,
        contains('Tras esta venta quedan 2.002,00 € invertidos en 1 valor y hay '
            '${euros(c.caja)} libres.'));
    expect(
        resumenDeCartera(c),
        'Tu cartera: 2.002,00 € invertidos en 1 valor y ${euros(c.caja)} libres. '
        'Resultado de lo abierto: -4,00 €. Repsol -4,00 € (-0,20 %).');
  });

  test('si no cierra por encima de la compra, el stop se queda en el inicial', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.02, 10.08, 9.90, 9.95)]);
    final c = cartera()..posiciones.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    final p = c.posiciones.single;
    expect(p.stop, 9.7);
    expect(p.stopSubido, isFalse);
    expect(p.cambiosStop, isEmpty);
    expect(p.sesiones, 2);
    expect(avisos, isEmpty);
  });

  test('el stop sube con el valor, avisa, no baja y la venta queda en el historial', () async {
    // Martes: cierra a 10,20, por encima de la compra: el stop sube de 9,70 a 9,79
    final v2 = vela(martes, 10.05, 10.22, 10.02, 10.20);
    poner('SAN.MC', 10.0, [v2]);
    final c = cartera()..posiciones.add(posicion());
    var avisos = await motor.probarOrdenes(c, madrid(15, 18));
    var p = c.posiciones.single;
    expect(p.stop, 9.79);
    expect(p.stopInicial, 9.7);
    expect(p.cambiosStop.single.fecha, martes);
    expect(p.cambiosStop.single.stop, 9.79);
    expect(avisos.single.tipo, 'subestop');
    expect(avisos.single.titulo, 'Subo el stop de Banco Santander');
    expect(avisos.single.texto,
        contains('Cerró a 10,200 €: va por encima de la compra (10,000 €)'));
    expect(avisos.single.texto, contains('Subo el stop de 9,700 € a 9,790 €.'));
    expect(avisos.single.texto,
        contains('la pérdida se queda en un 2,34 % (con el stop inicial sería un 3,24 %)'));
    expect(avisos.single.texto, endsWith('El stop solo sube: nunca lo bajo.'));

    // Miércoles a media sesión (10,31): el stop solo se revisa al cierre
    poner('SAN.MC', 10.0, [v2, vela(miercoles, 10.21, 10.33, 10.18, 10.31)]);
    avisos = await motor.probarOrdenes(c, madrid(16, 11));
    expect(c.posiciones.single.stop, 9.79);
    expect(avisos, isEmpty);

    // Miércoles al cierre (10,32): ya gana lo que arriesgaba; el stop pasa a la compra
    final v3 = vela(miercoles, 10.21, 10.34, 10.18, 10.32);
    poner('SAN.MC', 10.0, [v2, v3]);
    avisos = await motor.probarOrdenes(c, madrid(16, 18));
    p = c.posiciones.single;
    expect(p.stop, 10.0);
    expect(p.cambiosStop, hasLength(2));
    expect(avisos.single.texto,
        contains('ya gana lo que arriesgaba y el stop pasa al precio de compra'));
    expect(avisos.single.texto,
        contains('Subo el stop de 9,790 € a 10,000 € (el inicial era 9,700 €)'));
    expect(avisos.single.texto, contains('casi en tablas (−0,25 %, por las comisiones)'));

    // Jueves: cierra a 10,60 (gana el doble de lo arriesgado): el stop asegura la mitad
    final v4 = vela(jueves, 10.35, 10.65, 10.33, 10.60);
    poner('SAN.MC', 10.0, [v2, v3, v4]);
    avisos = await motor.probarOrdenes(c, madrid(17, 18));
    p = c.posiciones.single;
    expect(p.stop, 10.15);
    expect(avisos.single.texto, contains('Cerró a 10,600 €: sigue subiendo'));
    expect(avisos.single.texto,
        contains('Subo el stop de 10,000 € a 10,150 € (el inicial era 9,700 €)'));
    expect(avisos.single.texto, contains('acaba ganando alrededor de un 1,25 %'));

    // Viernes al cierre: baja a 10,40 sin tocar el stop: el stop no baja ni se avisa
    final v5 = vela(viernes, 10.55, 10.58, 10.38, 10.40);
    poner('SAN.MC', 10.0, [v2, v3, v4, v5]);
    avisos = await motor.probarOrdenes(c, madrid(18, 18));
    expect(c.posiciones.single.stop, 10.15);
    expect(c.posiciones.single.cambiosStop, hasLength(3));
    expect(avisos, isEmpty);

    // Lunes siguiente: baja a 10,10. Se vende en el stop subido (10,15), con ganancia
    final lunes21 = DateTime(2026, 12, 21);
    poner('SAN.MC', 10.0, [v2, v3, v4, v5, vela(lunes21, 10.38, 10.39, 10.10, 10.12)]);
    avisos = await motor.probarOrdenes(c, madrid(21, 11));
    expect(c.posiciones, isEmpty);
    final o = c.operaciones.single;
    expect(o.motivoSalida, 'stop subido');
    expect(o.acierto, isTrue);
    expect(o.stopInicial, 9.7);
    expect(o.stopFinal, 10.15);
    expect(o.stopAlVender, 10.15);
    expect(o.stopSubido, isTrue);
    expect(o.subidasStop, 3);
    expect(o.salida, closeTo(10.15 * (1 - Riesgo.deslizamiento), 1e-9));
    expect(o.leccion, contains('stop que había ido subiendo'));
    expect(avisos.single.tipo, 'venta');
    expect(avisos.single.texto, contains('Motivo: stop subido.'));
    // Dice lo que había invertido en el valor y lo que queda invertido tras la venta
    expect(avisos.single.texto, contains('sobre ${euros(o.coste)} invertidos.'));
    expect(avisos.single.texto,
        contains('Tras esta venta no queda nada invertido y hay ${euros(c.caja)} libres.'));
    expect(avisos.single.texto,
        contains('Stop inicial 9,700 €; al vender estaba subido a 10,150 €'));
    expect(subidasDeStop(o), '15/12 a 9,790 € · 16/12 a 10,000 € · 17/12 a 10,150 €');

    // Y se conserva al guardar y volver a abrir
    motor.guardarCartera(c);
    final guardada = motor.cargarCartera().operaciones.single;
    expect(guardada.stopInicial, 9.7);
    expect(guardada.stopFinal, 10.15);
    expect([for (final x in guardada.cambiosStop) x.stop], [9.79, 10.0, 10.15]);
    expect([for (final x in guardada.cambiosStop) x.fecha], [martes, miercoles, jueves]);
  });

  test('una posición abierta conserva sus subidas al guardar y volver a abrir', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.22, 10.02, 10.20)]);
    final c = cartera()..posiciones.add(posicion());
    await motor.probarOrdenes(c, madrid(15, 18));
    motor.guardarCartera(c);
    final p = motor.cargarCartera().posiciones.single;
    expect(p.stop, 9.79);
    expect(p.stopInicial, 9.7);
    expect(p.cambiosStop.single.stop, 9.79);
    expect(p.cambiosStop.single.fecha, martes);
    expect(p.maxSesiones, Riesgo.sesionesMaximas);
  });

  test('si sube algo y se da la vuelta, el stop subido recorta la pérdida', () async {
    final v2 = vela(martes, 10.05, 10.22, 10.02, 10.20);
    poner('SAN.MC', 10.0, [v2]);
    final c = cartera()..posiciones.add(posicion());
    await motor.probarOrdenes(c, madrid(15, 18));
    expect(c.posiciones.single.stop, 9.79);
    // Miércoles: cae a 9,75. Sale en 9,79 y no en el stop inicial (9,70)
    poner('SAN.MC', 10.0, [v2, vela(miercoles, 10.10, 10.12, 9.75, 9.78)]);
    final avisos = await motor.probarOrdenes(c, madrid(16, 11));
    final o = c.operaciones.single;
    expect(o.motivoSalida, 'stop subido (pérdida recortada)');
    expect(o.stopInicial, 9.7);
    expect(o.stopFinal, 9.79);
    expect(o.stopSubido, isTrue);
    expect(o.resultadoPct, closeTo(-2.34, 0.01));
    expect(o.leccion, startsWith('Error: subió algo y se dio la vuelta antes de ganar'));
    expect(avisos.single.tipo, 'stop');
    expect(avisos.single.texto,
        contains('Stop inicial 9,700 €; al vender estaba subido a 9,790 €'));
  });

  test('si gana lo que arriesgaba y se da la vuelta, sale en el precio de compra', () async {
    final v2 = vela(martes, 10.05, 10.34, 10.02, 10.32);
    poner('SAN.MC', 10.0, [v2]);
    final c = cartera()..posiciones.add(posicion());
    final alSubir = await motor.probarOrdenes(c, madrid(15, 18));
    expect(c.posiciones.single.stop, 10.0);
    expect(alSubir.single.texto, contains('Subo el stop de 9,700 € a 10,000 €.'));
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
      vela(martes, 10.05, 10.22, 10.02, 10.20),
      vela(miercoles, 10.21, 10.62, 10.18, 10.60),
      vela(jueves, 10.45, 10.47, 10.10, 10.12),
    ]);
    final c = cartera()..posiciones.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(18, 11));
    final o = c.operaciones.single;
    expect(o.fechaSalida, jueves);
    expect(o.motivoSalida, 'stop subido');
    expect(o.stopFinal, 10.15);
    expect(o.subidasStop, 2);
    // Vendida en la misma pasada: no hace falta avisar de las subidas, solo de la venta
    expect(avisos.single.tipo, 'venta');
  });

  test('varias operaciones a la vez: un solo aviso con todas', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.22, 10.02, 10.20)]);
    poner('BBVA.MC', 10.0, [vela(martes, 10.05, 10.50, 10.02, 10.45)]);
    final c = cartera()
      ..posiciones.add(posicion())
      ..posiciones.add(posicion(simbolo: 'BBVA.MC', empresa: 'BBVA'));
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    expect(avisos.single.titulo, 'Subo el stop de 2 operaciones');
    expect(
        avisos.single.texto,
        contains('Banco Santander: de 9,700 € a 9,790 €. Si se da la vuelta, vendo ahí y la '
            'pérdida se queda en un 2,34 % (con el stop inicial sería un 3,24 %).'));
    expect(
        avisos.single.texto,
        contains('BBVA: de 9,700 € a 10,060 €. Si se da la vuelta, vendo ahí y la operación '
            'acaba ganando alrededor de un 0,35 %'));
    expect([for (final p in c.posiciones) p.stop], [9.79, 10.06]);
  });

  test('fuera de la cartera el stop sube igual, pero sin avisar', () async {
    poner('SAN.MC', 10.0, [vela(martes, 10.05, 10.22, 10.02, 10.20)]);
    final c = cartera()..posicionesSombra.add(posicion());
    final avisos = await motor.probarOrdenes(c, madrid(15, 18));
    expect(c.posicionesSombra.single.stop, 9.79);
    expect(c.posicionesSombra.single.cambiosStop, hasLength(1));
    expect(avisos, isEmpty);
  });

  group('el plazo', () {
    test('las operaciones nuevas tienen 40 sesiones', () async {
      poner('SAN.MC', 10.0, [vela(martes, 10.01, 10.04, 9.98, 10.02)]);
      // En la sesión 20 sigue abierta
      var c = cartera()..posiciones.add(posicion(sesiones: 19));
      await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.posiciones.single.sesiones, 20);
      // En la 40 se vende por tiempo
      c = cartera()..posiciones.add(posicion(sesiones: 39));
      await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.operaciones.single.motivoSalida, 'tiempo máximo');
      expect(c.operaciones.single.sesiones, 40);
    });

    test('las compradas con versiones anteriores conservan sus 20 sesiones', () async {
      poner('SAN.MC', 10.0, [vela(martes, 10.01, 10.04, 9.98, 10.02)]);
      final c = cartera()..posiciones.add(posicion(sesiones: 19, maxSesiones: null));
      await motor.probarOrdenes(c, madrid(15, 18));
      expect(c.operaciones.single.motivoSalida, 'tiempo máximo');
      expect(c.operaciones.single.sesiones, 20);
    });

    test('el objetivo de una orden nueva está en cuatro veces lo arriesgado', () {
      final plan = planOrden(10.0, 0.15, 0.0);
      expect(plan.entrada, 10.0);
      expect(plan.stop, 9.7);
      expect(plan.objetivo, closeTo(11.2, 1e-9));
    });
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
      final j = (posicion(maxSesiones: null)..stop = 10.0).toJson();
      expect(j.containsKey('cambiosStop'), isFalse);
      expect(j.containsKey('maxSesiones'), isFalse);
      final p = Posicion.fromJson(j);
      expect(p.stopSubido, isTrue);
      expect(p.cambiosStop.single.stop, 10.0);
      expect(p.cambiosStop.single.fecha, lunes);
      expect(p.maxSesiones, isNull);
      // Y con el stop sin mover no se inventa ninguna
      expect(Posicion.fromJson(posicion().toJson()).cambiosStop, isEmpty);
    });
  });

  test('las subidas del stop se resumen cuando son muchas', () {
    Operacion con(int n) => Operacion(
          simbolo: 'SAN.MC',
          empresa: 'Banco Santander',
          fechaEntrada: lunes,
          fechaSalida: jueves,
          entrada: 10.0,
          stopInicial: 9.7,
          objetivo: 11.2,
          salida: 10.3,
          coste: 2002,
          resultadoEur: 50,
          resultadoPct: 2.5,
          puntuacion: 6,
          acciones: 200,
          sesiones: 9,
          motivoSalida: 'stop subido',
          leccion: '',
          condiciones: const {},
          stopFinal: 9.7 + 0.03 * n,
          cambiosStop: [
            for (var k = 1; k <= n; k++) CambioStop(DateTime(2026, 12, k), 9.7 + 0.03 * k)
          ],
        );
    expect(subidasDeStop(con(2)), '01/12 a 9,730 € · 02/12 a 9,760 €');
    expect(subidasDeStop(con(8)),
        '01/12 a 9,730 € · … · 06/12 a 9,880 € · 07/12 a 9,910 € · 08/12 a 9,940 €');
  });

  test('la comparación entre formas de salir se dice con las cifras del último repaso', () {
    expect(
        frenteA('como lo hacía antes', {'aciertosPct': 45.7, 'mediaPct': 0.04},
            {'aciertosPct': 40.1, 'mediaPct': 0.26}),
        'Frente a como lo hacía antes: 0,22 puntos más de resultado medio por operación y '
        '6 menos en ganancia de cada 100.');
    expect(
        frenteA('no mover el stop', {'aciertosPct': 36.8, 'mediaPct': 0.59},
            {'aciertosPct': 40.1, 'mediaPct': 0.26}),
        'Frente a no mover el stop: 0,33 puntos menos de resultado medio por operación y '
        '3 más en ganancia de cada 100.');
    expect(
        frenteA('no mover el stop', {'aciertosPct': 44.0, 'mediaPct': 0.20},
            {'aciertosPct': 44.2, 'mediaPct': 0.202}),
        'Frente a no mover el stop: el mismo resultado medio por operación y las mismas '
        'operaciones en ganancia.');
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
    expect(leccion(false, 'stop subido (pérdida recortada)'),
        startsWith('Error: subió algo y se dio la vuelta'));
    expect(leccion(false, 'stop loss'), startsWith('Error:'));
    expect(leccion(false, 'tiempo máximo'), contains('no tuvo impulso en el plazo máximo'));
    expect(leccion(true, 'objetivo alcanzado'), startsWith('Acierto completo'));
  });
}
