// La ficha de una operación: entrada, stop inicial y modificado, objetivo y venta, en
// cifras y dibujados sobre el gráfico.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/ui/detalle.dart';
import 'package:simulador_ibex/ui/grafico.dart';
import 'package:simulador_ibex/ui/historial.dart';
import 'package:simulador_ibex/ui/operacion.dart';

/// [n] sesiones de lunes a viernes que acaban el viernes 11 de diciembre de 2026. El
/// cierre de cada una lo da [cierre] según cuántas sesiones faltan para la última
/// (0 = la última).
Serie serie(String simbolo, int n, double Function(int faltan) cierre) {
  final fechas = <DateTime>[];
  var d = DateTime(2026, 12, 11);
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final velas = <Vela>[];
  for (var k = n - 1; k >= 0; k--) {
    final c = cierre(k);
    final abre = velas.isEmpty ? c : velas.last.cierre;
    velas.add(Vela(fechas[k], abre, (abre > c ? abre : c) * 1.004, (abre < c ? abre : c) * 0.996, c,
        500000));
  }
  return Serie(simbolo, velas, const []);
}

/// Los cierres de las nueve últimas sesiones (del 1 al 11 de diciembre): la compra es
/// el día 1 a 10,00 con el stop en 9,70 (arriesga 0,30) y el objetivo en 11,20.
const _cierres = [10.02, 10.08, 10.20, 10.15, 10.32, 10.45, 10.40, 10.62, 10.55];

double _cierre(int faltan) => faltan < _cierres.length ? _cierres[_cierres.length - 1 - faltan] : 10.0;

/// La posición tal como la habría llevado el simulador: el stop sube al cierre de cada
/// sesión con la regla de la app.
Posicion posicionSobre(Serie s) {
  final iE = s.velas.length - _cierres.length;
  final p = Posicion(
    simbolo: s.simbolo,
    empresa: 'Repsol',
    fechaSenal: s.velas[iE - 1].fecha,
    fechaEntrada: s.velas[iE].fecha,
    entrada: 10.0,
    stopInicial: 9.70,
    objetivo: 11.20,
    coste: 2002,
    puntuacion: 6,
    acciones: 200,
    condiciones: const {},
    motivos: const ['+ Tendencia alcista'],
    stop: 9.70,
    ultimoPrecio: 10.0,
    maxSesiones: 40,
  );
  for (var i = iE; i < s.velas.length; i++) {
    final v = s.velas[i];
    final nuevo = stopDeSeguimiento(
        entrada: p.entrada, stopInicial: p.stopInicial, stopActual: p.stop, cierre: v.cierre);
    if (nuevo > p.stop) {
      p.stop = nuevo;
      p.cambiosStop.add(CambioStop(v.fecha, nuevo));
    }
    p.sesiones++;
    p.ultimaRevisada = v.fecha;
    p.ultimoPrecio = v.cierre;
  }
  return p;
}

Operacion operacionCerrada(Serie s, {double salida = 10.15}) {
  final n = s.velas.length;
  return Operacion(
    simbolo: s.simbolo,
    empresa: 'Repsol',
    fechaEntrada: s.velas[n - 30].fecha,
    fechaSalida: s.velas[n - 16].fecha,
    entrada: 10.0,
    stopInicial: 9.70,
    objetivo: 11.20,
    salida: salida,
    coste: 2002,
    resultadoEur: 24.0,
    resultadoPct: 1.2,
    puntuacion: 6,
    acciones: 200,
    sesiones: 15,
    motivoSalida: 'stop subido',
    leccion: 'El stop subido dejó la operación en positivo.',
    condiciones: const {},
    stopFinal: 10.15,
    cambiosStop: [
      CambioStop(s.velas[n - 26].fecha, 9.85),
      CambioStop(s.velas[n - 20].fecha, 10.15),
    ],
  );
}

void main() {
  group('con qué cierre vuelve a subir el stop', () {
    double? proximo(double stop) => cierreParaSubirElStop(
        entrada: 10.0, stopInicial: 9.70, stopActual: stop, objetivo: 11.20);
    double tras(double stop, double cierre) => stopDeSeguimiento(
        entrada: 10.0, stopInicial: 9.70, stopActual: stop, cierre: cierre);

    test('es el primer cierre con el que la regla lo mueve', () {
      // Sin mover: sube la mitad de lo que sube el valor, en escalones de 0,03
      expect(proximo(9.70), closeTo(10.06, 1e-9));
      expect(tras(9.70, 10.05), 9.70);
      expect(tras(9.70, 10.06), closeTo(9.73, 1e-9));
      // Al ganar lo que arriesga (10,30) pasa al precio de compra
      expect(proximo(9.82), closeTo(10.30, 1e-9));
      expect(tras(9.82, 10.30), closeTo(10.0, 1e-9));
      expect(proximo(10.0), closeTo(10.36, 1e-9));
      // En cualquier punto: un céntimo menos no lo mueve
      var stop = 9.70;
      for (final cierre in [10.07, 10.2, 10.31, 10.5, 10.77, 11.0]) {
        stop = tras(stop, cierre);
        final p = proximo(stop)!;
        expect(tras(stop, p), greaterThan(stop), reason: 'cierre $cierre');
        expect(tras(stop, p - 0.01), stop, reason: 'cierre $cierre');
      }
    });

    test('cuando para subirlo habría que llegar al objetivo, ya no sube', () {
      expect(proximo(tras(9.70, 11.19)), isNull);
      // Una operación que no arriesga nada (datos raros) no rompe
      expect(
          cierreParaSubirElStop(entrada: 10, stopInicial: 10, stopActual: 10, objetivo: 11),
          isNull);
    });
  });

  group('el tramo que se dibuja', () {
    final s = serie('REP.MC', 320, _cierre);
    final n = s.velas.length;

    test('operación abierta: desde antes de la compra hasta hoy, con el stop en su sitio', () {
      final p = posicionSobre(s);
      // La regla ha subido el stop cinco veces en nueve sesiones
      expect(p.cambiosStop.map((x) => x.stop),
          [closeTo(9.73, 1e-9), closeTo(9.79, 1e-9), closeTo(10.0, 1e-9), closeTo(10.06, 1e-9), closeTo(10.15, 1e-9)]);
      final v = ventanaDeOperacion(s.velas, p.fechaEntrada)!;
      expect(v.hasta, n);
      expect(v.hasta - v.desde, 41); // con pocas sesiones se enseñan al menos 40 de antes
      final velas = s.velas.sublist(v.desde, v.hasta);
      final t = TrazoOperacion.dePosicion(velas, p);
      expect(t.iEntrada, 32);
      expect(velas[t.iEntrada].fecha, DateTime(2026, 12, 1));
      expect(t.cerrada, isFalse);
      expect(t.stopAhora, closeTo(10.15, 1e-9));
      expect(t.pasos.map((x) => velas[x.i].fecha.day), [2, 3, 7, 8, 10]);
      // Lleva 9 sesiones de 40: quedan 31 desde la última revisada (la 40 de lo dibujado)
      expect(t.iPlazo, 40 + 31);
    });

    test('operación cerrada: hasta unas sesiones después de la venta', () {
      final o = operacionCerrada(s);
      final v = ventanaDeOperacion(s.velas, o.fechaEntrada, salida: o.fechaSalida)!;
      expect(v.desde, n - 30 - 30);
      expect(v.hasta, n - 16 + 8 + 1);
      final velas = s.velas.sublist(v.desde, v.hasta);
      final t = TrazoOperacion.deOperacion(velas, o);
      expect(t.iEntrada, 30);
      expect(t.iSalida, 44);
      expect(t.salida, 10.15);
      expect(t.ganada, isTrue);
      expect(t.pasos.map((x) => x.i), [34, 40]);
      expect(t.iPlazo, isNull);
    });

    test('una operación anterior a los precios guardados no se dibuja', () {
      final corta = Serie('REP.MC', s.velas.sublist(n - 10), const []);
      expect(
          ventanaDeOperacion(corta.velas, DateTime(2026, 1, 12), salida: DateTime(2026, 2, 2)),
          isNull);
      // Si solo la compra es anterior, se dibuja desde el principio
      final v = ventanaDeOperacion(corta.velas, DateTime(2026, 1, 12), salida: corta.velas[4].fecha)!;
      expect(v.desde, 0);
    });
  });

  group('en la ficha del valor', () {
    late Almacen al;
    late Serie s;
    setUp(() {
      al = Almacen(Directory.systemTemp.createTempSync('operacion').path);
      s = serie('REP.MC', 320, _cierre);
      al.guardarSerie(s);
      al.guardarSerie(serie('^IBEX', 320, (_) => 11000.0));
    });

    Future<void> abrir(WidgetTester tester, Widget pantalla) async {
      // Ancho de sobra: en las pruebas cada letra es un cuadrado y todo ocupa el doble
      // (cómo queda en un móvil se mira en test_pantallas, con las letras de verdad)
      tester.view.physicalSize = const Size(2400, 12000);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: pantalla));
      await tester.pump();
    }

    testWidgets('una posición abierta enseña entrada, stop inicial y modificado, y objetivo',
        (tester) async {
      final p = posicionSobre(s);
      await abrir(tester, PantallaDetalle(almacen: al, simbolo: 'REP.MC', posicion: p));
      expect(find.text('ESTA OPERACIÓN'), findsOneWidget);
      expect(find.text('Entrada'), findsOneWidget);
      expect(find.text('10,000 €\n01/12/2026'), findsOneWidget);
      expect(find.text('Stop inicial'), findsOneWidget);
      expect(find.text('Stop modificado'), findsOneWidget);
      expect(find.text('Objetivo (salida)'), findsOneWidget);
      expect(find.textContaining('He subido el stop 5 veces; nunca lo bajo.'), findsOneWidget);
      expect(find.textContaining('Volverá a subir cuando una sesión cierre en 10,660 € o más.'),
          findsOneWidget);
      expect(find.text('Subidas del stop'), findsOneWidget);
      expect(find.text('02/12 · de 9,700 € a 9,730 €'), findsOneWidget);
      expect(find.text('10/12 · de 10,060 € a 10,150 €'), findsOneWidget);
      expect(
          find.textContaining('Lleva 9 sesiones de un plazo de 40: si en las 31 que quedan'),
          findsOneWidget);
      expect(find.textContaining('Escalera roja: el stop, que solo sube'), findsOneWidget);
      expect(find.textContaining('verde fuerte: lo que el stop ya asegura'), findsOneWidget);
      expect(find.byType(GraficoPrecio), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 25)); // la búsqueda de noticias, que no hay red
    });

    testWidgets('recién comprada: el stop aún no se ha movido y dice cuándo empezará',
        (tester) async {
      final p = Posicion(
        simbolo: 'REP.MC',
        empresa: 'Repsol',
        fechaSenal: DateTime(2026, 12, 10),
        fechaEntrada: DateTime(2026, 12, 11),
        entrada: 10.5,
        stopInicial: 10.2,
        objetivo: 11.7,
        coste: 2102,
        puntuacion: 6,
        acciones: 200,
        condiciones: const {},
        motivos: const [],
        stop: 10.2,
        ultimoPrecio: 10.55,
        intradia: true,
        origen: 'escape',
        maxSesiones: 40,
      );
      await abrir(tester, PantallaDetalle(almacen: al, simbolo: 'REP.MC', posicion: p));
      expect(find.text('No se ha\nmovido'), findsOneWidget);
      expect(find.textContaining('El stop sigue donde lo puse al comprar'), findsOneWidget);
      expect(find.textContaining('Empezará a subir cuando una sesión cierre en 10,560 € o más.'),
          findsOneWidget);
      expect(find.textContaining('al momento, al ver que se iba hacia arriba'), findsOneWidget);
      expect(find.textContaining('El plazo es de 40 sesiones y aún no ha cerrado ninguna'),
          findsOneWidget);
      expect(find.text('Subidas del stop'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 25));
    });

    testWidgets('del historial se abre la operación cerrada con su compra y su venta',
        (tester) async {
      final o = operacionCerrada(s);
      final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5)
        ..operaciones.add(o);
      await abrir(tester, Scaffold(body: PantallaHistorial(cartera: c, almacen: al)));
      await tester.tap(find.text('Repsol'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verla en el gráfico'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('ESTA OPERACIÓN (CERRADA)'), findsOneWidget);
      expect(find.text('Salida'), findsWidgets);
      expect(find.textContaining('el otro punto, la venta'), findsOneWidget);
      expect(find.textContaining('se vendió por: stop subido.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 25));
    });

    testWidgets('una operación más antigua que los precios guardados lo dice y no falla',
        (tester) async {
      final o = Operacion(
        simbolo: 'REP.MC',
        empresa: 'Repsol',
        fechaEntrada: DateTime(2024, 3, 4),
        fechaSalida: DateTime(2024, 3, 20),
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 10.6,
        salida: 9.7,
        coste: 2002,
        resultadoEur: -64.0,
        resultadoPct: -3.2,
        puntuacion: 6,
        acciones: 200,
        sesiones: 12,
        motivoSalida: 'stop loss',
        leccion: '',
        condiciones: const {},
      );
      await abrir(tester, PantallaDetalle(almacen: al, simbolo: 'REP.MC', operacion: o));
      expect(find.text('ESTA OPERACIÓN (CERRADA)'), findsOneWidget);
      expect(find.textContaining('no puedo dibujarla en el gráfico'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 25));
    });
  });

  test('las frases de la ficha', () {
    expect(fraseDelPlazo(39, 40), startsWith('Lleva 39 sesiones de un plazo de 40: si en la próxima'));
    expect(fraseDelPlazo(1, 20), startsWith('Lleva 1 sesión de un plazo de 20: si en las 19 que quedan'));
    expect(comoSeCompro(ruptura: true, origen: '', intradia: true), 'por una subida fuerte');
    expect(comoSeCompro(ruptura: false, origen: '', intradia: false), '');
    expect(comoSeCompro(ruptura: false, origen: '', intradia: true), 'a mitad de sesión');
  });
}
