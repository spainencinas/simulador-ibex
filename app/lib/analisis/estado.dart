/// «Cómo está el valor»: descripción técnica de cualquier valor en su última
/// sesión (precio, tendencia, medias, RSI, volumen, soportes y resistencias).
/// La usa el foco de noticias para acompañar cada noticia con su análisis.
library;

import 'dart:math' as math;

import '../datos/serie.dart';
import 'indicadores.dart';
import 'patrones.dart';

String _n(double x, [int dec = 2]) {
  final neg = x < 0;
  final partes = x.abs().toStringAsFixed(dec).split('.');
  final ent = partes[0];
  final buf = StringBuffer();
  for (var i = 0; i < ent.length; i++) {
    if (i > 0 && (ent.length - i) % 3 == 0) buf.write('.');
    buf.write(ent[i]);
  }
  final r = dec > 0 ? '$buf,${partes[1]}' : buf.toString();
  return neg ? '-$r' : r;
}

String _p(double x, String moneda) => '${_n(x, x.abs() < 10 ? 3 : 2)} $moneda';

class EstadoValor {
  final DateTime sesion;
  final double precio, varDia, rsi, volRel, liquidez;
  final double? atr, mm50, mm200, soporte, resistencia;
  /// Distancia al máximo y al mínimo de las últimas 250 sesiones (en %).
  final double? aMaximo, aMinimo;
  final bool? alcista; // por encima de la media de 200 sesiones
  final List<String> patrones;
  /// Descripción completa y resumen de una línea.
  final String texto, resumen;

  const EstadoValor({
    required this.sesion,
    required this.precio,
    required this.varDia,
    required this.rsi,
    required this.volRel,
    required this.liquidez,
    required this.atr,
    required this.mm50,
    required this.mm200,
    required this.soporte,
    required this.resistencia,
    required this.aMaximo,
    required this.aMinimo,
    required this.alcista,
    required this.patrones,
    required this.texto,
    required this.resumen,
  });
}

/// Estado técnico de [s] en su última vela. [fraccionSesion]: parte de la
/// sesión transcurrida si la vela de hoy está a medias (para el volumen).
EstadoValor? estadoDe(Serie s, {required String moneda, double fraccionSesion = 1}) {
  if (s.velas.length < 30) return null;
  final i = s.velas.length - 1;
  final v = s.velas[i], ant = s.velas[i - 1];
  if (ant.cierre <= 0 || v.cierre <= 0) return null;
  final ind = Indicadores.de(s);
  final varDia = (v.cierre / ant.cierre - 1) * 100;
  final rsi = ind.rsi14[i] ?? 50;
  final mm14 = ind.mm14[i], mm50 = ind.mm50[i], mm200 = ind.mm200[i];
  final atr = ind.atr14[i - 1] ?? ind.atr14[i];
  double volMedio = 0;
  if (i >= 20) {
    for (var k = i - 20; k < i; k++) {
      volMedio += s.velas[k].volumen;
    }
    volMedio /= 20;
  }
  final fr = fraccionSesion.clamp(0.1, 1.0).toDouble();
  final volRel = volMedio > 0 ? v.volumen / (volMedio * fr) : 0.0;
  final liquidez = ind.liquidez20[i - 1] ?? 0;

  double maxPrevio = 0, max250 = 0, min250 = double.infinity;
  for (var k = math.max(0, i - 250); k <= i; k++) {
    max250 = math.max(max250, s.velas[k].maximo);
    min250 = math.min(min250, s.velas[k].minimo);
    if (k >= i - 60 && k < i) maxPrevio = math.max(maxPrevio, s.velas[k].maximo);
  }
  final resistencias = [
    if (mm50 != null && mm50 > v.cierre) mm50,
    if (mm200 != null && mm200 > v.cierre) mm200,
    if (maxPrevio > v.cierre) maxPrevio,
  ]..sort();
  final resistencia = resistencias.isEmpty ? null : resistencias.first;
  double minReciente = v.minimo;
  for (var k = math.max(0, i - 10); k <= i; k++) {
    minReciente = math.min(minReciente, s.velas[k].minimo);
  }
  final soportes = [
    if (mm14 != null && mm14 < v.cierre) mm14,
    if (mm50 != null && mm50 < v.cierre) mm50,
    if (mm200 != null && mm200 < v.cierre) mm200,
    if (minReciente < v.cierre) minReciente,
  ]..sort();
  final soporte = soportes.isEmpty ? null : soportes.last;
  final aMaximo = max250 > 0 ? (v.cierre / max250 - 1) * 100 : null;
  final aMinimo = min250.isFinite && min250 > 0 ? (v.cierre / min250 - 1) * 100 : null;
  final alcista = mm200 == null ? null : v.cierre > mm200;
  final patrones = [
    for (final p in patronesEn(s, ind, i))
      if (!p.neutral) p.nombre
  ];

  final t = StringBuffer()
    ..write('Cotiza a ${_p(v.cierre, moneda)} (${varDia >= 0 ? '+' : ''}${_n(varDia, 1)} % en la sesión). ');
  if (mm200 == null) {
    t.write('Lleva poco tiempo cotizando para ver su tendencia de fondo. ');
  } else {
    final d = (v.cierre / mm200 - 1) * 100;
    t.write(d >= 0
        ? 'Tendencia de fondo alcista: está un ${_n(d, 0)} % por encima de su media de 200 sesiones (${_p(mm200, moneda)}). '
        : 'Tendencia de fondo bajista: está un ${_n(-d, 0)} % por debajo de su media de 200 sesiones (${_p(mm200, moneda)}). ');
  }
  if (mm50 != null) {
    t.write('Media de 50 sesiones en ${_p(mm50, moneda)} (${v.cierre > mm50 ? 'por encima' : 'por debajo'}). ');
  }
  t.write('RSI ${_n(rsi, 0)}${rsi > 70 ? ' (sobrecomprado)' : rsi < 30 ? ' (sobrevendido)' : ''}. ');
  if (volMedio > 0) {
    t.write('Volumen ${_n(volRel, 1)} veces lo normal${fr < 1 ? ' para esta hora' : ''}. ');
  }
  if (aMaximo != null && aMinimo != null) {
    t.write(aMaximo > -3
        ? 'En máximos del último año. '
        : 'A un ${_n(-aMaximo, 0)} % de su máximo del último año y un ${_n(aMinimo, 0)} % sobre su mínimo. ');
  }
  if (patrones.isNotEmpty) t.write('Velas: ${patrones.join(', ')}. ');
  t.write(soporte == null ? 'Sin soporte cercano. ' : 'Soporte cercano ${_p(soporte, moneda)}. ');
  t.write(resistencia == null
      ? 'Sin resistencias cercanas por arriba.'
      : 'Resistencia ${_p(resistencia, moneda)}.');
  if (atr != null && atr > 0) {
    t.write(' Suele moverse un ${_n(atr / v.cierre * 100, 1)} % al día.');
  }

  final resumen = '${_p(v.cierre, moneda)} (${varDia >= 0 ? '+' : ''}${_n(varDia, 1)} %) · '
      '${alcista == null ? 'sin tendencia clara' : alcista ? 'tendencia alcista' : 'tendencia bajista'}'
      ' · RSI ${_n(rsi, 0)}';

  return EstadoValor(
    sesion: v.fecha,
    precio: v.cierre,
    varDia: varDia,
    rsi: rsi,
    volRel: volRel,
    liquidez: liquidez,
    atr: atr,
    mm50: mm50,
    mm200: mm200,
    soporte: soporte,
    resistencia: resistencia,
    aMaximo: aMaximo,
    aMinimo: aMinimo,
    alcista: alcista,
    patrones: patrones,
    texto: t.toString(),
    resumen: resumen,
  );
}
