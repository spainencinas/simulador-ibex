// Señal a señal (sin capital ni aprendizaje por medio): ¿cómo salen las operaciones si
// se entra en el precio previsto o al momento, cuando el valor se escapa hacia arriba?
// Se lanza con "[investigacion] prueba=entradas" en el commit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('entrar en el precio previsto o al momento', () async {
    final dir = Directory.systemTemp.createTempSync('entradas');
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

    String linea(Map e) => '${e['casos'].toString().padLeft(5)} casos · '
        '${(e['aciertosPct'] as num).toStringAsFixed(1)} % aciertos · media '
        '${(e['mediaPct'] as num) >= 0 ? '+' : ''}${(e['mediaPct'] as num).toStringAsFixed(2)} % '
        '(± ${(e['errorPct'] as num).toStringAsFixed(2)})';

    const variantes = [
      [0.0, 1.0, 0.10],
      [0.10, 1.0, 0.10],
      [0.25, 1.0, 0.10],
      [0.25, 1.0, 0.25],
      [0.25, 1.5, 0.10],
      [0.25, 2.0, 0.10],
      [0.50, 1.0, 0.10],
      [0.50, 1.5, 0.10],
      [0.50, 1.5, 0.25],
      [0.75, 1.5, 0.10],
      [1.00, 2.0, 0.10],
    ];
    for (final m in ['espana', 'eeuu']) {
      for (final desde in [2005, 2015, 2021]) {
        for (final umbral in [4.5, 5.5]) {
          final t = DateTime.now();
          final r = medirEntradas({
            'ruta': dir.path,
            'anioDesde': desde,
            'mercado': m,
            'importe': 2000.0,
            'umbral': umbral,
            'variantes': variantes,
          });
          if (r['error'] != null) {
            print('$m desde $desde: ERROR ${r['error']}');
            continue;
          }
          print('\n===== $m desde $desde · umbral $umbral · ${r['senales']} señales '
              '(${DateTime.now().difference(t).inSeconds} s) =====');
          print('  solo en el precio previsto:        ${linea(r['soloLimite'] as Map)}');
          print('  si no se compró, el valor hizo en 5 sesiones: ${linea(r['sinEntrar5'] as Map)}');
          for (final v in r['variantes'] as List) {
            print('  al momento desde +${v['min']} hasta +${v['max']} ATR (retraso ${v['retraso']}):');
            print('      las compradas al momento:      ${linea(v['alMomento'] as Map)}');
            print('      las compradas en el precio:    ${linea(v['limite'] as Map)}');
            print('      todas juntas:                  ${linea(v['todas'] as Map)}');
          }
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
