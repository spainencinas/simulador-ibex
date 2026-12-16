// Señal a señal: ¿cómo salen las operaciones según se mueva el stop mientras el valor sube?
// Se lanza con "[investigacion] prueba=salidas" en el commit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('formas de mover el stop', () async {
    final dir = Directory.systemTemp.createTempSync('salidas');
    final al = Almacen(dir.path);
    final motor = Motor(al);
    final t0 = DateTime.now();
    final errores = await motor.actualizarDatos({
      simboloIndice,
      simboloIndiceEeuu,
      ...valoresDe(Mercado.espana).keys,
      ...valoresDe(Mercado.eeuu).keys,
    }, reintentarFallidos: true);
    print('Descarga: ${DateTime.now().difference(t0).inSeconds} s, sin datos ${errores.length}');

    final variantes = [
      {'nombre': 'como hasta ahora (a la entrada cuando gana 1R)', 'seguir': 'no'},
      {'nombre': 'sigue al cierre a 1R desde el principio', 'seguir': 'cierre', 'distancia': 1.0},
      {'nombre': 'sigue a 1R cuando ya gana 1R', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0},
      {'nombre': 'sigue a 1R cuando ya gana 0,75R', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 0.75},
      {'nombre': 'sigue a 1R cuando ya gana 0,5R', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 0.5},
      {'nombre': 'sigue a 0,75R cuando ya gana 1R', 'seguir': 'cierre', 'distancia': 0.75, 'desde': 1.0},
      {'nombre': 'sigue a 0,5R cuando ya gana 1R', 'seguir': 'cierre', 'distancia': 0.5, 'desde': 1.0},
      {'nombre': 'sigue a 1R cuando ya gana 1,5R', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.5},
      {'nombre': 'a escalones de medio R', 'seguir': 'escalones'},
      // Con más recorrido: objetivo más lejos o sin objetivo
      {'nombre': 'como hasta ahora, objetivo 3R, 30 ses', 'seguir': 'no', 'objetivoR': 3.0, 'sesiones': 30},
      {'nombre': 'sigue a 1R desde 1R, objetivo 3R, 30 ses', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0, 'objetivoR': 3.0, 'sesiones': 30},
      {'nombre': 'sigue a 1,5R desde 1,5R, objetivo 3R, 30 ses', 'seguir': 'cierre', 'distancia': 1.5, 'desde': 1.5, 'objetivoR': 3.0, 'sesiones': 30},
      {'nombre': 'como hasta ahora, objetivo 4R, 40 ses', 'seguir': 'no', 'objetivoR': 4.0, 'sesiones': 40},
      {'nombre': 'sigue a 1R desde 1R, objetivo 4R, 40 ses', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0, 'objetivoR': 4.0, 'sesiones': 40},
      {'nombre': 'como hasta ahora, sin objetivo, 40 ses', 'seguir': 'no', 'objetivo': false, 'sesiones': 40},
      {'nombre': 'sigue a 1R desde 1R, sin objetivo, 40 ses', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0, 'objetivo': false, 'sesiones': 40},
      {'nombre': 'sigue a 1,5R desde 1,5R, sin objetivo, 40 ses', 'seguir': 'cierre', 'distancia': 1.5, 'desde': 1.5, 'objetivo': false, 'sesiones': 40},
      {'nombre': 'sigue a 2R desde 2R, sin objetivo, 40 ses', 'seguir': 'cierre', 'distancia': 2.0, 'desde': 2.0, 'objetivo': false, 'sesiones': 40},
      {'nombre': 'a escalones de medio R, sin objetivo, 40 ses', 'seguir': 'escalones', 'objetivo': false, 'sesiones': 40},
      {'nombre': 'como hasta ahora, sin objetivo, 20 ses', 'seguir': 'no', 'objetivo': false},
      {'nombre': 'sigue a 1R desde 1R, sin objetivo, 20 ses', 'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0, 'objetivo': false},
    ];
    String f(num x, [int d = 2]) => '${x >= 0 ? '+' : ''}${x.toStringAsFixed(d)}';
    for (final m in ['espana', 'eeuu']) {
      for (final desde in [2005, 2015]) {
        final r = medirSalidas({
          'ruta': dir.path,
          'anioDesde': desde,
          'mercado': m,
          'importe': 2000.0,
          'variantes': variantes,
        });
        if (r['error'] != null) {
          print('$m desde $desde: ERROR ${r['error']}');
          continue;
        }
        print('\n===== $m desde $desde · ${r['operaciones']} operaciones =====');
        for (final v in r['variantes'] as List) {
          print('  ${(v['nombre'] as String).padRight(56)} media ${f(v['mediaPct'] as num)} % '
              '(± ${(v['errorPct'] as num).toStringAsFixed(2)}) · aciertos '
              '${(v['aciertosPct'] as num).toStringAsFixed(1)} % · ${(v['sesiones'] as num).toStringAsFixed(1)} ses · '
              'stop ${(v['porStopPct'] as num).toStringAsFixed(0)} % objetivo '
              '${(v['porObjetivoPct'] as num).toStringAsFixed(0)} % plazo '
              '${(v['porPlazoPct'] as num).toStringAsFixed(0)} % · devuelve '
              '${(v['devueltoPct'] as num).toStringAsFixed(2)} %');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
