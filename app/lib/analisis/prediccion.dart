/// Radar de movimientos fuertes: estima, con el cierre de hoy, la probabilidad
/// de que cada valor suba o caiga un 3 % o más en la sesión siguiente.
///
/// Qué puede y qué no puede hacer (medido con 20 años de datos, entrenando
/// con el pasado y probando en años que el modelo no había visto):
/// - Sí distingue qué valores tienen más papeletas de moverse fuerte: los que
///   señala suben un 3 % o más unas tres veces más a menudo de lo normal.
/// - No adivina la dirección: esos mismos valores caen un 3 % o más casi con
///   la misma frecuencia. Por eso el radar da las dos probabilidades y la
///   dirección se busca en las noticias (ver noticias/foco.dart).
///
/// El modelo es una regresión logística sobre 18 rasgos por tramos. Aprende
/// con todo el histórico dando más peso a lo reciente (el peso de un dato se
/// reduce a la mitad cada 4 años). Es código Dart puro: el entrenamiento se
/// lanza en un hilo aparte. La investigación está en investigacion/radar.py.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../datos/almacen.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';

const movimientoFuerte = 0.03;
const _vidaMedia = 4.0; // años
const _liquidezMinRadar = 20000.0;
const _precioMinRadar = 0.20;

class _Rasgo {
  final String id;
  final List<double> cortes;
  /// Explicación de cada tramo (uno más que cortes); '' = no merece mención.
  final List<String> tramos;
  const _Rasgo(this.id, this.cortes, this.tramos);
  int get n => cortes.length + 2; // +1 tramos, +1 «sin dato»
}

const _rasgos = <_Rasgo>[
  _Rasgo('atrp', [0.012, 0.017, 0.022, 0.028, 0.035, 0.045, 0.06], [
    'se mueve muy poco', 'se mueve poco', '', '', 'se mueve bastante cada día',
    'es un valor muy movido', 'es un valor muy movido', 'es un valor extremadamente movido',
  ]),
  _Rasgo('frec_up250', [0.01, 0.03, 0.06, 0.10, 0.15], [
    'casi nunca ha subido un 3 % en un día este año', 'rara vez sube un 3 % en un día', '',
    'ha tenido bastantes subidas fuertes este año', 'ha tenido muchas subidas fuertes este año',
    'sube un 3 % o más muy a menudo',
  ]),
  _Rasgo('frec_dn250', [0.01, 0.03, 0.06, 0.10, 0.15], [
    'casi nunca ha caído un 3 % en un día este año', 'rara vez cae un 3 % en un día', '',
    'ha tenido bastantes caídas fuertes este año', 'ha tenido muchas caídas fuertes este año',
    'cae un 3 % o más muy a menudo',
  ]),
  _Rasgo('frec_mov20', [0.025, 0.075, 0.175, 0.30], [
    'sin movimientos fuertes en el último mes', 'un movimiento fuerte en el último mes',
    'varios movimientos fuertes en el último mes', 'muchos movimientos fuertes en el último mes',
    'movimientos fuertes casi a diario en el último mes',
  ]),
  _Rasgo('r1n', [-1.5, -0.7, -0.25, 0.25, 0.7, 1.5], [
    'hoy ha caído con mucha fuerza', 'hoy ha caído con fuerza', '', '', '',
    'hoy ha subido con fuerza', 'hoy ha subido con mucha fuerza',
  ]),
  _Rasgo('rango_atr', [0.5, 0.8, 1.2, 1.8], [
    'hoy apenas se ha movido', '', '', 'hoy ha tenido un recorrido amplio',
    'hoy ha tenido un recorrido muy amplio',
  ]),
  _Rasgo('compresion', [0.6, 0.8, 1.0, 1.3, 1.7], [
    'lleva días muy quieto para lo que es normal en él', 'lleva días más quieto de lo normal', '',
    '', 'se está moviendo más de lo normal', 'se está moviendo mucho más de lo normal',
  ]),
  _Rasgo('volrel', [0.5, 0.8, 1.3, 2.0, 3.5], [
    'hoy casi no se ha negociado', '', '', 'volumen por encima de lo normal',
    'volumen de más del doble de lo normal', 'volumen muy por encima de lo normal',
  ]),
  _Rasgo('dist_max250', [-0.5, -0.3, -0.15, -0.05], [
    'cotiza a menos de la mitad de su máximo del año', 'está muy lejos de su máximo del año', '',
    '', 'está cerca de su máximo del año',
  ]),
  _Rasgo('r5', [-1.0, -0.4, 0.4, 1.0], [
    'ha caído mucho en la última semana', '', '', '', 'ha subido mucho en la última semana',
  ]),
  _Rasgo('clv', [0.2, 0.5, 0.8], [
    'ha cerrado en el mínimo del día', '', '', 'ha cerrado en el máximo del día',
  ]),
  _Rasgo('cita', [0.5, 1.5], [
    '', 'por estas fechas tuvo un movimiento fuerte otros trimestres (posible cita con resultados)',
    'por estas fechas ha tenido movimientos fuertes varios trimestres (posible cita con resultados)',
  ]),
  _Rasgo('ix_atrp', [0.008, 0.011, 0.015, 0.02], [
    'la bolsa está muy tranquila', '', '', 'la bolsa está nerviosa', 'la bolsa está muy nerviosa',
  ]),
  _Rasgo('mk_mov5', [0.04, 0.07, 0.11, 0.17, 0.25], [
    'pocos valores se están moviendo fuerte estos días', '', '', '',
    'muchos valores se están moviendo fuerte estos días',
    'gran parte del mercado se está moviendo fuerte estos días',
  ]),
  _Rasgo('dow', [0.5, 1.5, 2.5, 3.5], ['', '', '', '', '']),
  _Rasgo('liq20', [1e5, 1e6, 1e7], ['se negocia muy poco', '', '', '']),
  _Rasgo('rsi14', [30, 45, 55, 70], ['RSI en sobreventa', '', '', '', 'RSI en sobrecompra']),
  _Rasgo('dist_mm200', [-0.15, -0.05, 0.05, 0.15], [
    'muy por debajo de su media de 200 sesiones', '', '', '',
    'muy por encima de su media de 200 sesiones',
  ]),
];

final int _nRasgos = _rasgos.length;
final List<int> _desplazamiento = () {
  final d = <int>[];
  var base = 0;
  for (final r in _rasgos) {
    d.add(base);
    base += r.n;
  }
  return d;
}();
final int _nPesos = _rasgos.fold(0, (a, r) => a + r.n);

int _tramo(_Rasgo r, double x) {
  if (!x.isFinite) return r.cortes.length + 1;
  var b = 0;
  for (final c in r.cortes) {
    if (c <= x) b++;
  }
  return b;
}

/// Número de día de una fecha (para casar sesiones entre valores).
int diaRadar(DateTime f) => DateTime.utc(f.year, f.month, f.day).millisecondsSinceEpoch ~/ 86400000;

/// Rasgos de un valor en todas sus velas (NaN = sin dato).
class _Valor {
  final String simbolo;
  final int n;
  final Int32List dia; // número de día (para casar fechas entre valores)
  final Float64List cierre, ret1, atrp, liq20, y1;
  final Uint8List up3, dn3;
  final List<Float64List> col; // un vector por rasgo propio (los de mercado se añaden después)
  final Uint8List base; // apto para las cuentas del mercado
  final Uint8List apto; // apto para avisar (sin mirar el día siguiente)
  final Int32List diasSig;
  _Valor(this.simbolo, this.n, this.dia, this.cierre, this.ret1, this.atrp, this.liq20, this.y1,
      this.up3, this.dn3, this.col, this.base, this.apto, this.diasSig);

  static const _citas = [61, 62, 63, 64, 65, 66, 125, 126, 127, 128, 250, 251, 252, 253, 254];

  static _Valor? de(Serie s) {
    // Limpieza igual que en la investigación
    final velas = [
      for (final v in s.velas)
        if (v.cierre > 0 && v.apertura > 0) v
    ];
    final n = velas.length;
    if (n < 300) return null;
    final c = Float64List(n), h = Float64List(n), l = Float64List(n), vol = Float64List(n);
    final dia = Int32List(n);
    for (var i = 0; i < n; i++) {
      final v = velas[i];
      c[i] = v.cierre;
      h[i] = math.max(math.max(v.apertura, v.maximo), math.max(v.minimo, v.cierre));
      l[i] = math.min(math.min(v.apertura, v.maximo), math.min(v.minimo, v.cierre));
      vol[i] = v.volumen;
      dia[i] = diaRadar(v.fecha);
    }
    Float64List nan() => Float64List(n)..fillRange(0, n, double.nan);
    final ret1 = nan(), tr = Float64List(n);
    for (var i = 0; i < n; i++) {
      if (i == 0) {
        tr[i] = h[i] - l[i];
      } else {
        ret1[i] = c[i] / c[i - 1] - 1;
        tr[i] = math.max(h[i] - l[i], math.max((h[i] - c[i - 1]).abs(), (l[i] - c[i - 1]).abs()));
      }
    }
    // Sumas acumuladas para las medias móviles
    Float64List acum(double Function(int i) f) {
      final a = Float64List(n + 1);
      for (var i = 0; i < n; i++) {
        a[i + 1] = a[i] + f(i);
      }
      return a;
    }

    final sTr = acum((i) => tr[i]);
    final sC = acum((i) => c[i]);
    final sV = acum((i) => vol[i]);
    final sCv = acum((i) => c[i] * vol[i]);
    final up3 = Uint8List(n), dn3 = Uint8List(n);
    for (var i = 1; i < n; i++) {
      if (ret1[i] >= movimientoFuerte) up3[i] = 1;
      if (ret1[i] <= -movimientoFuerte) dn3[i] = 1;
    }
    final sUp = acum((i) => up3[i].toDouble());
    final sDn = acum((i) => dn3[i].toDouble());
    final sSinVol = acum((i) => vol[i] <= 0 ? 1.0 : 0.0);
    final sSalto = acum((i) => i > 0 && (ret1[i] > 0.5 || ret1[i] < -0.5) ? 1.0 : 0.0);
    double media(Float64List a, int i, int p) => (a[i + 1] - a[i + 1 - p]) / p;

    final atr14 = nan(), atrp = nan(), compresion = nan(), rangoAtr = nan(), r5 = nan();
    final r1n = nan(), distMax = nan(), rsi = Float64List(n)..fillRange(0, n, 50);
    final distMm200 = nan(), volrel = nan(), clv = Float64List(n), liq20 = nan();
    final frecUp250 = nan(), frecDn250 = nan(), frecMov20 = nan(), cita = Float64List(n);
    final dow = Float64List(n), y1 = nan();
    final diasSig = Int32List(n)..fillRange(0, n, 9999);
    final anormal = Uint8List(n);
    for (var i = 0; i < n; i++) {
      if (i >= 13) {
        atr14[i] = media(sTr, i, 14);
        atrp[i] = atr14[i] / c[i];
        rangoAtr[i] = (h[i] - l[i]) / atr14[i];
      }
      if (i >= 49) compresion[i] = media(sTr, i, 5) / media(sTr, i, 50);
      if (i >= 13 && i >= 5) r5[i] = (c[i] / c[i - 5] - 1) / (atrp[i] * math.sqrt(5));
      if (i >= 14) {
        r1n[i] = ret1[i] / atrp[i - 1];
        double g = 0, p = 0;
        for (var k = i - 13; k <= i; k++) {
          final r = ret1[k];
          if (r > 0) {
            g += r;
          } else {
            p -= r;
          }
        }
        rsi[i] = g + p == 0 ? 50 : 100 * g / (g + p);
      }
      if (i >= 249) {
        var mx = h[i];
        for (var k = i - 249; k < i; k++) {
          if (h[k] > mx) mx = h[k];
        }
        distMax[i] = c[i] / mx - 1;
        frecUp250[i] = media(sUp, i, 250);
        frecDn250[i] = media(sDn, i, 250);
      }
      if (i >= 199) distMm200[i] = c[i] / media(sC, i, 200) - 1;
      if (i >= 20) {
        final m = (sV[i] - sV[i - 20]) / 20; // las 20 sesiones anteriores, sin hoy
        if (m > 0) volrel[i] = vol[i] / m;
      }
      clv[i] = h[i] - l[i] == 0 ? 0.5 : (c[i] - l[i]) / (h[i] - l[i]);
      if (i >= 19) {
        liq20[i] = media(sCv, i, 20);
        frecMov20[i] = media(sUp, i, 20) + media(sDn, i, 20);
      }
      if (i >= 1) {
        final a = atrp[i - 1];
        if ((a.isFinite && ret1[i].abs() > 2.5 * a) || (volrel[i].isFinite && volrel[i] > 3)) {
          anormal[i] = 1;
        }
      }
      dow[i] = (velas[i].fecha.weekday - 1).toDouble();
      if (i + 1 < n) {
        y1[i] = c[i + 1] / c[i] - 1;
        diasSig[i] = dia[i + 1] - dia[i];
      }
    }
    for (var i = 0; i < n; i++) {
      var k = 0;
      for (final d in _citas) {
        final j = i + 1 - d;
        if (j >= 0 && anormal[j] == 1) k++;
      }
      cita[i] = math.min(k, 3).toDouble();
    }
    final base = Uint8List(n), apto = Uint8List(n);
    for (var i = 260; i < n; i++) {
      final negociable = liq20[i] >= _liquidezMinRadar && c[i] >= _precioMinRadar && vol[i] > 0;
      if (negociable && ret1[i].isFinite && ret1[i].abs() <= 0.5) base[i] = 1;
      final sinSaltos = i >= 29 && sSalto[i + 1] - sSalto[i - 29] == 0;
      final conVolumen = media(sSinVol, i, 20) <= 0.2;
      if (negociable && sinSaltos && conVolumen && atrp[i].isFinite) apto[i] = 1;
    }
    // El orden tiene que ser el de _rasgos (los de mercado, ix_atrp y mk_mov5, se rellenan luego)
    final col = <Float64List>[
      atrp, frecUp250, frecDn250, frecMov20, r1n, rangoAtr, compresion, volrel, distMax, r5, clv,
      cita, nan(), nan(), dow, liq20, rsi, distMm200,
    ];
    return _Valor(s.simbolo, n, dia, c, ret1, atrp, liq20, y1, up3, dn3, col, base, apto, diasSig);
  }
}

const _iIxAtrp = 12, _iMkMov5 = 13;

/// Todos los valores de una bolsa con el contexto del mercado ya calculado.
class _Mercado {
  final List<_Valor> valores; // por orden alfabético de símbolo
  final Int32List dias; // calendario: días con algún dato, en orden
  final Map<int, int> posDia;
  final Int32List mkN;
  _Mercado(this.valores, this.dias, this.posDia, this.mkN);

  static _Mercado? de(List<Serie> series, Serie? indice) {
    final ordenadas = [...series]..sort((a, b) => a.simbolo.compareTo(b.simbolo));
    final valores = <_Valor>[];
    for (final s in ordenadas) {
      final v = _Valor.de(s);
      if (v != null) valores.add(v);
    }
    if (valores.isEmpty) return null;
    final todos = <int>{};
    for (final v in valores) {
      todos.addAll(v.dia);
    }
    final dias = Int32List.fromList(todos.toList()..sort());
    final posDia = {for (var k = 0; k < dias.length; k++) dias[k]: k};
    final nD = dias.length;
    // Qué parte del mercado se mueve fuerte cada día
    final mkN = Int32List(nD);
    final up = Float64List(nD), dn = Float64List(nD);
    for (final v in valores) {
      for (var i = 0; i < v.n; i++) {
        if (v.base[i] == 0) continue;
        final k = posDia[v.dia[i]]!;
        mkN[k]++;
        up[k] += v.up3[i];
        dn[k] += v.dn3[i];
      }
    }
    // Media de las 5 últimas sesiones con mercado suficiente
    final mov5 = Float64List(nD)..fillRange(0, nD, double.nan);
    final ventana = <double>[];
    for (var k = 0; k < nD; k++) {
      if (mkN[k] < 5) continue;
      ventana.add((up[k] + dn[k]) / mkN[k]);
      if (ventana.length > 5) ventana.removeAt(0);
      mov5[k] = ventana.reduce((a, b) => a + b) / ventana.length;
    }
    // Volatilidad del índice
    final ixAtrp = Float64List(nD)..fillRange(0, nD, double.nan);
    if (indice != null) {
      final vi = [
        for (final v in indice.velas)
          if (v.cierre > 0 && v.apertura > 0) v
      ];
      final tr = Float64List(vi.length);
      for (var i = 0; i < vi.length; i++) {
        final h = math.max(math.max(vi[i].apertura, vi[i].maximo), math.max(vi[i].minimo, vi[i].cierre));
        final l = math.min(math.min(vi[i].apertura, vi[i].maximo), math.min(vi[i].minimo, vi[i].cierre));
        tr[i] = i == 0
            ? h - l
            : math.max(h - l, math.max((h - vi[i - 1].cierre).abs(), (l - vi[i - 1].cierre).abs()));
      }
      double suma = 0;
      for (var i = 0; i < vi.length; i++) {
        suma += tr[i];
        if (i >= 14) suma -= tr[i - 14];
        if (i >= 13) {
          final k = posDia[diaRadar(vi[i].fecha)];
          if (k != null) ixAtrp[k] = suma / 14 / vi[i].cierre;
        }
      }
    }
    for (final v in valores) {
      final a = v.col[_iIxAtrp], b = v.col[_iMkMov5];
      for (var i = 0; i < v.n; i++) {
        final k = posDia[v.dia[i]]!;
        a[i] = ixAtrp[k];
        b[i] = mov5[k];
      }
    }
    return _Mercado(valores, dias, posDia, mkN);
  }
}

class _Modelo {
  final Float64List pesos;
  final double sesgo;
  _Modelo(this.pesos, this.sesgo);

  double z(Uint8List idx, int fila) {
    var s = sesgo;
    final a = fila * _nRasgos;
    for (var f = 0; f < _nRasgos; f++) {
      s += pesos[_desplazamiento[f] + idx[a + f]];
    }
    return s;
  }

  double p(Uint8List idx, int fila) => 1 / (1 + math.exp(-z(idx, fila)));
}

/// Regresión logística por lotes en orden cronológico (Adagrad), idéntica a
/// la de la investigación.
_Modelo _entrenar(Uint8List idx, Uint8List y, Float64List w, int n,
    {int epocas = 6, int lote = 4000, double tasa = 0.3, double l2 = 1e-4}) {
  double sy = 0, sw0 = 0;
  for (var r = 0; r < n; r++) {
    sy += w[r] * y[r];
    sw0 += w[r];
  }
  final base = sw0 > 0 ? (sy / sw0).clamp(1e-4, 1 - 1e-4).toDouble() : 0.05;
  var sesgo = math.log(base / (1 - base));
  final pesos = Float64List(_nPesos);
  final g2 = Float64List(_nPesos)..fillRange(0, _nPesos, 1e-8);
  var g2s = 1e-8;
  final g = Float64List(_nPesos);
  for (var e = 0; e < epocas; e++) {
    for (var a = 0; a < n; a += lote) {
      final fin = math.min(a + lote, n);
      g.fillRange(0, _nPesos, 0);
      double gs = 0, sw = 0;
      for (var r = a; r < fin; r++) {
        var z = sesgo;
        final o = r * _nRasgos;
        for (var f = 0; f < _nRasgos; f++) {
          z += pesos[_desplazamiento[f] + idx[o + f]];
        }
        final err = (1 / (1 + math.exp(-z)) - y[r]) * w[r];
        sw += w[r];
        gs += err;
        for (var f = 0; f < _nRasgos; f++) {
          g[_desplazamiento[f] + idx[o + f]] += err;
        }
      }
      if (sw <= 0) continue;
      for (var k = 0; k < _nPesos; k++) {
        final gk = g[k] / sw + l2 * pesos[k];
        g2[k] += gk * gk;
        pesos[k] -= tasa * gk / math.sqrt(g2[k]);
      }
      final gsn = gs / sw;
      g2s += gsn * gsn;
      sesgo -= tasa * gsn / math.sqrt(g2s);
    }
  }
  return _Modelo(pesos, sesgo);
}

double _auc(List<double> p, List<int> y) {
  final orden = List<int>.generate(p.length, (i) => i)..sort((a, b) => p[a].compareTo(p[b]));
  double sumaRangos = 0;
  var pos = 0;
  var i = 0;
  while (i < orden.length) {
    var j = i;
    while (j + 1 < orden.length && p[orden[j + 1]] == p[orden[i]]) {
      j++;
    }
    final rango = (i + j) / 2 + 1; // rango medio de los empates
    for (var k = i; k <= j; k++) {
      if (y[orden[k]] == 1) {
        sumaRangos += rango;
        pos++;
      }
    }
    i = j + 1;
  }
  final neg = p.length - pos;
  if (pos == 0 || neg == 0) return 0.5;
  return (sumaRangos - pos * (pos + 1) / 2) / (pos * neg);
}

/// Entrena el radar de una bolsa con todo su histórico. Devuelve el modelo,
/// su comprobación con el último año (que no ha visto al entrenar) y los
/// patrones que encuentra, marcando cuáles se repiten año tras año.
/// args: ruta (carpeta de datos) y mercado ('espana' o 'eeuu').
Map<String, dynamic> entrenarRadar(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final al = Almacen(ruta);
  final series = <Serie>[];
  for (final s in valoresDe(mercado).keys) {
    final serie = al.leerSerieCompleta(s);
    if (serie != null && serie.velas.length >= 300) series.add(serie);
  }
  final mk = _Mercado.de(series, al.leerSerieCompleta(indiceDe(mercado)));
  if (mk == null) return {'error': 'No hay histórico descargado.'};
  final nD = mk.dias.length;

  // Filas aptas con resultado conocido, en orden de fecha y símbolo
  final filaValor = <int>[], filaI = <int>[], filaDia = <int>[];
  final cursor = List<int>.filled(mk.valores.length, 0);
  for (var k = 0; k < nD; k++) {
    if (mk.mkN[k] < 5) {
      for (var s = 0; s < mk.valores.length; s++) {
        final v = mk.valores[s];
        while (cursor[s] < v.n && v.dia[cursor[s]] <= mk.dias[k]) {
          cursor[s]++;
        }
      }
      continue;
    }
    for (var s = 0; s < mk.valores.length; s++) {
      final v = mk.valores[s];
      while (cursor[s] < v.n && v.dia[cursor[s]] < mk.dias[k]) {
        cursor[s]++;
      }
      final i = cursor[s];
      if (i >= v.n || v.dia[i] != mk.dias[k]) continue;
      cursor[s]++;
      if (v.apto[i] == 0) continue;
      final y = v.y1[i];
      if (!y.isFinite || y.abs() > 0.5 || v.diasSig[i] > 7) continue;
      filaValor.add(s);
      filaI.add(i);
      filaDia.add(k);
    }
  }
  final n = filaValor.length;
  if (n < 20000) return {'error': 'Histórico insuficiente para entrenar el radar ($n filas).'};

  final idx = Uint8List(n * _nRasgos);
  final yUp = Uint8List(n), yDn = Uint8List(n);
  final anio = Int32List(n);
  for (var r = 0; r < n; r++) {
    final v = mk.valores[filaValor[r]];
    final i = filaI[r];
    for (var f = 0; f < _nRasgos; f++) {
      idx[r * _nRasgos + f] = _tramo(_rasgos[f], v.col[f][i]);
    }
    final y = v.y1[i];
    if (y >= movimientoFuerte) yUp[r] = 1;
    if (y <= -movimientoFuerte) yDn[r] = 1;
    anio[r] =
        DateTime.fromMillisecondsSinceEpoch(mk.dias[filaDia[r]] * 86400000, isUtc: true).year;
  }

  Float64List pesosHasta(int nFilas) {
    final w = Float64List(nFilas);
    if (nFilas == 0) return w;
    final ultimo = mk.dias[filaDia[nFilas - 1]];
    for (var r = 0; r < nFilas; r++) {
      final edad = (ultimo - mk.dias[filaDia[r]]) / 365.25;
      w[r] = math.pow(0.5, edad / _vidaMedia).toDouble();
    }
    return w;
  }

  // --- Comprobación: entreno sin las últimas 250 sesiones y pruebo en ellas
  final corte = nD - 250;
  var nTr = 0;
  while (nTr < n && filaDia[nTr] < corte) {
    nTr++;
  }
  Map<String, dynamic>? validacion;
  if (nTr > 20000 && n - nTr > 2000) {
    final w = pesosHasta(nTr);
    final mUp = _entrenar(idx, yUp, w, nTr);
    final mDn = _entrenar(idx, yDn, w, nTr);
    final pU = <double>[], pD = <double>[];
    final yU = <int>[], yD = <int>[];
    for (var r = nTr; r < n; r++) {
      pU.add(mUp.p(idx, r));
      pD.add(mDn.p(idx, r));
      yU.add(yUp[r]);
      yD.add(yDn[r]);
    }
    // Los tres con más probabilidad de subida de cada día
    var avisos = 0, aciertosUp = 0, aciertosDn = 0, altos = 0, altosUp = 0;
    double sumaP = 0;
    var a = nTr;
    while (a < n) {
      var b = a;
      while (b < n && filaDia[b] == filaDia[a]) {
        b++;
      }
      final orden = List<int>.generate(b - a, (i) => a + i)
        ..sort((x, y) {
          final d = pU[y - nTr].compareTo(pU[x - nTr]);
          return d != 0 ? d : x.compareTo(y);
        });
      for (final r in orden.take(3)) {
        avisos++;
        aciertosUp += yUp[r];
        aciertosDn += yDn[r];
      }
      a = b;
    }
    for (var k = 0; k < pU.length; k++) {
      if (pU[k] >= 0.20) {
        altos++;
        altosUp += yU[k];
        sumaP += pU[k];
      }
    }
    final nTe = n - nTr;
    validacion = {
      'sesiones': nD - corte,
      'filas': nTe,
      'baseSube': yU.fold(0, (s, x) => s + x) / nTe * 100,
      'baseCae': yD.fold(0, (s, x) => s + x) / nTe * 100,
      'aucSube': _auc(pU, yU),
      'aucCae': _auc(pD, yD),
      'avisos': avisos,
      'top3Sube': avisos == 0 ? 0.0 : aciertosUp / avisos * 100,
      'top3Cae': avisos == 0 ? 0.0 : aciertosDn / avisos * 100,
      'altos': altos,
      'altosSube': altos == 0 ? 0.0 : altosUp / altos * 100,
      'altosPrevisto': altos == 0 ? 0.0 : sumaP / altos * 100,
    };
  }

  // --- Modelo definitivo con todo el histórico
  final w = pesosHasta(n);
  final mUp = _entrenar(idx, yUp, w, n);
  final mDn = _entrenar(idx, yDn, w, n);

  // --- Patrones: qué situaciones preceden a un movimiento fuerte y si se
  //     repiten año tras año o solo últimamente
  final anios = anio.toSet().toList()..sort();
  final ultimoAnio = anios.last;
  final baseAnio = <int, List<int>>{for (final a in anios) a: [0, 0, 0]}; // n, up, dn
  var totalUp = 0, totalDn = 0;
  for (var r = 0; r < n; r++) {
    final b = baseAnio[anio[r]]!;
    b[0]++;
    b[1] += yUp[r];
    b[2] += yDn[r];
    totalUp += yUp[r];
    totalDn += yDn[r];
  }
  final patrones = <Map<String, dynamic>>[];
  for (var f = 0; f < _nRasgos; f++) {
    final rasgo = _rasgos[f];
    for (var t = 0; t < rasgo.tramos.length; t++) {
      final texto = rasgo.tramos[t];
      if (texto.isEmpty) continue;
      var nT = 0, upT = 0, dnT = 0;
      final porAnio = <int, List<int>>{};
      for (var r = 0; r < n; r++) {
        if (idx[r * _nRasgos + f] != t) continue;
        nT++;
        upT += yUp[r];
        dnT += yDn[r];
        final p = porAnio.putIfAbsent(anio[r], () => [0, 0]);
        p[0]++;
        p[1] += yUp[r];
      }
      if (nT < 1500 || totalUp == 0 || totalDn == 0) continue;
      final lift = (upT / nT) / (totalUp / n);
      final liftDn = (dnT / nT) / (totalDn / n);
      if (lift < 1.3 && lift > 0.6) continue;
      var medidos = 0, aFavor = 0;
      var nRec = 0, upRec = 0, nBaseRec = 0, upBaseRec = 0;
      porAnio.forEach((a, p) {
        final b = baseAnio[a]!;
        if (a >= ultimoAnio - 1) {
          nRec += p[0];
          upRec += p[1];
          nBaseRec += b[0];
          upBaseRec += b[1];
        }
        if (p[0] < 40 || b[1] == 0) return;
        medidos++;
        final la = (p[1] / p[0]) / (b[1] / b[0]);
        if ((lift > 1) == (la > 1)) aFavor++;
      });
      if (medidos < 5) continue;
      final liftRec =
          nRec >= 80 && upBaseRec > 0 ? (upRec / nRec) / (upBaseRec / nBaseRec) : null;
      final constancia = aFavor / medidos;
      final recienteFuerte = liftRec != null && (lift > 1 ? liftRec >= 1.3 : liftRec <= 0.6);
      final clase = constancia >= 0.8
          ? 'constante'
          : recienteFuerte
              ? 'reciente'
              : 'irregular';
      patrones.add({
        'texto': texto,
        'rasgo': rasgo.id,
        'n': nT,
        'sube': upT / nT * 100,
        'cae': dnT / nT * 100,
        'lift': lift,
        'liftCae': liftDn,
        'anios': medidos,
        'aFavor': aFavor,
        'liftReciente': liftRec,
        'clase': clase,
      });
    }
  }
  // Primero los que más anuncian un movimiento fuerte; al final, los de más calma
  patrones.sort((a, b) => (b['lift'] as double).compareTo(a['lift'] as double));

  return {
    'mercado': mercado.name,
    'fecha': DateTime.now().millisecondsSinceEpoch,
    'filas': n,
    'valores': mk.valores.length,
    'desde': mk.dias[filaDia.first] * 86400000,
    'hasta': mk.dias[filaDia.last] * 86400000,
    'baseSube': totalUp / n * 100,
    'baseCae': totalDn / n * 100,
    'pesosSube': mUp.pesos.toList(),
    'sesgoSube': mUp.sesgo,
    'pesosCae': mDn.pesos.toList(),
    'sesgoCae': mDn.sesgo,
    'nPesos': _nPesos,
    'validacion': validacion,
    'patrones': patrones.length <= 40
        ? patrones
        : [...patrones.take(28), ...patrones.skip(patrones.length - 12)],
  };
}

/// Predicciones para la sesión siguiente a la última de [leer], con el
/// modelo guardado. Devuelve null si el modelo no vale para esta versión.
Map<String, dynamic>? predecirRadar({
  required Mercado mercado,
  required Map<String, dynamic> modelo,
  required Serie? Function(String simbolo) leer,
  required Serie? indice,
}) {
  if (modelo['nPesos'] != _nPesos || modelo['pesosSube'] == null) return null;
  final mUp = _Modelo(
      Float64List.fromList((modelo['pesosSube'] as List).map((x) => (x as num).toDouble()).toList()),
      (modelo['sesgoSube'] as num).toDouble());
  final mDn = _Modelo(
      Float64List.fromList((modelo['pesosCae'] as List).map((x) => (x as num).toDouble()).toList()),
      (modelo['sesgoCae'] as num).toDouble());
  final series = <Serie>[];
  for (final s in valoresDe(mercado).keys) {
    final serie = leer(s);
    if (serie != null && serie.velas.length >= 300) series.add(serie);
  }
  final mk = _Mercado.de(series, indice);
  if (mk == null) return null;
  // La última sesión con mercado suficiente
  var k = mk.dias.length - 1;
  while (k >= 0 && mk.mkN[k] < 5) {
    k--;
  }
  if (k < 0) return null;
  final dia = mk.dias[k];
  final lista = <Map<String, dynamic>>[];
  final idx = Uint8List(_nRasgos);
  for (final v in mk.valores) {
    final i = v.n - 1;
    if (v.dia[i] != dia || v.apto[i] == 0) continue;
    for (var f = 0; f < _nRasgos; f++) {
      idx[f] = _tramo(_rasgos[f], v.col[f][i]);
    }
    final pSube = mUp.p(idx, 0), pCae = mDn.p(idx, 0);
    // Los motivos que más empujan la probabilidad de movimiento
    final aportes = <(double, String)>[];
    for (var f = 0; f < _nRasgos; f++) {
      final t = idx[f];
      if (t >= _rasgos[f].tramos.length) continue;
      final texto = _rasgos[f].tramos[t];
      if (texto.isEmpty) continue;
      final a = mUp.pesos[_desplazamiento[f] + t] + mDn.pesos[_desplazamiento[f] + t];
      if (a > 0.05) aportes.add((a, texto));
    }
    aportes.sort((a, b) => b.$1.compareTo(a.$1));
    lista.add({
      'simbolo': v.simbolo,
      'empresa': nombreDe(v.simbolo),
      'pSube': pSube * 100,
      'pCae': pCae * 100,
      'normalSube': v.col[1][i].isFinite ? v.col[1][i] * 100 : null,
      'normalCae': v.col[2][i].isFinite ? v.col[2][i] * 100 : null,
      'cierre': v.cierre[i],
      'atrPct': v.atrp[i] * 100,
      'motivos': [for (final a in aportes.take(3)) a.$2],
    });
  }
  lista.sort((a, b) => ((b['pSube'] as double) + (b['pCae'] as double))
      .compareTo((a['pSube'] as double) + (a['pCae'] as double)));
  return {
    'mercado': mercado.name,
    'sesion': DateTime.fromMillisecondsSinceEpoch(dia * 86400000, isUtc: true)
        .millisecondsSinceEpoch,
    'dia': dia,
    'analizados': lista.length,
    'lista': lista,
  };
}

/// Comprueba las predicciones de una sesión con lo que pasó en la siguiente y
/// lo suma al marcador [marcador]. Devuelve las filas con su resultado, o
/// null si todavía no hay sesión siguiente completa.
List<Map<String, dynamic>>? comprobarRadar({
  required Map<String, dynamic> prediccion,
  required Serie? Function(String simbolo) leer,
  required bool Function(DateTime fechaVela) velaCompleta,
  required Map<String, dynamic> marcador,
}) {
  final dia = (prediccion['dia'] as num).toInt();
  final lista = (prediccion['lista'] as List).cast<Map>();
  final filas = <Map<String, dynamic>>[];
  var conDato = 0;
  for (final p in lista) {
    final s = leer(p['simbolo'] as String);
    if (s == null) continue;
    var i = -1;
    for (var k = s.velas.length - 1; k >= 0; k--) {
      final d = diaRadar(s.velas[k].fecha);
      if (d == dia) i = k;
      if (d <= dia) break;
    }
    if (i < 0 || i + 1 >= s.velas.length) continue;
    final sig = s.velas[i + 1];
    if (!velaCompleta(sig.fecha)) continue;
    final r = (sig.cierre / s.velas[i].cierre - 1) * 100;
    if (r.abs() > 50) continue;
    conDato++;
    filas.add({...p.cast<String, dynamic>(), 'resultado': r});
  }
  if (conDato < math.max(3, lista.length ~/ 2)) return null;

  const bandas = [5.0, 10.0, 20.0, 30.0];
  int banda(double p) {
    var b = 0;
    for (final c in bandas) {
      if (p >= c) b++;
    }
    return b;
  }

  final porBanda = [
    for (final b in (marcador['bandas'] as List? ?? List.generate(5, (_) => [0, 0, 0, 0])))
      (b as List).map((x) => (x as num).toInt()).toList()
  ];
  while (porBanda.length < 5) {
    porBanda.add([0, 0, 0, 0]);
  }
  for (final f in filas) {
    final r = f['resultado'] as double;
    // [casos por prob. de subida, subieron fuerte, casos por prob. de caída, cayeron fuerte]
    final bu = banda((f['pSube'] as num).toDouble()), bd = banda((f['pCae'] as num).toDouble());
    porBanda[bu][0]++;
    if (r >= movimientoFuerte * 100) porBanda[bu][1]++;
    porBanda[bd][2]++;
    if (r <= -movimientoFuerte * 100) porBanda[bd][3]++;
  }
  marcador['bandas'] = porBanda;
  // Los tres primeros del radar de ese día
  final top = filas.take(3).toList();
  marcador['topN'] = ((marcador['topN'] as num?) ?? 0) + top.length;
  marcador['topSube'] = ((marcador['topSube'] as num?) ?? 0) +
      top.where((f) => (f['resultado'] as double) >= movimientoFuerte * 100).length;
  marcador['topCae'] = ((marcador['topCae'] as num?) ?? 0) +
      top.where((f) => (f['resultado'] as double) <= -movimientoFuerte * 100).length;
  marcador['sesiones'] = ((marcador['sesiones'] as num?) ?? 0) + 1;
  marcador['casos'] = ((marcador['casos'] as num?) ?? 0) + filas.length;
  marcador['subieron'] = ((marcador['subieron'] as num?) ?? 0) +
      filas.where((f) => (f['resultado'] as double) >= movimientoFuerte * 100).length;
  marcador['cayeron'] = ((marcador['cayeron'] as num?) ?? 0) +
      filas.where((f) => (f['resultado'] as double) <= -movimientoFuerte * 100).length;
  return filas;
}
