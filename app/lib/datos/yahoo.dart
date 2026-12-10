/// Descarga de precios y dividendos desde Yahoo Finance.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'horario.dart';
import 'serie.dart';
import 'valores.dart';

const _cabeceras = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
  'Accept': 'application/json',
};

/// Descarga el histórico. Si [completo] es true baja desde 1990; si no, los
/// últimos [dias] días.
Future<Serie> descargarSerie(String simbolo, {bool completo = false, int dias = 40}) async {
  final s = Uri.encodeComponent(simbolo);
  final ahora = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86400;
  final desde = completo
      ? 631152000 // 1 de enero de 1990
      : ahora - dias * 86400;
  final url = Uri.parse(
      'https://query1.finance.yahoo.com/v8/finance/chart/$s?period1=$desde&period2=$ahora'
      '&interval=1d&events=div%2Csplit&includeAdjustedClose=true');

  final r = await http.get(url, headers: _cabeceras).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) {
    throw Exception('Yahoo respondió ${r.statusCode} para $simbolo');
  }
  final j = jsonDecode(r.body) as Map<String, dynamic>;
  final resultado = (j['chart']?['result'] as List?)?.first as Map<String, dynamic>?;
  if (resultado == null) throw Exception('Sin datos para $simbolo');

  final tiempos = (resultado['timestamp'] as List?) ?? const [];
  final quote = (resultado['indicators']['quote'] as List).first as Map<String, dynamic>;
  final adjList = resultado['indicators']['adjclose'] as List?;
  final adj = adjList == null ? null : (adjList.first as Map<String, dynamic>)['adjclose'] as List?;

  double? n(List? l, int i) {
    if (l == null || i >= l.length) return null;
    final v = l[i];
    return v == null ? null : (v as num).toDouble();
  }

  // Fecha de cada sesión según el reloj del propio mercado
  final mercado = simbolo == simboloCambio ? Mercado.espana : mercadoDeSimbolo(simbolo);
  DateTime fechaDe(num segundos) => fechaSesion(
      mercado, DateTime.fromMillisecondsSinceEpoch(segundos.toInt() * 1000, isUtc: true));

  final velas = <Vela>[];
  for (var i = 0; i < tiempos.length; i++) {
    final o = n(quote['open'] as List?, i);
    final h = n(quote['high'] as List?, i);
    final l = n(quote['low'] as List?, i);
    final c = n(quote['close'] as List?, i);
    final v = n(quote['volume'] as List?, i) ?? 0;
    if (o == null || h == null || l == null || c == null || c <= 0 || o <= 0) continue;
    // Ajuste por dividendos y splits para que el histórico sea comparable
    final ac = n(adj, i);
    final f = (ac != null && ac > 0) ? ac / c : 1.0;
    final fecha = fechaDe(tiempos[i] as num);
    velas.add(Vela(fecha, o * f, h * f, l * f, c * f, v));
  }

  final dividendos = <Dividendo>[];
  final divs = resultado['events']?['dividends'] as Map<String, dynamic>?;
  if (divs != null) {
    for (final d in divs.values) {
      final m = d as Map<String, dynamic>;
      dividendos.add(Dividendo(fechaDe(m['date'] as num), (m['amount'] as num).toDouble()));
    }
    dividendos.sort((a, b) => a.fecha.compareTo(b.fecha));
  }

  final splits = <DateTime>[];
  final spl = resultado['events']?['splits'] as Map<String, dynamic>?;
  if (spl != null) {
    for (final d in spl.values) {
      final m = d as Map<String, dynamic>;
      splits.add(fechaDe(m['date'] as num));
    }
    splits.sort();
  }

  return Serie(simbolo, velas, dividendos,
      splits: splits, ultimaDescargaCompleta: completo ? DateTime.now() : null);
}
