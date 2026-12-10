/// Indicadores técnicos calculados solo con datos del pasado.
library;

import 'dart:math' as math;

import '../datos/serie.dart';

class Indicadores {
  final int n;
  final List<double?> mm14, mm50, mm200, rsi14, macdHist, atr14, volRel,
      pendMm200, distMm14, liquidez20;
  final List<bool> cruceAlcista;

  Indicadores._(this.n, this.mm14, this.mm50, this.mm200, this.rsi14,
      this.macdHist, this.atr14, this.volRel, this.pendMm200, this.distMm14,
      this.liquidez20, this.cruceAlcista);

  factory Indicadores.de(Serie s) {
    final v = s.velas;
    final n = v.length;
    final c = [for (final x in v) x.cierre];
    final vol = [for (final x in v) x.volumen];

    final mm14 = media(c, 14), mm50 = media(c, 50), mm200 = media(c, 200);
    final rsi = rsiWilder(c, 14);
    final ema12 = ema(c, 12), ema26 = ema(c, 26);
    final macd = List<double?>.generate(n,
        (i) => ema12[i] != null && ema26[i] != null ? ema12[i]! - ema26[i]! : null);
    final senal = emaNullable(macd, 9);
    final hist = List<double?>.generate(n,
        (i) => macd[i] != null && senal[i] != null ? macd[i]! - senal[i]! : null);

    // ATR (rango verdadero medio, Wilder)
    final atr = List<double?>.filled(n, null);
    double? prev;
    double suma = 0;
    for (var i = 0; i < n; i++) {
      final tr = i == 0
          ? v[i].maximo - v[i].minimo
          : [
              v[i].maximo - v[i].minimo,
              (v[i].maximo - v[i - 1].cierre).abs(),
              (v[i].minimo - v[i - 1].cierre).abs()
            ].reduce(math.max);
      if (i < 14) {
        suma += tr;
        if (i == 13) {
          prev = suma / 14;
          atr[i] = prev;
        }
      } else {
        prev = (prev! * 13 + tr) / 14;
        atr[i] = prev;
      }
    }

    final volMed = media(vol, 20);
    final volRel = List<double?>.generate(n,
        (i) => volMed[i] != null && volMed[i]! > 0 ? vol[i] / volMed[i]! : null);
    final pend = List<double?>.generate(
        n,
        (i) => i >= 20 && mm200[i] != null && mm200[i - 20] != null
            ? mm200[i]! / mm200[i - 20]! - 1
            : null);
    final dist = List<double?>.generate(
        n, (i) => mm14[i] != null ? c[i] / mm14[i]! - 1 : null);
    final cruce = List<bool>.generate(n, (i) {
      if (i == 0 || mm14[i] == null || mm50[i] == null) return false;
      if (mm14[i - 1] == null || mm50[i - 1] == null) return false;
      return mm14[i]! > mm50[i]! && mm14[i - 1]! <= mm50[i - 1]!;
    });

    // Dinero negociado cada día (precio x volumen), media de 20 sesiones
    final liquidez = media([for (final x in v) x.cierre * x.volumen], 20);

    return Indicadores._(
        n, mm14, mm50, mm200, rsi, hist, atr, volRel, pend, dist, liquidez, cruce);
  }
}

List<double?> media(List<double> x, int p) {
  final r = List<double?>.filled(x.length, null);
  double s = 0;
  for (var i = 0; i < x.length; i++) {
    s += x[i];
    if (i >= p) s -= x[i - p];
    if (i >= p - 1) r[i] = s / p;
  }
  return r;
}

List<double?> ema(List<double> x, int p) {
  final r = List<double?>.filled(x.length, null);
  if (x.length < p) return r;
  final k = 2 / (p + 1);
  double e = 0;
  for (var i = 0; i < p; i++) {
    e += x[i];
  }
  e /= p;
  r[p - 1] = e;
  for (var i = p; i < x.length; i++) {
    e = x[i] * k + e * (1 - k);
    r[i] = e;
  }
  return r;
}

List<double?> emaNullable(List<double?> x, int p) {
  final r = List<double?>.filled(x.length, null);
  final k = 2 / (p + 1);
  double? e;
  for (var i = 0; i < x.length; i++) {
    final v = x[i];
    if (v == null) continue;
    e = e == null ? v : v * k + e * (1 - k);
    r[i] = e;
  }
  return r;
}

List<double?> rsiWilder(List<double> c, int p) {
  final r = List<double?>.filled(c.length, null);
  if (c.length <= p) return r;
  double sub = 0, baj = 0;
  for (var i = 1; i <= p; i++) {
    final d = c[i] - c[i - 1];
    if (d > 0) {
      sub += d;
    } else {
      baj -= d;
    }
  }
  sub /= p;
  baj /= p;
  r[p] = baj == 0 ? 100 : 100 - 100 / (1 + sub / baj);
  for (var i = p + 1; i < c.length; i++) {
    final d = c[i] - c[i - 1];
    sub = (sub * (p - 1) + (d > 0 ? d : 0)) / p;
    baj = (baj * (p - 1) + (d < 0 ? -d : 0)) / p;
    r[i] = baj == 0 ? 100 : 100 - 100 / (1 + sub / baj);
  }
  return r;
}
