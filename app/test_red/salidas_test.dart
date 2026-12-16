// Señal a señal: ¿cómo salen las operaciones según se mueva el stop mientras el valor sube?
// Se lanza con "[investigacion] prueba=salidas" en el commit.
//
// Cruza formas de llevar el stop (filas) con el objetivo y el plazo (tablas). De cada
// combinación: resultado medio por operación ya con comisiones, diferencia con lo que hacía
// la 0.7.5 operación a operación (con su margen de error), resultado frente al índice en
// los mismos días, aciertos, pérdida media de las que pierden, ganancia media de las que
// ganan, sesiones y el resultado en cada mitad del periodo (antes y después de 2016).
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

    // "antes" = lo que hace el stop mientras la operación gana menos de lo que arriesgaba
    // (1R); "ritmo" = cuánto sube después por cada 1 que sube el cierre
    const nada = {'seguir': 'curva', 'potencia': 0.0};
    const mitad = {'seguir': 'curva', 'potencia': 1.0, 'factor': 0.5};
    const cuarto = {'seguir': 'curva', 'potencia': 1.0, 'factor': 0.25};
    const curva2 = {'seguir': 'curva', 'potencia': 2.0};
    final objetivos = <String, Map<String, dynamic>>{
      'objetivo 2R, 20 sesiones (hasta la 0.7.5)': {'objetivoR': 2.0, 'sesiones': 20},
      'objetivo 3R, 20 sesiones': {'objetivoR': 3.0, 'sesiones': 20},
      'objetivo 3R, 30 sesiones': {'objetivoR': 3.0, 'sesiones': 30},
      'objetivo 4R, 30 sesiones': {'objetivoR': 4.0, 'sesiones': 30},
      'objetivo 4R, 40 sesiones': {'objetivoR': 4.0, 'sesiones': 40},
      'sin objetivo, 30 sesiones': {'objetivo': false, 'sesiones': 30},
      'sin objetivo, 40 sesiones': {'objetivo': false, 'sesiones': 40},
    };
    final stops = <String, Map<String, dynamic>>{
      // La primera, con el primer objetivo, es la referencia: lo que hacía la 0.7.5
      'B 0.7.5: nada antes; luego a la par': nada,
      'A fijo': {'seguir': 'cierre', 'distancia': 99.0},
      'C a la par desde el primer día': {'seguir': 'curva', 'potencia': 1.0},
      'G mitad antes; luego a la par': mitad,
      'G75 mitad antes; luego 0,75': {...mitad, 'ritmo': 0.75},
      'G50 mitad antes; luego 0,5': {...mitad, 'ritmo': 0.5},
      'G50e como G50, en escalones (0.7.6)': {...mitad, 'ritmo': 0.5, 'paso': 0.1},
      'B75 nada antes; luego 0,75': {...nada, 'ritmo': 0.75},
      'B50 nada antes; luego 0,5': {...nada, 'ritmo': 0.5},
      'H cuarto antes; luego a la par': cuarto,
      'H75 cuarto antes; luego 0,75': {...cuarto, 'ritmo': 0.75},
      'H50 cuarto antes; luego 0,5': {...cuarto, 'ritmo': 0.5},
      'E curva 2 antes; luego a la par': curva2,
      'E75 curva 2 antes; luego 0,75': {...curva2, 'ritmo': 0.75},
      'E50 curva 2 antes; luego 0,5': {...curva2, 'ritmo': 0.5},
      'I nada antes; a 1,5R desde 1R': {...nada, 'distancia': 1.5},
      'J mitad antes (hasta −0,5R); a 1,5R desde 1R': {'seguir': 'curva', 'potencia': 1.0, 'distancia': 1.5},
    };
    final variantes = <Map<String, dynamic>>[
      for (final o in objetivos.entries)
        for (final s in stops.entries) {'nombre': '${o.key}|${s.key}', ...s.value, ...o.value},
    ];

    String f(num x, [int d = 2]) => '${x >= 0 ? '+' : ''}${x.toStringAsFixed(d)}';
    for (final m in ['espana', 'eeuu']) {
      final r = medirSalidas({
        'ruta': dir.path,
        'mercado': m,
        'importe': 2000.0,
        'variantes': variantes,
      });
      if (r['error'] != null) {
        print('$m: ERROR ${r['error']}');
        continue;
      }
      final filas = [for (final v in r['variantes'] as List) v as Map];
      print('\n########## $m desde ${r['desde']} · ${r['operaciones']} operaciones · mitades: '
          'antes y desde ${r['corte']} ##########');
      for (final o in objetivos.keys) {
        print('\n===== $m · $o =====');
        print('  ${'forma de llevar el stop'.padRight(44)} media  (dif. con B ± error)  índice  '
            'acier  pierde  gana    ses  /ses    1ª mitad (índ.)  2ª mitad (índ.)');
        for (final v in filas) {
          final partes = (v['nombre'] as String).split('|');
          if (partes.first != o) continue;
          final mit = v['mitades'] as List;
          print('  ${partes.last.padRight(44)} ${f(v['mediaPct'] as num)}  '
              '(${f(v['difPct'] as num)} ± ${(v['difErrorPct'] as num).toStringAsFixed(2)})      '
              '${f(v['excesoPct'] as num)}   ${(v['aciertosPct'] as num).toStringAsFixed(1)}   '
              '${f(v['perdidaMediaPct'] as num)}  ${f(v['gananciaMediaPct'] as num)}  '
              '${(v['sesiones'] as num).toStringAsFixed(1).padLeft(5)}  '
              '${f((v['porSesionPct'] as num) * 100, 1)}    '
              '${f(mit[0]['mediaPct'] as num)} (${f(mit[0]['excesoPct'] as num)})    '
              '${f(mit[1]['mediaPct'] as num)} (${f(mit[1]['excesoPct'] as num)})');
        }
      }
      // Lo que mide la app cada día y, con la regla del motor, las dos formas de entrar
      final diario = medirSalidas({'ruta': dir.path, 'mercado': m, 'importe': 2000.0});
      print('\n===== $m: medición diaria de la app · ${diario['operaciones']} operaciones =====');
      for (final v in (diario['variantes'] as List?) ?? const []) {
        print('  ${(v['nombre'] as String).padRight(10)} media ${f(v['mediaPct'] as num)} % '
            '(± ${(v['errorPct'] as num).toStringAsFixed(2)}) · aciertos '
            '${(v['aciertosPct'] as num).toStringAsFixed(1)} % · '
            '${(v['sesiones'] as num).toStringAsFixed(1)} ses');
      }
      final entradas = medirEntradas({'ruta': dir.path, 'mercado': m, 'importe': 2000.0});
      for (final clave in ['limite', 'alMomento', 'todas']) {
        final e = ((entradas['variantes'] as List?)?.first as Map?)?[clave] as Map?;
        print('  con la regla del motor, ${clave.padRight(9)}: ${e?['casos']} casos · media '
            '${e == null ? '-' : f(e['mediaPct'] as num)} % · aciertos '
            '${e == null ? '-' : (e['aciertosPct'] as num).toStringAsFixed(1)} %');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 40)));
}
