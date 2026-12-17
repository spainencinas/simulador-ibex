// Dibuja la ficha de un valor con una operación abierta y con una cerrada, tal como se
// ven en el móvil, y deja las imágenes en test_pantallas/imagenes. Se lanza en GitHub con
// "[pantallas]" en el mensaje del commit.
//
// Los precios son inventados (un paseo con semilla fija); el stop sube con la regla de
// la app, sesión a sesión.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/ui/detalle.dart';

import 'banco.dart';

/// Sesiones de lunes a viernes hasta el 11/12/2026: un paseo que desemboca en los
/// cierres [finales] (los de las últimas sesiones).
Serie serieDeEjemplo(String simbolo, List<double> finales, {int n = 320, int semilla = 7}) {
  final rng = math.Random(semilla);
  final fechas = <DateTime>[];
  var d = DateTime(2026, 12, 11);
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final cierres = List<double>.filled(n, 0);
  for (var k = 0; k < finales.length; k++) {
    cierres[n - finales.length + k] = finales[k];
  }
  for (var i = n - finales.length - 1; i >= 0; i--) {
    cierres[i] = cierres[i + 1] / (1 + (rng.nextDouble() - 0.47) * 0.022);
  }
  final velas = <Vela>[];
  for (var i = 0; i < n; i++) {
    final c = cierres[i];
    final abre = i == 0 ? c : cierres[i - 1] * (1 + (rng.nextDouble() - 0.5) * 0.006);
    final alto = math.max(abre, c) * (1 + rng.nextDouble() * 0.007);
    final bajo = math.min(abre, c) * (1 - rng.nextDouble() * 0.007);
    velas.add(Vela(fechas[n - 1 - i], abre, alto, bajo, c, 400000 + rng.nextInt(300000).toDouble()));
  }
  return Serie(simbolo, velas, const []);
}

Future<void> dibujar(WidgetTester tester, Widget pantalla, String imagen) async {
  tester.view.physicalSize = const Size(1080, 4500); // 360 puntos de ancho
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(appEntera(pantalla));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/$imagen.png'));
  // Con las letras de verdad y el ancho de un móvil: nada se sale de su sitio
  expect(tester.takeException(), isNull);
  await tester.pump(const Duration(seconds: 25)); // la búsqueda de noticias (aquí no hay red)
}

void main() {
  testWidgets('ficha con una operación abierta', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    // Compra a 14,00 con el stop en 13,40 (arriesga 0,60) y el objetivo en 16,40
    const finales = [
      14.05, 14.18, 14.10, 14.32, 14.48, 14.41, 14.66, 14.80, 14.72, 14.95, 15.10, 15.02, 15.24,
      15.18,
    ];
    final s = serieDeEjemplo('IBE.MC', finales);
    final iE = s.velas.length - finales.length;
    // El día de la compra el precio bajó hasta la orden
    final v0 = s.velas[iE];
    s.velas[iE] = Vela(v0.fecha, 14.06, 14.12, 13.96, v0.cierre, v0.volumen);
    al.guardarSerie(s);
    al.guardarSerie(serieDeEjemplo('^IBEX', const [11800.0], semilla: 3));
    final p = Posicion(
      simbolo: 'IBE.MC',
      empresa: 'Iberdrola',
      fechaSenal: s.velas[iE - 1].fecha,
      fechaEntrada: s.velas[iE].fecha,
      entrada: 14.0,
      stopInicial: 13.40,
      objetivo: 16.40,
      coste: 1989.99,
      puntuacion: 6.5,
      acciones: 142,
      condiciones: const {},
      motivos: const ['+ Tendencia alcista', '+ Cruce de la media de 14 sobre la de 50'],
      stop: 13.40,
      ultimoPrecio: 14.0,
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
    await dibujar(tester, PantallaDetalle(almacen: al, simbolo: 'IBE.MC', posicion: p),
        'operacion_abierta');
  });

  testWidgets('ficha con una operación recién comprada', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    final s = serieDeEjemplo('TEF.MC', const [4.062], semilla: 11);
    final ultima = s.velas.last;
    s.velas[s.velas.length - 1] = Vela(ultima.fecha, 4.01, 4.075, 3.992, 4.062, ultima.volumen);
    al.guardarSerie(s);
    al.guardarSerie(serieDeEjemplo('^IBEX', const [11800.0], semilla: 3));
    final p = Posicion(
      simbolo: 'TEF.MC',
      empresa: 'Telefónica',
      fechaSenal: s.velas[s.velas.length - 2].fecha,
      fechaEntrada: ultima.fecha,
      entrada: 4.0,
      stopInicial: 3.88,
      objetivo: 4.48,
      coste: 2002.0,
      puntuacion: 5.5,
      acciones: 500,
      condiciones: const {},
      motivos: const ['+ Tendencia alcista'],
      stop: 3.88,
      ultimoPrecio: 4.062,
      maxSesiones: 40,
    );
    await dibujar(tester, PantallaDetalle(almacen: al, simbolo: 'TEF.MC', posicion: p),
        'operacion_nueva');
  });

  testWidgets('ficha con una operación cerrada', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    // Compra a 13,00 con el stop en 12,50 y el objetivo en 15,00: sube, el stop la sigue
    // y al darse la vuelta se vende en el stop subido. Después, lo que hizo el precio.
    const finales = [
      13.06, 13.21, 13.34, 13.52, 13.63, 13.80, 13.74, 13.92, 13.61, 13.12, // la operación
      13.02, 12.88, 12.95, 13.10, 12.90, 12.76, 12.84, 12.70, 12.91, 13.05, 13.15, 13.08,
    ];
    final s = serieDeEjemplo('ACS.MC', finales, semilla: 5);
    final n = s.velas.length;
    final iE = n - finales.length;
    final v0 = s.velas[iE];
    s.velas[iE] = Vela(v0.fecha, 13.05, 13.11, 12.96, v0.cierre, v0.volumen);
    al.guardarSerie(s);
    al.guardarSerie(serieDeEjemplo('^IBEX', const [11800.0], semilla: 3));
    // La misma cuenta que hace el simulador: vende si el mínimo toca el stop; si no, al
    // cierre lo sube
    var stop = 12.50;
    final cambios = <CambioStop>[];
    var iS = iE;
    for (var i = iE; i < n; i++) {
      final v = s.velas[i];
      if (i > iE && v.minimo <= stop) {
        iS = i;
        break;
      }
      final nuevo =
          stopDeSeguimiento(entrada: 13.0, stopInicial: 12.50, stopActual: stop, cierre: v.cierre);
      if (nuevo > stop) {
        stop = nuevo;
        cambios.add(CambioStop(v.fecha, nuevo));
      }
    }
    final o = Operacion(
      simbolo: 'ACS.MC',
      empresa: 'ACS',
      fechaEntrada: s.velas[iE].fecha,
      fechaSalida: s.velas[iS].fecha,
      entrada: 13.0,
      stopInicial: 12.50,
      objetivo: 15.0,
      salida: stop,
      coste: 2002.0,
      resultadoEur: 154 * stop * 0.9985 - 2002.0,
      resultadoPct: (154 * stop * 0.9985 - 2002.0) / 2002.0 * 100,
      puntuacion: 6,
      acciones: 154,
      sesiones: iS - iE + 1,
      motivoSalida: 'stop subido',
      leccion: 'Llegó a ganar más de lo que arriesgaba y se dio la vuelta: el stop subido dejó '
          'la operación en positivo.',
      condiciones: const {},
      stopFinal: stop,
      cambiosStop: cambios,
    );
    await dibujar(tester, PantallaDetalle(almacen: al, simbolo: 'ACS.MC', operacion: o),
        'operacion_cerrada');
  });
}
