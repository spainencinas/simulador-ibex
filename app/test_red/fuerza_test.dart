// ¿Sirve vender lo que ha perdido fuerza para dejar sitio a otro valor? Prueba histórica
// con cartera (10.000 €, 5 operaciones de 2.000 €) y varias formas de hacerlo.
// Se lanza con "[investigacion] prueba=fuerza". En claro solo salen resultados agregados.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('vender lo que pierde fuerza', () async {
    final dir = Directory.systemTemp.createTempSync('fuerza');
    final motor = Motor(Almacen(dir.path));
    final errores = await motor.actualizarDatos({
      simboloIndice,
      simboloIndiceEeuu,
      ...valoresDe(Mercado.espana).keys,
      ...valoresDe(Mercado.eeuu).keys,
    }, reintentarFallidos: true);
    print('sin datos: ${errores.length}');
    String f(num x, [int d = 2]) => '${x >= 0 ? '+' : ''}${x.toStringAsFixed(d)}';
    final variantes = <String, Map<String, dynamic>?>{
      'sin rotar': null,
      for (final desde in [5, 10, 20])
        for (final g in [0.0, 1.0, 99.0])
          for (final k in [5, 10])
            'hueco d$desde g$g k$k': {'desde': desde, 'g': g, 'k': k},
      for (final desde in [10, 20])
        for (final g in [0.0, 1.0])
          'siempre d$desde g$g k10': {'desde': desde, 'g': g, 'k': 10, 'siempre': true},
    };
    for (final m in ['espana', 'eeuu']) {
      for (final maxOps in [5, 3]) {
        print('\n== $m, $maxOps operaciones a la vez');
        for (final e in variantes.entries) {
          final r = entrenarConHistorico({
            'ruta': dir.path,
            'mercado': m,
            'capital': 10000.0,
            'importe': 10000.0 / maxOps,
            'maxOps': maxOps,
            if (e.value != null) 'rotar': e.value,
          });
          if (r['error'] != null) {
            print('ERROR ${r['error']}');
            break;
          }
          print('${e.key.padRight(24)} anual ${f(r['rentabilidadAnualPct'] as num)} % · '
              'mes ${f(r['mensualMediaPct'] as num)} % · meses>=10 %: ${r['mesesSobre10']}/'
              '${r['meses']} · caída ${f(r['caidaMaxPct'] as num, 0)} % · ops ${r['operaciones']} · '
              'aciertos ${(r['aciertosPct'] as num).toStringAsFixed(0)} % · rotadas ${r['rotadas']} '
              '(${f(r['rotadasMediaPct'] as num)} %) · sin hueco ${r['senalesSinHueco']} · '
              'llena ${(r['diasLlenaPct'] as num).toStringAsFixed(0)} % · índice '
              '${f(r['ibexAnualPct'] as num)} %');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
