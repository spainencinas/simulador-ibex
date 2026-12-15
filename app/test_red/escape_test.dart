// ¿Qué habría pasado en el histórico si, además de comprar en el precio previsto, se
// comprara al momento cuando el valor no baja y se escapa hacia arriba?
// Se lanza con "[investigacion] prueba=escape" en el commit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('compra al momento frente a solo orden limitada', () async {
    final dir = Directory.systemTemp.createTempSync('escape');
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

    String n(num? x, [int d = 2]) => x == null ? '-' : x.toStringAsFixed(d);
    void fila(String etiqueta, Map<String, dynamic> r) {
      if (r['error'] != null) {
        print('$etiqueta: ERROR ${r['error']}');
        return;
      }
      final pe = r['porEntrada'] as Map;
      String tipo(String k) {
        final e = pe[k] as Map;
        return '${e['operaciones']} ops, ${n(e['aciertosPct'] as num, 1)} % aciertos, '
            'media ${n(e['mediaPct'] as num)} %, ${n(e['mediaR'] as num)} R';
      }

      print('$etiqueta: anual ${n(r['rentabilidadAnualPct'] as num)} % (índice '
          '${n(r['ibexAnualPct'] as num)} %) · caída máx ${n(r['caidaMaxPct'] as num, 1)} % · '
          '${r['operaciones']} ops · aciertos ${n(r['aciertosPct'] as num, 1)} % · factor '
          '${n(r['factorBeneficio'] as num?)} · órdenes en precio ${r['ordenesEjecutadas']} de '
          '${(r['ordenesEjecutadas'] as num) + (r['ordenesNoEjecutadas'] as num)}\n'
          '      en el precio previsto: ${tipo('limite')}\n'
          '      al momento:            ${tipo('alMomento')}');
    }

    for (final m in ['espana', 'eeuu']) {
      for (final desde in [2005, 2015]) {
        Map<String, dynamic> correr(Map<String, dynamic> extra) => entrenarConHistorico({
              'ruta': dir.path,
              'anioDesde': desde,
              'mercado': m,
              'capital': 10000.0,
              'importe': 2000.0,
              'maxOps': 5,
              ...extra,
            });
        print('\n===== $m desde $desde =====');
        fila('SOLO ORDEN LIMITADA', correr({'escape': false}));
        for (final (mn, mx, re) in [
          (0.0, 1.0, 0.10),
          (0.10, 1.0, 0.10),
          (0.25, 1.0, 0.10),
          (0.25, 1.0, 0.25),
          (0.25, 2.0, 0.10),
          (0.50, 1.0, 0.10),
          (0.50, 1.5, 0.10),
          (0.75, 1.5, 0.10),
        ]) {
          fila('AL MOMENTO desde +$mn ATR hasta +$mx ATR (retraso $re)',
              correr({'escape': true, 'escapeMin': mn, 'escapeMax': mx, 'escapeRetraso': re}));
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
