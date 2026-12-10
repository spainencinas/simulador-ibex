/// Entrenamiento con el histórico (30-40 años).
///
/// Recorre el pasado día a día como si operase en tiempo real: decide con el
/// cierre de cada día, compra a la apertura del siguiente, vigila stop y
/// objetivo, y APRENDE de cada operación cerrada exactamente igual que hará
/// después en tiempo real. Al terminar, los pesos aprendidos se pueden aplicar
/// al simulador.
///
/// Es código Dart puro para poder ejecutarse en un hilo aparte (Isolate).
library;

import 'dart:math' as math;

import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../datos/almacen.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import 'aprendizaje.dart';

class _Datos {
  final String simbolo;
  final Serie serie;
  final Indicadores ind;
  final List<int> mascara; // condiciones técnicas como bits (-1 = sin datos)
  final Map<int, int> indicePorDia;
  _Datos(this.simbolo, this.serie, this.ind, this.mascara, this.indicePorDia);
}

class _Pos {
  final String simbolo;
  final int mascara;
  final double entrada, stopInicial, objetivo, coste;
  final int acciones;
  final DateTime fechaEntrada;
  double stop;
  int sesiones = 0;
  bool nueva = true;
  _Pos(this.simbolo, this.mascara, this.entrada, this.stopInicial, this.objetivo,
      this.coste, this.acciones, this.fechaEntrada)
      : stop = stopInicial;
}

Map<String, bool> _desdeMascara(int m) => {
      for (var b = 0; b < condicionesTecnicas.length; b++)
        condicionesTecnicas[b]: (m >> b) & 1 == 1
    };

/// Ejecuta el entrenamiento. Devuelve un mapa con estadísticas y pesos aprendidos.
Map<String, dynamic> entrenarConHistorico(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final desde = DateTime((args['anioDesde'] as int?) ?? 1995);
  final capitalInicial = (args['capital'] as num?)?.toDouble() ?? 100000;
  final importe = (args['importe'] as num?)?.toDouble() ?? 10000;
  final maxOps = (args['maxOps'] as int?) ?? 5;
  final pesos = Map<String, double>.of(pesosIniciales);
  final pesosAntes = Map<String, double>.of(pesos);
  double umbral = umbralInicial;
  double mediaR = 0;

  final almacen = Almacen(ruta);
  final datos = <String, _Datos>{};
  final fechasSet = <int>{};

  for (final s in valoresOperables.keys) {
    final serie = almacen.leerSerie(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final mascara = List<int>.filled(serie.velas.length, -1);
    final porDia = <int, int>{};
    for (var i = 0; i < serie.velas.length; i++) {
      final ms = serie.velas[i].fecha.millisecondsSinceEpoch;
      porDia[ms] = i;
      fechasSet.add(ms);
      final c = condicionesEn(serie, ind, i);
      if (c == null) continue;
      var m = 0;
      for (var b = 0; b < condicionesTecnicas.length; b++) {
        if (c[condicionesTecnicas[b]] == true) m |= 1 << b;
      }
      mascara[i] = m;
    }
    datos[s] = _Datos(s, serie, ind, mascara, porDia);
  }
  if (datos.isEmpty) {
    return {'error': 'No hay datos descargados. Pulsa primero "Actualizar datos".'};
  }

  final fechas = fechasSet.where((f) => !DateTime.fromMillisecondsSinceEpoch(f).isBefore(desde)).toList()
    ..sort();

  double puntuacionMascara(int m) {
    double p = 0;
    for (var b = 0; b < condicionesTecnicas.length; b++) {
      if ((m >> b) & 1 == 1) p += pesos[condicionesTecnicas[b]] ?? 0;
    }
    return p;
  }

  double caja = capitalInicial;
  var posiciones = <_Pos>[];
  var pendientes = <List<dynamic>>[]; // [simbolo, atr, mascara]
  final ultimoCierre = <String, double>{};
  final resultadosR = <double>[];
  final curvaMensual = <int, double>{}; // yyyymm -> valor
  final curvaAnual = <int, double>{};
  int ops = 0, aciertos = 0;
  double sumaGan = 0, sumaPer = 0;
  double maxValor = capitalInicial, caidaMax = 0;
  final porCondicion = {
    for (final c in condicionesTecnicas) c: [0, 0, 0.0] // veces, aciertos, sumaR
  };

  final serieIbex = almacen.leerSerie(simboloIndice);

  void cerrar(_Pos p, double precio, DateTime fecha, String motivo) {
    final venta = precio * (1 - Riesgo.deslizamiento);
    final ingreso = p.acciones * venta * (1 - Riesgo.comision);
    final res = ingreso - p.coste;
    caja += ingreso;
    final resPct = res / p.coste * 100;
    final riesgoPct = (p.entrada - p.stopInicial) / p.entrada * 100;
    final r = riesgoPct > 0 ? resPct / riesgoPct : 0.0;
    ops++;
    if (res > 0) {
      aciertos++;
      sumaGan += res;
    } else {
      sumaPer += res;
    }
    resultadosR.add(r);
    final cond = _desdeMascara(p.mascara);
    cond.forEach((c, v) {
      if (!v) return;
      final e = porCondicion[c]!;
      e[0] = (e[0] as int) + 1;
      if (res > 0) e[1] = (e[1] as int) + 1;
      e[2] = (e[2] as double) + r;
    });
    // Aprendizaje
    mediaR = Aprendizaje.aprender(
        pesos: pesos, condiciones: cond, multiploR: r, mediaR: mediaR);
    final ult = resultadosR.length > 30
        ? resultadosR.sublist(resultadosR.length - 30)
        : resultadosR;
    if (ops % 10 == 0) umbral = Aprendizaje.ajustarUmbral(umbral, ult);
  }

  for (final ms in fechas) {
    final f = DateTime.fromMillisecondsSinceEpoch(ms);

    // 1) Compras pendientes a la apertura
    for (final p in pendientes) {
      final d = datos[p[0] as String]!;
      final i = d.indicePorDia[ms];
      if (i == null) continue;
      final v = d.serie.velas[i];
      final entrada = v.apertura * (1 + Riesgo.deslizamiento);
      final disponible = math.min(importe, caja);
      final acciones = (disponible / (entrada * (1 + Riesgo.comision))).floor();
      if (acciones <= 0) continue;
      final coste = acciones * entrada * (1 + Riesgo.comision);
      caja -= coste;
      final plan = planDesde(entrada, p[1] as double);
      posiciones.add(_Pos(d.simbolo, p[2] as int, entrada, plan.stop,
          plan.objetivo, coste, acciones, f));
    }
    pendientes = [];

    // 2) Gestión de posiciones
    final siguen = <_Pos>[];
    for (final p in posiciones) {
      final d = datos[p.simbolo]!;
      final i = d.indicePorDia[ms];
      if (i == null) {
        siguen.add(p);
        continue;
      }
      final v = d.serie.velas[i];
      p.sesiones++;
      final nueva = p.nueva;
      p.nueva = false;
      if (!nueva && v.apertura <= p.stop) {
        cerrar(p, v.apertura, f, 'hueco bajo el stop');
      } else if (!nueva && v.apertura >= p.objetivo) {
        cerrar(p, v.apertura, f, 'hueco sobre el objetivo');
      } else if (v.minimo <= p.stop) {
        cerrar(p, p.stop, f, 'stop');
      } else if (v.maximo >= p.objetivo) {
        cerrar(p, p.objetivo, f, 'objetivo');
      } else if (p.sesiones >= Riesgo.sesionesMaximas) {
        cerrar(p, v.cierre, f, 'tiempo máximo');
      } else {
        final riesgo = p.entrada - p.stopInicial;
        if (v.cierre >= p.entrada + riesgo && p.stop < p.entrada) p.stop = p.entrada;
        siguen.add(p);
      }
    }
    posiciones = siguen;

    // 3) Señales al cierre
    final huecos = maxOps - posiciones.length;
    final cand = <List<dynamic>>[];
    for (final d in datos.values) {
      final i = d.indicePorDia[ms];
      if (i == null) continue;
      ultimoCierre[d.simbolo] = d.serie.velas[i].cierre;
      if (huecos <= 0) continue;
      final m = d.mascara[i];
      if (m < 0) continue;
      final punt = puntuacionMascara(m);
      if (punt >= umbral && posiciones.every((p) => p.simbolo != d.simbolo)) {
        cand.add([punt, d.simbolo, d.ind.atr14[i]!, m]);
      }
    }
    cand.sort((a, b) => (b[0] as double).compareTo(a[0] as double));
    for (final c in cand.take(math.max(0, huecos))) {
      pendientes.add([c[1], c[2], c[3]]);
    }

    // Valor de la cartera
    final valor = caja +
        posiciones.fold<double>(
            0, (a, p) => a + p.acciones * (ultimoCierre[p.simbolo] ?? p.entrada));
    curvaMensual[f.year * 100 + f.month] = valor;
    curvaAnual[f.year] = valor;
    if (valor > maxValor) maxValor = valor;
    final caida = valor / maxValor - 1;
    if (caida < caidaMax) caidaMax = caida;
  }

  // Estadísticas
  final valorFinal = curvaMensual.isEmpty ? capitalInicial : curvaMensual.values.last;
  final anos = fechas.isEmpty
      ? 1.0
      : math.max(
          DateTime.fromMillisecondsSinceEpoch(fechas.last)
                  .difference(DateTime.fromMillisecondsSinceEpoch(fechas.first))
                  .inDays /
              365.25,
          0.1);
  final mensual = <double>[];
  double? ant;
  for (final v in curvaMensual.values) {
    if (ant != null) mensual.add(v / ant - 1);
    ant = v;
  }
  final porAnio = <Map<String, dynamic>>[];
  double base = capitalInicial;
  curvaAnual.forEach((anio, v) {
    porAnio.add({'anio': anio, 'pct': (v / base - 1) * 100});
    base = v;
  });

  double? ibexPct;
  if (serieIbex != null && fechas.isNotEmpty) {
    final vs = serieIbex.velas
        .where((v) =>
            !v.fecha.isBefore(DateTime.fromMillisecondsSinceEpoch(fechas.first)))
        .toList();
    if (vs.length > 1) ibexPct = (vs.last.cierre / vs.first.cierre - 1) * 100;
  }

  final total = (valorFinal / capitalInicial - 1);
  return {
    'desde': fechas.isEmpty ? null : fechas.first,
    'hasta': fechas.isEmpty ? null : fechas.last,
    'valores': datos.length,
    'capitalFinal': valorFinal,
    'rentabilidadTotalPct': total * 100,
    'rentabilidadAnualPct': (math.pow(1 + total, 1 / anos) - 1) * 100,
    'mensualMediaPct':
        mensual.isEmpty ? 0.0 : mensual.reduce((a, b) => a + b) / mensual.length * 100,
    'mesesSobre10': mensual.where((m) => m >= 0.10).length,
    'meses': mensual.length,
    'caidaMaxPct': caidaMax * 100,
    'operaciones': ops,
    'aciertosPct': ops == 0 ? 0.0 : aciertos / ops * 100,
    'factorBeneficio': sumaPer < 0 ? sumaGan / -sumaPer : null,
    'ibexPct': ibexPct,
    'ibexAnualPct': ibexPct == null
        ? null
        : (math.pow(1 + ibexPct / 100, 1 / anos) - 1) * 100,
    'porAnio': porAnio,
    'pesosAntes': pesosAntes,
    'pesos': pesos,
    'umbral': umbral,
    'mediaR': mediaR,
    'porCondicion': porCondicion.map((k, v) => MapEntry(k, {
          'veces': v[0],
          'aciertosPct': (v[0] as int) == 0 ? 0.0 : (v[1] as int) / (v[0] as int) * 100,
          'mediaR': (v[0] as int) == 0 ? 0.0 : (v[2] as double) / (v[0] as int),
        })),
  };
}
