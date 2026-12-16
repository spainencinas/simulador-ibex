// Señal a señal: ¿cómo salen las operaciones según se mueva el stop mientras el valor sube?
// Se lanza con "[investigacion] prueba=salidas" en el commit.
//
// Cruza formas de llevar el stop (filas) con el objetivo y el plazo (tablas). De cada
// combinación: resultado medio por operación ya con comisiones, diferencia con lo que hace
// hoy la app operación a operación (con su margen de error), resultado frente al índice en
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

    const antes075 = {'seguir': 'curva', 'potencia': 0.0};
    final objetivos = <String, Map<String, dynamic>>{
      'objetivo 2R, 20 sesiones (como ahora)': {},
      'objetivo 3R, 30 sesiones': {'objetivoR': 3.0, 'sesiones': 30},
      'objetivo 4R, 40 sesiones': {'objetivoR': 4.0, 'sesiones': 40},
      'sin objetivo, 40 sesiones': {'objetivo': false, 'sesiones': 40},
    };
    final stops = <String, Map<String, dynamic>>{
      // La primera es la referencia: lo que hace la app (0.7.5)
      'B 0.7.5: nada hasta 1R, luego a 1R': antes075,
      'A fijo': {'seguir': 'cierre', 'distancia': 99.0},
      'X hasta la 0.7.4 (a la compra con 1R)': {'seguir': 'no'},
      'C a la par desde el primer día (a 1R)': {'seguir': 'curva', 'potencia': 1.0},
      'D curva 1,5 hasta 1R, luego a 1R': {'seguir': 'curva', 'potencia': 1.5},
      'E curva 2 hasta 1R, luego a 1R': {'seguir': 'curva', 'potencia': 2.0},
      'F curva 3 hasta 1R, luego a 1R': {'seguir': 'curva', 'potencia': 3.0},
      'G mitad de la subida hasta 1R, luego a 1R': {'seguir': 'curva', 'potencia': 1.0, 'factor': 0.5},
      'H cuarto de la subida hasta 1R, luego a 1R': {'seguir': 'curva', 'potencia': 1.0, 'factor': 0.25},
      'I nada hasta 1R, luego a 1,5R': {'seguir': 'curva', 'potencia': 0.0, 'distancia': 1.5},
      'J a la par (mitad) hasta 1R, luego a 1,5R': {'seguir': 'curva', 'potencia': 1.0, 'distancia': 1.5},
      'K curva 2 hasta 1R, luego a 1,5R': {'seguir': 'curva', 'potencia': 2.0, 'distancia': 1.5},
      'L nada hasta 1R, luego a 2R': {'seguir': 'curva', 'potencia': 0.0, 'distancia': 2.0},
      'M 0.7.5 + 3 días ganando: a −0,5R': {...antes075, 'dias': 3, 'nivelDias': -0.5},
      'N 0.7.5 + 3 días ganando: a la compra': {...antes075, 'dias': 3, 'nivelDias': 0.0},
      'O 0.7.5 + 3 días ganando: al mínimo': {...antes075, 'dias': 3, 'nivelDias': 'minimo'},
      'P 0.7.5 + 2 días ganando: a −0,5R': {...antes075, 'dias': 2, 'nivelDias': -0.5},
      'Q 0.7.5 + 5 días ganando: a −0,5R': {...antes075, 'dias': 5, 'nivelDias': -0.5},
      'R 0.7.5 + 3 días seguidos: a −0,5R': {...antes075, 'dias': 3, 'diasSeguidos': true, 'nivelDias': -0.5},
      'S 0.7.5 + 5 días ganando: al mínimo': {...antes075, 'dias': 5, 'nivelDias': 'minimo'},
      'T 0.7.5 + mínimo de 3 sesiones': {...antes075, 'minimoDe': 3},
      'U 0.7.5 + mínimo de 5 sesiones': {...antes075, 'minimoDe': 5},
      'V 0.7.5 + mínimo de 8 sesiones': {...antes075, 'minimoDe': 8},
      'W curva 2 + 3 días ganando: a −0,5R': {'seguir': 'curva', 'potencia': 2.0, 'dias': 3, 'nivelDias': -0.5},
      // Para comprobar la medición: las dos tienen que dar lo mismo que B y que C
      'Y (comprobación de B)': {'seguir': 'cierre', 'distancia': 1.0, 'desde': 1.0},
      'Z (comprobación de C)': {'seguir': 'cierre', 'distancia': 1.0},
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
