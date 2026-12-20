// Exporta, para estudiarlas fuera, las señales de compra del histórico (tal y como las
// da la app con sus reglas iniciales) y la puntuación diaria de cada valor.
// Se lanza con "[investigacion] prueba=senales". Los archivos salen cifrados (carpeta
// RESERVADO: llevan precios de Yahoo); en claro solo quedan los recuentos.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('señales del histórico', () async {
    final dir = Directory.systemTemp.createTempSync('senales');
    final fuera = Directory(Platform.environment['RESERVADO'] ?? '${dir.path}/reservado')
      ..createSync(recursive: true);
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

    int dia(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
    String f(num x, [int d = 2]) => '${x >= 0 ? '+' : ''}${x.toStringAsFixed(d)}';
    final claves = pesosIniciales.keys.toList();
    File('${fuera.path}/claves.txt').writeAsStringSync(claves.join('\n'));

    for (final m in ['espana', 'eeuu']) {
      final r = medirSalidas({'ruta': dir.path, 'mercado': m, 'importe': 2000.0, 'detalle': true});
      if (r['error'] != null) {
        print('$m: ERROR ${r['error']}');
        continue;
      }
      final b = StringBuffer(
          'simbolo,senal,compra,forma,entrada,stop,objetivo,atr,puntos,r,sesiones,tipo\n');
      final senales = (r['senales'] as List?) ?? const [];
      for (final x in senales) {
        final s = x as Map;
        b.writeln('${s['s']},${s['senal']},${s['compra']},${s['forma']},'
            '${(s['entrada'] as num).toStringAsPrecision(8)},'
            '${(s['stop'] as num).toStringAsPrecision(8)},'
            '${(s['objetivo'] as num).toStringAsPrecision(8)},'
            '${(s['atr'] as num).toStringAsPrecision(8)},'
            '${(s['puntos'] as num).toStringAsFixed(2)},'
            '${(s['r'] as num).toStringAsFixed(4)},${s['sesiones']},${s['tipo']}');
      }
      File('${fuera.path}/senales_$m.csv').writeAsStringSync(b.toString());
      print('\n$m: ${r['operaciones']} señales desde ${r['desde']}, ${senales.length} con salida');
      for (final v in (r['variantes'] as List?) ?? const []) {
        print('  ${(v['nombre'] as String).padRight(8)} media ${f(v['mediaPct'] as num)} % '
            '(± ${(v['errorPct'] as num).toStringAsFixed(2)}) · aciertos '
            '${(v['aciertosPct'] as num).toStringAsFixed(1)} % · '
            '${(v['sesiones'] as num).toStringAsFixed(1)} ses');
      }
      for (final e in (r['entornos'] as List?) ?? const []) {
        final mit = e['mitades'] as List;
        print('  ENTORNO ${(e['nombre'] as String).padRight(26)} ${e['casos']} casos · media '
            '${f(e['mediaPct'] as num)} % (± ${(e['errorPct'] as num).toStringAsFixed(2)}) · '
            'aciertos ${(e['aciertosPct'] as num).toStringAsFixed(1)} % · mitades '
            '${f(mit[0]['mediaPct'] as num)} (${mit[0]['casos']}) y '
            '${f(mit[1]['mediaPct'] as num)} (${mit[1]['casos']})');
      }

      // La puntuación de cada valor al cierre de cada sesión, con sus condiciones
      final mercado = m == 'eeuu' ? Mercado.eeuu : Mercado.espana;
      final indice = al.leerSerieCompleta(indiceDe(mercado))!;
      final indIndice = Indicadores.de(indice);
      final bajistaEn = <int, bool>{
        for (var g = 0; g < indice.velas.length; g++)
          indice.velas[g].fecha.millisecondsSinceEpoch:
              indIndice.mm200[g] != null && indice.velas[g].cierre < indIndice.mm200[g]!
      };
      final liquidez = liquidezMinimaPara(2000.0);
      final p = StringBuffer('simbolo,fecha,puntos,condiciones\n');
      var filas = 0, valores = 0;
      for (final s in valoresDe(mercado).keys) {
        final serie = al.leerSerieCompleta(s);
        if (serie == null || serie.velas.length < 260) continue;
        valores++;
        final ind = Indicadores.de(serie);
        final v = serie.velas;
        for (var i = 200; i < v.length; i++) {
          if (v[i].fecha.year < 2005) continue;
          final bajista = bajistaEn[v[i].fecha.millisecondsSinceEpoch];
          if (bajista == null) continue;
          final c = condicionesEn(serie, ind, i, mercadoBajista: bajista, liquidezMin: liquidez);
          if (c == null) continue;
          var mascara = 0;
          for (var k = 0; k < claves.length; k++) {
            if (c[claves[k]] == true) mascara |= 1 << k;
          }
          p.writeln('$s,${dia(v[i].fecha)},${puntuar(c, pesosIniciales).toStringAsFixed(2)},$mascara');
          filas++;
        }
      }
      File('${fuera.path}/puntos_$m.csv').writeAsStringSync(p.toString());
      print('  $valores valores con histórico, $filas puntuaciones diarias');
    }
    print('EXPORTADO (hora ${DateTime.now().toUtc()} UTC)');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
