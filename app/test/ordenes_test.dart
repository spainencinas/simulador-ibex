// Cuándo vale una orden de compra. Lo normal es que se ponga la víspera y valga la
// sesión entera. Si el análisis llega con la sesión ya empezada, la orden vale desde
// ese momento (no se deja para el día siguiente) y solo cuentan los precios vistos
// desde entonces.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart' show Riesgo;
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';

/// Serie inventada de [n] sesiones que termina en [fin] cerrando exactamente a [cierre].
Serie serie(String simbolo, DateTime fin, int n, double cierre, {int semilla = 1}) {
  final rng = math.Random(semilla);
  final fechas = <DateTime>[];
  var d = fin;
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final cierres = <double>[cierre];
  for (var k = 1; k < n; k++) {
    cierres.add(cierres.last / (1 + (rng.nextDouble() - 0.48) * 0.02));
  }
  final velas = <Vela>[];
  for (var k = n - 1; k >= 0; k--) {
    final c = cierres[k];
    final a = k + 1 < n ? cierres[k + 1] : c;
    velas.add(Vela(fechas[k], a, math.max(a, c) * 1.004, math.min(a, c) * 0.996, c, 400000));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  final lunes = DateTime(2026, 12, 14);
  final martes = DateTime(2026, 12, 15);
  // Horas de Madrid del martes 15 de diciembre de 2026 (una hora menos en UTC)
  DateTime madrid(int hora, [int minuto = 0, int dia = 15]) =>
      DateTime.utc(2026, 12, dia, hora - 1, minuto);

  late Almacen al;
  late Motor motor;

  /// Guarda la serie de [simbolo]: cierra el lunes a [cierreLunes] y, si se indica,
  /// lleva la vela del martes (a medias o terminada) con ese mínimo y ese último precio.
  void poner(String simbolo, double cierreLunes, {double? minimo, double? ultimo, int semilla = 1}) {
    final s = serie(simbolo, lunes, 320, cierreLunes, semilla: semilla);
    if (minimo != null && ultimo != null) {
      final a = cierreLunes * 1.002;
      s.velas.add(Vela(martes, a, math.max(a, ultimo) * 1.003, minimo, ultimo, 250000));
    }
    al.guardarSerie(s);
  }

  Orden orden({DateTime? creada, DateTime? validaDesde, double? minimoVisto}) => Orden(
        simbolo: 'SAN.MC',
        empresa: 'Banco Santander',
        fechaSenal: lunes,
        validaDesde: validaDesde ?? martes,
        atr: 0.15,
        puntuacion: 6,
        precioReferencia: 10.05,
        entrada: 10.0,
        stop: 9.7,
        objetivo: 10.6,
        condiciones: const {'tendencia_alcista': true},
        motivos: const ['+ Tendencia de fondo alcista'],
        creada: creada,
        minimoVisto: minimoVisto,
      );

  // (La compra al momento se prueba aparte, al final: aquí va desactivada)
  Cartera cartera({bool alMomento = false}) => Cartera(
      capitalInicial: 10000,
      importePorOperacion: 2000,
      maxOperaciones: 5,
      compraAlMomento: alMomento);

  setUp(() {
    al = Almacen(Directory.systemTemp.createTempSync('ordenes').path);
    motor = Motor(al);
    poner('^IBEX', 15000, minimo: 14950, ultimo: 15050);
  });

  test('si pedí la alarma de compra de ese valor, suena al entrar el simulador', () async {
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    final c = cartera()
      ..ordenes.add(orden(creada: madrid(18, 0, 14)))
      ..vigiladas.add('SAN.MC');
    final avisos = await motor.probarOrdenes(c, madrid(11));
    expect([for (final a in avisos) a.tipo], ['compra', 'alarma']);
    expect(avisos.last.titulo, 'COMPRA Banco Santander: el simulador acaba de entrar');
    expect(avisos.last.texto, contains('ha entrado a 10,000 € y ahora cotiza a 10,200 €'));
    expect(avisos.last.texto, contains('Stop loss en 9,700 € y precio de venta en 10,600 €'));
    expect(c.vigiladas, isEmpty);
    expect(c.posiciones.single.objetivoMovil, isTrue);
  });

  test('una orden puesta la víspera vale toda la sesión', () async {
    // A las 11:00 el valor ya había bajado a 9,95 y está en 10,20
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    final c = cartera()..ordenes.add(orden(creada: madrid(18, 0, 14)));
    final avisos = await motor.probarOrdenes(c, madrid(11));
    expect(c.ordenes, isEmpty);
    expect(c.posiciones.single.entrada, 10.0);
    expect(avisos.single.texto, contains('el previsto la víspera'));
    expect(c.retroceso, greaterThan(0.25)); // se ejecutó: aprende sobre el precio de compra
    // El aviso dice que ha entrado, lo invertido en el valor, cómo va y lo que hay
    // invertido en total en ese momento
    final aviso = avisos.single;
    expect(aviso.tipo, 'compra');
    expect(aviso.titulo, 'He entrado en Banco Santander');
    expect(
        aviso.texto,
        '199 acciones a 10,000 €: 1.991,99 € invertidos en este valor. '
        'Ahora cotiza a 10,200 €: resultado +35,78 € (+1,80 %), con las comisiones ya '
        'descontadas. Con esta entrada tengo 1.991,99 € invertidos en 1 valor y 8.008,01 € '
        'libres. El precio ha bajado al de mi orden, el previsto la víspera. Stop loss en '
        '9,700 € y objetivo de venta en 10,600 €, los fijados la víspera.');
    expect(c.posiciones.single.registrada, madrid(11));
    expect(c.invertido, closeTo(1991.99, 0.001));
    expect(c.resultadoAbierto, closeTo(35.78, 0.01));
  });

  test('una orden puesta con la sesión empezada no aprovecha una bajada anterior', () async {
    // Se pone a las 11:00. Antes de eso el valor había bajado a 9,95; ahora está en 10,20
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    final c = cartera()..ordenes.add(orden(creada: madrid(11), minimoVisto: 9.95));
    await motor.probarOrdenes(c, madrid(11));
    expect(c.posiciones, isEmpty);
    expect(c.ordenes.single.minimoVisto, 9.95);
    // 12:00: sigue por encima de mi precio y sin mínimo nuevo: no hay compra
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.04);
    await motor.probarOrdenes(c, madrid(12));
    expect(c.posiciones, isEmpty);
    expect(c.ordenes, hasLength(1));
    // 13:00: el precio baja a 9,98. Ahora sí llega a mi precio: compro a 10,00
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 9.98);
    final avisos = await motor.probarOrdenes(c, madrid(13));
    expect(c.ordenes, isEmpty);
    final p = c.posiciones.single;
    expect(p.entrada, 10.0);
    expect(p.fechaEntrada, martes);
    expect(p.minimoEntrada, 9.95); // el mínimo de antes de comprar no cuenta para el stop
    expect(avisos.single.texto, contains('el que fijé al poner la orden (hoy a las 11:00)'));
    expect(c.retroceso, 0.25); // no tuvo la sesión entera: no enseña nada sobre el precio
  });

  test('con la sesión empezada también vale un mínimo nuevo por debajo de mi precio', () async {
    poner('SAN.MC', 10.05, minimo: 10.02, ultimo: 10.20);
    final c = cartera()..ordenes.add(orden(creada: madrid(11), minimoVisto: 10.02));
    await motor.probarOrdenes(c, madrid(11));
    expect(c.posiciones, isEmpty);
    // Entre dos análisis baja a 9,90 y se recupera a 10,10: pasó por 10,00 después de la orden
    poner('SAN.MC', 10.05, minimo: 9.90, ultimo: 10.10);
    await motor.probarOrdenes(c, madrid(11, 20));
    final p = c.posiciones.single;
    expect(p.entrada, 10.0);
    expect(p.minimoEntrada, isNull); // ese mínimo es posterior a la compra: cuenta para el stop
  });

  test('si el precio no vuelve a bajar, la orden caduca al cierre sin tocar lo aprendido', () async {
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    final c = cartera()..ordenes.add(orden(creada: madrid(11), minimoVisto: 9.95));
    await motor.probarOrdenes(c, madrid(11));
    // Cierra a 10,35 sin volver a mi precio
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.35);
    final avisos = await motor.probarOrdenes(c, madrid(18));
    expect(c.ordenes, isEmpty);
    expect(c.posiciones, isEmpty);
    expect(avisos.single.titulo, 'No he comprado Banco Santander');
    expect(avisos.single.texto, contains('con la sesión ya empezada'));
    expect(c.ordenesNoEjecutadas, 0);
    expect(c.retroceso, 0.25);
  });

  test('recién puesta: si el precio ya es mejor, compra al que hay; si perdió el stop, no', () async {
    // El valor está en 9,85: por debajo de mi precio (10,00) y por encima del stop (9,70)
    poner('SAN.MC', 10.05, minimo: 9.80, ultimo: 9.85);
    var c = cartera()..ordenes.add(orden(creada: madrid(11), minimoVisto: 9.80));
    var avisos = await motor.probarOrdenes(c, madrid(11));
    final p = c.posiciones.single;
    expect(p.entrada, closeTo(9.855, 0.006));
    expect(p.entrada, lessThan(10.0));
    expect(p.stop, 9.7);
    expect(avisos.single.texto, contains('ya estaba por debajo del previsto'));
    // El valor está en 9,60: ya ha perdido el stop previsto
    poner('SAN.MC', 10.05, minimo: 9.55, ultimo: 9.60);
    c = cartera()..ordenes.add(orden(creada: madrid(11), minimoVisto: 9.55));
    avisos = await motor.probarOrdenes(c, madrid(11));
    expect(c.posiciones, isEmpty);
    expect(c.ordenes, isEmpty);
    expect(avisos.single.texto, contains('por debajo del stop'));
  });

  test('las órdenes que una versión anterior dejó para «mañana» pasan a valer hoy', () async {
    // Calculada el martes a media sesión con el cierre del lunes y aplazada al miércoles
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    var c = cartera()..ordenes.add(orden(validaDesde: DateTime(2026, 12, 16)));
    await motor.probarOrdenes(c, madrid(15, 30));
    final o = c.ordenes.single;
    expect(o.validaDesde, martes);
    expect(o.creada, madrid(15, 30));
    expect(o.minimoVisto, 9.95);
    expect(c.posiciones, isEmpty); // la bajada a 9,95 fue antes: no cuenta
    // Si para cuando se revisa esa sesión ya ha terminado, se retira: la señal está vieja
    poner('SAN.MC', 10.05, minimo: 9.95, ultimo: 10.20);
    c = cartera()..ordenes.add(orden(validaDesde: DateTime(2026, 12, 16)));
    final avisos = await motor.probarOrdenes(c, madrid(18));
    expect(c.ordenes, isEmpty);
    expect(c.posiciones, isEmpty);
    expect(avisos.single.titulo, 'Retiro la orden de compra de Banco Santander');
  });

  test('el análisis que llega con la sesión empezada pone las órdenes para hoy', () async {
    // Tres valores con el cierre del lunes y la sesión del martes a medias:
    poner('SAN.MC', 10.0, minimo: 10.01, ultimo: 10.10, semilla: 2); // sube: orden a la espera
    poner('BBVA.MC', 20.0, minimo: 19.78, ultimo: 19.80, semilla: 3); // algo por debajo: compra ya
    poner('TEF.MC', 4.0, minimo: 3.55, ultimo: 3.60, semilla: 4); // −10 %: ha perdido el stop
    final c = cartera()..umbral = -100;
    final avisos = await motor.probarOrdenes(c, madrid(11), senales: true);
    expect(c.ultimaSenal, lunes);
    // Santander: orden para hoy, puesta ahora, que recuerda el mínimo que llevaba
    final o = c.ordenes.single;
    expect(o.simbolo, 'SAN.MC');
    expect(o.fechaSenal, lunes);
    expect(o.validaDesde, martes);
    expect(o.creada, madrid(11));
    expect(o.minimoVisto, 10.01);
    expect(o.entrada, lessThan(10.0));
    final aviso = avisos.firstWhere((a) => a.titulo.contains('Santander'));
    expect(aviso.titulo, startsWith('Orden de compra para hoy'));
    expect(aviso.texto, contains('válida desde ahora, las 11:00, hasta el cierre de la sesión de hoy'));
    // BBVA: el precio ya estaba por debajo del previsto: comprada al momento, más barata
    final p = c.posiciones.single;
    expect(p.simbolo, 'BBVA.MC');
    expect(p.entrada, closeTo(19.81, 0.011));
    expect(p.fechaEntrada, martes);
    // Telefónica: ni orden ni compra
    expect(avisos.any((a) => a.titulo.contains('Telefónica')), isFalse);
  });

  test('a punto de cerrar no se ponen órdenes con el cierre anterior; tras el cierre, las de mañana',
      () async {
    poner('SAN.MC', 10.0, minimo: 10.01, ultimo: 10.10, semilla: 2);
    final c = cartera()..umbral = -100;
    // 17:10: quedan 20 minutos. Se espera al análisis del cierre de hoy
    await motor.probarOrdenes(c, madrid(17, 10), senales: true);
    expect(c.ordenes, isEmpty);
    expect(c.ultimaSenal, isNull);
    // 17:50: con el cierre del martes, orden para el miércoles, la sesión entera
    final avisos = await motor.probarOrdenes(c, madrid(17, 50), senales: true);
    expect(c.ultimaSenal, martes);
    final o = c.ordenes.single;
    expect(o.fechaSenal, martes);
    expect(o.validaDesde, DateTime(2026, 12, 16));
    expect(o.minimoVisto, isNull);
    expect(avisos.firstWhere((a) => a.tipo == 'plan').titulo, startsWith('Orden de compra para mañana'));
  });

  group('compra al momento', () {
    // Orden puesta la víspera: cierre 10,05, compra prevista a 10,00, ATR 0,15.
    // Se compra al momento entre 10,125 (cierre + medio ATR) y 10,20 (cierre + un ATR).
    void sesion({required double maximo, required double ultimo}) {
      final s = serie('SAN.MC', lunes, 320, 10.05);
      s.velas.add(Vela(martes, 10.06, maximo, 10.04, ultimo, 250000));
      al.guardarSerie(s);
    }

    test('si no baja a mi precio y se va hacia arriba, lo compra al precio que hay', () async {
      sesion(maximo: 10.16, ultimo: 10.15);
      final c = cartera(alMomento: true)..ordenes.add(orden(creada: madrid(18, 0, 14)));
      final avisos = await motor.probarOrdenes(c, madrid(11));
      expect(c.ordenes, isEmpty);
      final p = c.posiciones.single;
      expect(p.origen, 'escape');
      expect(p.intradia, isTrue);
      expect(p.entrada, closeTo(10.155, 0.006)); // el precio del momento, con deslizamiento
      expect(p.stopInicial, closeTo(p.entrada - 0.30, 0.006)); // dos ATR por debajo
      expect(p.objetivo, closeTo(p.entrada + 1.20, 0.03)); // cuatro veces lo arriesgado
      expect(p.maxSesiones, Riesgo.sesionesMaximas);
      expect(p.minimoEntrada, 10.04);
      expect(p.motivos.first, contains('comprada al momento'));
      expect(avisos.single.titulo, 'He entrado en Banco Santander (al momento)');
      expect(avisos.single.texto, startsWith('${p.acciones} acciones a ${fmtPrecio(p.entrada)}: '
          '${euros(p.coste)} invertidos en este valor.'));
      expect(avisos.single.texto, contains('se va hacia arriba'));
      expect(p.registrada, madrid(11));
      expect(c.caja, lessThan(10000));
      // La orden prevista no se cumplió: aprende a poner el precio algo más cerca
      expect(c.ordenesNoEjecutadas, 1);
      expect(c.retroceso, lessThan(0.25));
    });

    test('si sube poco, espera; si cuando lo ve ya ha subido demasiado, no lo persigue', () async {
      // +0,5 %: todavía no se ha escapado
      sesion(maximo: 10.11, ultimo: 10.10);
      var c = cartera(alMomento: true)..ordenes.add(orden(creada: madrid(18, 0, 14)));
      await motor.probarOrdenes(c, madrid(11));
      expect(c.posiciones, isEmpty);
      expect(c.ordenes, hasLength(1));
      // Está en 10,40 (más de un ATR sobre el cierre): tarde
      sesion(maximo: 10.42, ultimo: 10.40);
      c = cartera(alMomento: true)..ordenes.add(orden(creada: madrid(18, 0, 14)));
      await motor.probarOrdenes(c, madrid(11));
      expect(c.posiciones, isEmpty);
      expect(c.ordenes, hasLength(1));
      // Ha vuelto a 10,15, pero hoy ya llegó a 10,42: tampoco
      sesion(maximo: 10.42, ultimo: 10.15);
      await motor.probarOrdenes(c, madrid(11, 30));
      expect(c.posiciones, isEmpty);
      expect(c.ordenes, hasLength(1));
    });

    test('no compra al momento fuera de la franja ni si está desactivado', () async {
      sesion(maximo: 10.16, ultimo: 10.15);
      // 9:10: la sesión acaba de abrir (los precios llegan con retraso)
      var c = cartera(alMomento: true)..ordenes.add(orden(creada: madrid(18, 0, 14)));
      await motor.probarOrdenes(c, madrid(9, 10));
      expect(c.posiciones, isEmpty);
      // Desactivado en Configuración
      c = cartera()..ordenes.add(orden(creada: madrid(18, 0, 14)));
      await motor.probarOrdenes(c, madrid(11));
      expect(c.posiciones, isEmpty);
      expect(c.ordenes, hasLength(1));
    });

    test('si antes ha bajado a mi precio, manda la orden prevista', () async {
      // Bajó a 9,98 (orden cumplida a 10,00) y luego subió a 10,15
      final s = serie('SAN.MC', lunes, 320, 10.05);
      s.velas.add(Vela(martes, 10.06, 10.16, 9.98, 10.15, 250000));
      al.guardarSerie(s);
      final c = cartera(alMomento: true)..ordenes.add(orden(creada: madrid(18, 0, 14)));
      await motor.probarOrdenes(c, madrid(11));
      final p = c.posiciones.single;
      expect(p.entrada, 10.0);
      expect(p.origen, '');
    });

    test('la preferencia se guarda con la cartera', () {
      Cartera releer(Map<String, dynamic> j) =>
          Cartera.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(releer(cartera().toJson()).compraAlMomento, isFalse);
      expect(releer(cartera(alMomento: true).toJson()).compraAlMomento, isTrue);
      // Una cartera guardada por una versión anterior: activada
      expect(releer(cartera().toJson()..remove('alMomento')).compraAlMomento, isTrue);
    });
  });
}
