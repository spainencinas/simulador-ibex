// Diagnóstico de un valor con datos reales: por qué la app lo ha comprado o no,
// y qué diría el escáner. Se lanza con "[diagnostico]" en el mensaje del cambio
// (no compila el APK).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escaneo.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/datos/horario.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/datos/yahoo.dart';

String _d(DateTime f) => '${f.day}/${f.month}';

void main() {
  test('diagnóstico', () async {
    final simbolos = (Platform.environment['SIMBOLOS'] ?? 'EAT.MC').split(',');
    final importe = double.tryParse(Platform.environment['IMPORTE'] ?? '') ?? 2000;
    final ahora = DateTime.now();
    print('Ahora: Madrid ${horaMadrid(ahora)} · Nueva York ${horaNuevaYork(ahora)}');

    // ¿Qué última sesión da Yahoo según cómo se pida?
    for (final s in ['SAN.MC', simboloIndice, ...simbolos.take(2)]) {
      final partes = <String>[];
      for (final dias in [7, 20, 420]) {
        try {
          final serie = await descargarSerie(s, dias: dias);
          partes.add('$dias días → ${serie.velas.length} velas, última ${_d(serie.ultima!.fecha)} '
              'c=${serie.ultima!.cierre.toStringAsFixed(3)}');
        } catch (e) {
          partes.add('$dias días → ERROR $e');
        }
      }
      try {
        final total = await descargarSerie(s, completo: true);
        partes.add('completo → última ${_d(total.ultima!.fecha)}');
      } catch (e) {
        partes.add('completo → ERROR $e');
      }
      print('ÚLTIMA SESIÓN $s: ${partes.join(' | ')}');
    }

    final ibex = await descargarSerie(simboloIndice, dias: 420);
    final liquidezMin = liquidezMinimaPara(importe);
    for (final simbolo in simbolos) {
      final s = await descargarSerie(simbolo, dias: 420);
      // Vela que Yahoo ha retirado temporalmente (solo para el primer símbolo)
      final extra = Platform.environment['VELA_EXTRA'];
      if (extra != null && extra.isNotEmpty && simbolo == simbolos.first) {
        final p = extra.split(',');
        final f = DateTime.parse(p[0]);
        final fecha = DateTime(f.year, f.month, f.day);
        if (s.ultima!.fecha.isBefore(fecha)) {
          s.velas.add(Vela(fecha, double.parse(p[1]), double.parse(p[2]), double.parse(p[3]),
              double.parse(p[4]), double.parse(p[5])));
          print('(añadida a mano la sesión del ${_d(fecha)}, que Yahoo no da ahora mismo)');
        }
      }
      final ind = Indicadores.de(s);
      print('\n=== ${nombreDe(simbolo)} ($simbolo): ${s.velas.length} sesiones, '
          'dividendos recientes: ${s.dividendos.where((d) => d.fecha.year >= 2026).map((d) => '${_d(d.fecha)} ${d.importe}').toList()}');
      final n = s.velas.length;
      for (var i = n - 6; i < n; i++) {
        if (i < 1) continue;
        final v = s.velas[i];
        final cond = condicionesEn(s, ind, i,
            mercadoBajista: mercadoBajistaEn(ibex, v.fecha), liquidezMin: liquidezMin);
        final varDia = (v.cierre / s.velas[i - 1].cierre - 1) * 100;
        print('${_d(v.fecha)}: a ${v.apertura.toStringAsFixed(3)} '
            'max ${v.maximo.toStringAsFixed(3)} min ${v.minimo.toStringAsFixed(3)} '
            'c ${v.cierre.toStringAsFixed(3)} (${varDia >= 0 ? '+' : ''}${varDia.toStringAsFixed(2)} %) '
            'vol ${v.volumen.toStringAsFixed(0)} · negociado medio 20d ${(ind.liquidez20[i] ?? 0).toStringAsFixed(0)} · '
            'RSI ${(ind.rsi14[i] ?? 0).toStringAsFixed(0)}');
        if (cond == null) {
          print('     NO ELEGIBLE para el ranking (liquidez mínima ${liquidezMin.toStringAsFixed(0)}, precio o historia)');
        } else {
          print('     puntuación ${puntuar(cond, pesosIniciales).toStringAsFixed(1)} (umbral inicial $umbralInicial) · '
              'cumple: ${cond.entries.where((e) => e.value).map((e) => '${e.key}(${pesosIniciales[e.key]})').join(', ')}');
        }
      }

      // Lo que diría el escáner de cada una de las tres últimas sesiones
      for (var atras = 2; atras >= 0; atras--) {
        if (n - atras < 60) continue;
        final corte = Serie(simbolo, s.velas.sublist(0, n - atras), s.dividendos);
        final fecha = corte.ultima!.fecha;
        final indiceCorte = Serie(simboloIndice,
            ibex.velas.where((v) => !v.fecha.isAfter(fecha)).toList(), []);
        if (indiceCorte.velas.isEmpty || indiceCorte.ultima!.fecha != fecha) {
          // Yahoo no tiene todavía esa sesión del índice: se usa el propio valor como referencia
          indiceCorte.velas.add(Vela(fecha, 1, 1, 1, 1, 0));
        }
        final r = escanearBolsa(
          mercado: mercadoDeSimbolo(simbolo),
          simbolos: [simbolo],
          leer: (_) => corte,
          indice: indiceCorte,
          liquidezMin: liquidezMin,
          ocupados: {},
          // A las 20:00 UTC de ese día: sesión de Madrid cerrada
          ahora: DateTime.utc(fecha.year, fecha.month, fecha.day, 20),
        );
        final fuertes = (r['fuertes'] as List).cast<Map<String, dynamic>>();
        if (fuertes.isEmpty) {
          print('ESCÁNER ${_d(fecha)}: sin subida fuerte');
          continue;
        }
        final f = fuertes.first;
        print('ESCÁNER ${_d(fecha)}: ${f['analisis']}');
        print('   CONCLUSIÓN: ${f['conclusion']}');
        print('   SEÑAL DE COMPRA: ${f['senal']} ${f['senal'] == true ? '' : '· motivos: ${(f['motivos'] as List).join('; ')}'}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
