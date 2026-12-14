// Diagnóstico de un valor con datos reales: por qué la app lo ha comprado o no.
// Se lanza con "[diagnostico]" en el mensaje del cambio (no compila el APK).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/datos/horario.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/datos/yahoo.dart';

void main() {
  test('diagnóstico', () async {
    final simbolos = (Platform.environment['SIMBOLOS'] ?? 'EAT.MC').split(',');
    final ahora = DateTime.now();
    print('Ahora: Madrid ${horaMadrid(ahora)} · Nueva York ${horaNuevaYork(ahora)}');
    final ibex = await descargarSerie(simboloIndice, dias: 420);
    for (final simbolo in simbolos) {
      final s = await descargarSerie(simbolo, dias: 420);
      final ind = Indicadores.de(s);
      print('\n=== ${nombreDe(simbolo)} ($simbolo): ${s.velas.length} sesiones, '
          'dividendos recientes: ${s.dividendos.where((d) => d.fecha.year >= 2026).map((d) => '${d.fecha.day}/${d.fecha.month} ${d.importe}').toList()}');
      final n = s.velas.length;
      for (var i = n - 8; i < n; i++) {
        if (i < 1) continue;
        final v = s.velas[i];
        final cond = condicionesEn(s, ind, i, mercadoBajista: mercadoBajistaEn(ibex, v.fecha));
        final punt = cond == null ? null : puntuar(cond, pesosIniciales);
        final varDia = (v.cierre / s.velas[i - 1].cierre - 1) * 100;
        print('${v.fecha.day}/${v.fecha.month}: a ${v.apertura.toStringAsFixed(3)} '
            'max ${v.maximo.toStringAsFixed(3)} min ${v.minimo.toStringAsFixed(3)} '
            'c ${v.cierre.toStringAsFixed(3)} (${varDia >= 0 ? '+' : ''}${varDia.toStringAsFixed(2)} %) '
            'vol ${v.volumen.toStringAsFixed(0)} · negociado medio 20d ${(ind.liquidez20[i] ?? 0).toStringAsFixed(0)} · '
            'RSI ${(ind.rsi14[i] ?? 0).toStringAsFixed(0)} · mm14 ${(ind.mm14[i] ?? 0).toStringAsFixed(3)} '
            'mm50 ${(ind.mm50[i] ?? 0).toStringAsFixed(3)} mm200 ${(ind.mm200[i] ?? 0).toStringAsFixed(3)}');
        if (cond == null) {
          final motivo = v.cierre < precioMinimo
              ? 'precio < ${precioMinimo}'
              : ((ind.liquidez20[i] ?? 0) < liquidezMinima
                  ? 'poca liquidez (< $liquidezMinima al día)'
                  : 'historia insuficiente o salto de precio > 50 % en el último mes');
          print('     NO ELEGIBLE: $motivo');
        } else {
          print('     puntuación ${punt!.toStringAsFixed(1)} (umbral inicial $umbralInicial) · '
              'cumple: ${cond.entries.where((e) => e.value).map((e) => '${e.key}(${pesosIniciales[e.key]})').join(', ')}');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
