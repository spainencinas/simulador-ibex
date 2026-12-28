/// Entrenamiento con el histórico (30-40 años) de la bolsa española o del Nasdaq.
/// (En el Nasdaq se simula en dólares como si fueran euros: lo que importa
/// para aprender son los porcentajes.)
///
/// Recorre el pasado día a día como si operase en tiempo real: decide con el
/// cierre de cada día y fija el precio de compra, el stop y el objetivo; al
/// día siguiente solo compra si el precio llega al previsto (y a ese precio
/// exacto); vigila stop y objetivo, y APRENDE de cada operación cerrada
/// exactamente igual que hará después en tiempo real. Al terminar, los pesos aprendidos se pueden aplicar
/// al simulador.
///
/// Es código Dart puro para ejecutarse en un hilo aparte (Isolate). Los datos
/// se guardan en listas compactas alineadas con el calendario del IBEX para
/// que quepan en la memoria del móvil.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../analisis/escaneo.dart' show subidaFuerte;
import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../datos/almacen.dart';
import '../datos/valores.dart';
import 'aprendizaje.dart';

class _Datos {
  final String simbolo;
  final Float32List ap, mx, mn, ci, atr; // NaN = sin sesión ese día
  final Int32List mascara; // condiciones técnicas como bits (-1 = sin datos)
  final Uint8List ritmo; // 1 = ese día cierra con buen ritmo de subida (sigueConRitmo)
  _Datos(this.simbolo, this.ap, this.mx, this.mn, this.ci, this.atr, this.mascara, this.ritmo);
}

class _Pos {
  final int valor; // índice en la lista de datos
  final int mascara;
  final double entrada, stopInicial, coste;
  double objetivo; // sube mientras el valor sigue con buen ritmo
  final int acciones;
  final bool alMomento; // comprada al escaparse hacia arriba, no en el precio previsto
  double stop;
  int sesiones = 0;
  bool nueva = true;
  // Para saber si ha perdido fuerza: su mejor cierre y en qué sesión lo marcó
  double mejorCierre = 0;
  int sesionMejor = 0;
  _Pos(this.valor, this.mascara, this.entrada, this.stopInicial, this.objetivo,
      this.coste, this.acciones,
      {this.alMomento = false})
      : stop = stopInicial;
}

Map<String, bool> _desdeMascara(int m) => {
      for (var b = 0; b < condicionesTecnicas.length; b++)
        condicionesTecnicas[b]: (m >> b) & 1 == 1
    };

Float32List _vacia(int n) {
  final l = Float32List(n);
  l.fillRange(0, n, double.nan);
  return l;
}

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
  double retroceso = retrocesoInicial;
  int ordenesEjecutadas = 0, ordenesNoEjecutadas = 0;
  // (Experimento) Vender lo que ha perdido fuerza para dejar sitio. 'rotar' =
  // {'desde': sesiones mínimas, 'g': solo si gana menos de g × R, 'k': sesiones sin
  // marcar un cierre mejor, 'siempre': aunque no haya otro valor esperando}. Una
  // posición ha perdido fuerza si además no «sigue con ritmo».
  final rotar = args['rotar'] as Map?;
  final rotarDesde = (rotar?['desde'] as num?)?.toInt() ?? 10;
  final rotarG = (rotar?['g'] as num?)?.toDouble() ?? 1.0;
  final rotarK = (rotar?['k'] as num?)?.toInt() ?? 8;
  final rotarSiempre = rotar?['siempre'] == true;
  int rotadas = 0, sinHueco = 0, diasLlena = 0, diasTotal = 0;
  double sumaRotadas = 0;
  // Compra al momento: si al día siguiente el valor no baja a mi precio y se va hacia
  // arriba, se compra en cuanto supera el cierre en [escapeMin] × ATR (y como mucho hasta
  // [escapeMax] × ATR). [escapeRetraso] = lo que tardo en verlo, también en ATR.
  final escape = (args['escape'] as bool?) ?? true;
  final escapeMin = (args['escapeMin'] as num?)?.toDouble() ?? Riesgo.escapeMinAtr;
  final escapeMax = (args['escapeMax'] as num?)?.toDouble() ?? Riesgo.escapeMaxAtr;
  final escapeRetraso = (args['escapeRetraso'] as num?)?.toDouble() ?? Riesgo.escapeRetrasoAtr;
  // Resultados según cómo se entró: [operaciones, aciertos, suma %, suma R]
  final porEntrada = {
    'limite': <num>[0, 0, 0.0, 0.0],
    'alMomento': <num>[0, 0, 0.0, 0.0],
  };

  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final almacen = Almacen(ruta);
  final ibex = almacen.leerSerieCompleta(indiceDe(mercado));
  if (ibex == null || ibex.velas.length < 300) {
    return {
      'error': 'Falta el histórico del ${nombreDe(indiceDe(mercado))}. '
          'Pulsa actualizar en "Hoy" y espera a que termine.'
    };
  }
  // Calendario de sesiones = días con cotización del IBEX
  final calendario = [for (final v in ibex.velas) v.fecha];
  final nG = calendario.length;
  final indiceGlobal = <int, int>{
    for (var g = 0; g < nG; g++) calendario[g].millisecondsSinceEpoch: g
  };
  final cierreIbex = Float32List(nG);
  for (var g = 0; g < nG; g++) {
    cierreIbex[g] = ibex.velas[g].cierre;
  }
  // Mercado bajista: el índice por debajo de su media de 200 sesiones
  final indIndice = Indicadores.de(ibex);
  final bajista = List<bool>.generate(
      nG, (g) => indIndice.mm200[g] != null && cierreIbex[g] < indIndice.mm200[g]!);

  final datos = <_Datos>[];
  for (final s in valoresDe(mercado).keys) {
    final serie = almacen.leerSerieCompleta(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final ap = _vacia(nG), mx = _vacia(nG), mn = _vacia(nG), ci = _vacia(nG), atr = _vacia(nG);
    final mascara = Int32List(nG)..fillRange(0, nG, -1);
    final ritmo = Uint8List(nG);
    for (var i = 0; i < serie.velas.length; i++) {
      final g = indiceGlobal[serie.velas[i].fecha.millisecondsSinceEpoch];
      if (g == null) continue;
      final v = serie.velas[i];
      ap[g] = v.apertura;
      mx[g] = v.maximo;
      mn[g] = v.minimo;
      ci[g] = v.cierre;
      atr[g] = ind.atr14[i] ?? double.nan;
      if (sigueConRitmo(serie, ind, i)) ritmo[g] = 1;
      final c = condicionesEn(serie, ind, i,
          mercadoBajista: bajista[g], liquidezMin: liquidezMinimaPara(importe));
      if (c == null) continue;
      var m = 0;
      for (var b = 0; b < condicionesTecnicas.length; b++) {
        if (c[condicionesTecnicas[b]] == true) m |= 1 << b;
      }
      mascara[g] = m;
    }
    datos.add(_Datos(s, ap, mx, mn, ci, atr, mascara, ritmo));
  }
  if (datos.isEmpty) {
    return {'error': 'No hay datos descargados. Pulsa primero actualizar en "Hoy".'};
  }

  var gInicio = 0;
  while (gInicio < nG && calendario[gInicio].isBefore(desde)) {
    gInicio++;
  }
  if (gInicio >= nG - 1) return {'error': 'No hay datos desde ese año.'};

  double puntuacionMascara(int m) {
    double p = 0;
    for (var b = 0; b < condicionesTecnicas.length; b++) {
      if ((m >> b) & 1 == 1) p += pesos[condicionesTecnicas[b]] ?? 0;
    }
    return p;
  }

  double caja = capitalInicial;
  var posiciones = <_Pos>[];
  var pendientes = <List<dynamic>>[]; // [valor, entrada, stop, objetivo, mascara, cierre, atr]
  final ultimoCierre = Float64List(datos.length)..fillRange(0, datos.length, double.nan);
  final resultadosR = <double>[];
  final curvaMensual = <int, double>{}; // aaaamm -> valor
  final curvaAnual = <int, double>{};
  int ops = 0, aciertos = 0, erroresDatos = 0;
  double sumaGan = 0, sumaPer = 0;
  double maxValor = capitalInicial, caidaMax = 0;
  final porCondicion = {
    for (final c in condicionesTecnicas) c: <num>[0, 0, 0.0] // veces, aciertos, sumaR
  };
  final porValor = <String, List<num>>{}; // simbolo -> [ops, aciertos, resultado €]

  void cerrar(_Pos p, double precioSalida) {
    // Un salto imposible es un error de datos: se cierra sin resultado y no se aprende
    final sospechoso = Aprendizaje.resultadoSospechoso(p.entrada, precioSalida);
    final precio = sospechoso ? p.entrada : precioSalida;
    if (sospechoso) erroresDatos++;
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
      e[0] = e[0] + 1;
      if (res > 0) e[1] = e[1] + 1;
      e[2] = e[2] + r;
    });
    final pv = porValor.putIfAbsent(datos[p.valor].simbolo, () => <num>[0, 0, 0.0]);
    pv[0] = pv[0] + 1;
    if (res > 0) pv[1] = pv[1] + 1;
    pv[2] = pv[2] + res;
    if (!sospechoso) {
      final pe = porEntrada[p.alMomento ? 'alMomento' : 'limite']!;
      pe[0] = pe[0] + 1;
      if (res > 0) pe[1] = pe[1] + 1;
      pe[2] = pe[2] + resPct;
      pe[3] = pe[3] + r;
    }
    // Aprendizaje
    if (sospechoso) return;
    mediaR = Aprendizaje.aprender(
        pesos: pesos, condiciones: cond, multiploR: r, mediaR: mediaR);
    if (ops % 10 == 0) {
      final ult = resultadosR.length > 30
          ? resultadosR.sublist(resultadosR.length - 30)
          : resultadosR;
      umbral = Aprendizaje.ajustarUmbral(umbral, ult);
    }
  }

  for (var g = gInicio; g < nG; g++) {
    final f = calendario[g];

    // 1) Órdenes limitadas fijadas ayer: se compra si el precio baja hasta el previsto,
    //    y exactamente a ese precio. Y, si no baja y el valor se va hacia arriba, se
    //    compra al momento (más caro, con el stop y el objetivo a su distancia de siempre).
    for (final p in pendientes) {
      final d = datos[p[0] as int];
      final minimo = d.mn[g];
      if (minimo.isNaN) continue; // ese valor no cotizó hoy
      final limite = p[1] as double;
      var entrada = limite;
      var stop = p[2] as double, objetivo = p[3] as double;
      var porLimite = minimo <= limite;
      var alMomento = false;
      if (escape) {
        final cierre = p[5] as double, atr = p[6] as double;
        final ap = d.ap[g].toDouble(), mx = d.mx[g].toDouble();
        final disparo = cierre + escapeMin * atr, tope = cierre + escapeMax * atr;
        alMomento = ap <= tope && mx >= disparo;
        if (porLimite && alMomento) {
          // Las dos cosas el mismo día: con velas diarias no se sabe cuál fue antes.
          // Se toma la que queda más cerca de la apertura.
          if (ap >= disparo) {
            porLimite = false;
          } else if (ap <= limite || ap - limite <= disparo - ap) {
            alMomento = false;
          } else {
            porLimite = false;
          }
        }
        if (porLimite) alMomento = false;
        if (alMomento) {
          // Al precio que hay cuando lo veo: algo por encima del disparo (o de la apertura)
          final visto = math.min(mx, math.max(ap, disparo) + escapeRetraso * atr);
          entrada = visto * (1 + Riesgo.deslizamiento);
          stop = entrada - Riesgo.multiplicadorAtrStop * atr;
          objetivo = entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop);
          if (stop <= 0) alMomento = false;
        }
      }
      if (!porLimite) {
        ordenesNoEjecutadas++;
        retroceso = Aprendizaje.ajustarRetroceso(retroceso, ejecutada: false);
        if (!alMomento) continue;
      }
      final disponible = math.min(importe, caja);
      final acciones = (disponible / (entrada * (1 + Riesgo.comision))).floor();
      if (acciones <= 0) continue;
      final coste = acciones * entrada * (1 + Riesgo.comision);
      caja -= coste;
      if (porLimite) {
        ordenesEjecutadas++;
        retroceso = Aprendizaje.ajustarRetroceso(retroceso, ejecutada: true);
      }
      posiciones.add(_Pos(p[0] as int, p[4] as int, entrada, stop, objetivo, coste, acciones,
          alMomento: alMomento));
    }
    pendientes = [];

    // 2) Gestión de posiciones
    final siguen = <_Pos>[];
    for (final p in posiciones) {
      final d = datos[p.valor];
      if (d.ci[g].isNaN) {
        siguen.add(p);
        continue;
      }
      final ap = d.ap[g], mx = d.mx[g], mn = d.mn[g], ci = d.ci[g];
      p.sesiones++;
      final nueva = p.nueva;
      p.nueva = false;
      if (!nueva && ap <= p.stop) {
        cerrar(p, ap);
      } else if (!nueva && ap >= p.objetivo) {
        cerrar(p, ap);
      } else if (mn <= p.stop) {
        cerrar(p, p.stop);
      } else if (!nueva && mx >= p.objetivo) {
        // El día de la compra no cuenta el objetivo: el máximo pudo ser antes de comprar
        cerrar(p, p.objetivo);
      } else {
        // Al cierre: plazo (sigue si va ganando), objetivo (sube si mantiene el ritmo) y
        // stop (sube con el valor), como en el simulador
        final r = revisarAlCierre(
            entrada: p.entrada,
            stopInicial: p.stopInicial,
            stop: p.stop,
            objetivo: p.objetivo,
            cierre: ci,
            sesiones: p.sesiones,
            plazo: Riesgo.sesionesMaximas,
            conRitmo: d.ritmo[g] == 1,
            usd: mercado == Mercado.eeuu);
        if (r.vender) {
          cerrar(p, ci);
        } else {
          p.stop = r.stop;
          p.objetivo = r.objetivo;
          if (ci > p.mejorCierre) {
            p.mejorCierre = ci;
            p.sesionMejor = p.sesiones;
          }
          siguen.add(p);
        }
      }
    }
    posiciones = siguen;

    // 3) Señales al cierre para comprar mañana
    var huecos = maxOps - posiciones.length;
    diasTotal++;
    if (huecos <= 0) diasLlena++;
    final cand = <List<dynamic>>[];
    for (var k = 0; k < datos.length; k++) {
      final d = datos[k];
      final ci = d.ci[g];
      if (ci.isNaN) continue;
      ultimoCierre[k] = ci;
      if (huecos <= 0 && rotar == null) {
        // Solo se cuenta lo que se queda fuera por no haber sitio
        final m = d.mascara[g];
        if (m >= 0 && !d.atr[g].isNaN && puntuacionMascara(m) >= umbral &&
            posiciones.every((p) => p.valor != k)) {
          sinHueco++;
        }
        continue;
      }
      final m = d.mascara[g];
      if (m < 0 || d.atr[g].isNaN) continue;
      final punt = puntuacionMascara(m);
      if (punt >= umbral && posiciones.every((p) => p.valor != k)) {
        cand.add([punt, k, d.atr[g].toDouble(), m]);
      }
    }
    if (rotar != null) {
      // Lo que ha perdido fuerza, de peor a mejor (lo que gana en R)
      double ganaR(_Pos p) =>
          (datos[p.valor].ci[g] - p.entrada) / (p.entrada - p.stopInicial);
      final flojas = [
        for (final p in posiciones)
          if (!datos[p.valor].ci[g].isNaN &&
              p.sesiones >= rotarDesde &&
              datos[p.valor].ritmo[g] != 1 &&
              p.sesiones - p.sesionMejor >= rotarK &&
              ganaR(p) < rotarG)
            p
      ]..sort((a, b) => ganaR(a).compareTo(ganaR(b)));
      final int libres = huecos > 0 ? huecos : 0;
      final int faltan = cand.length > libres ? cand.length - libres : 0;
      final int cuantas =
          rotarSiempre || flojas.length < faltan ? flojas.length : faltan;
      for (final p in flojas.take(cuantas)) {
        final antes = caja;
        cerrar(p, datos[p.valor].ci[g].toDouble());
        sumaRotadas += (caja - antes - p.coste) / p.coste * 100;
        rotadas++;
        posiciones.remove(p);
      }
      huecos = maxOps - posiciones.length;
      final int sitio = huecos > 0 ? huecos : 0;
      if (cand.length > sitio) sinHueco += cand.length - sitio;
    }
    if (cand.isNotEmpty) {
      cand.sort((a, b) => (b[0] as double).compareTo(a[0] as double));
      for (final c in cand.take(math.max(0, huecos))) {
        final k = c[1] as int;
        final plan = planOrden(datos[k].ci[g].toDouble(), c[2] as double, retroceso,
            usd: mercado == Mercado.eeuu);
        if (plan.entrada <= 0 || plan.stop <= 0) continue;
        pendientes.add([
          k,
          plan.entrada,
          plan.stop,
          plan.objetivo,
          c[3],
          datos[k].ci[g].toDouble(),
          c[2] as double,
        ]);
      }
    }

    // Valor de la cartera
    var valor = caja;
    for (final p in posiciones) {
      final u = ultimoCierre[p.valor];
      valor += p.acciones * (u.isNaN ? p.entrada : u);
    }
    curvaMensual[f.year * 100 + f.month] = valor;
    curvaAnual[f.year] = valor;
    if (valor > maxValor) maxValor = valor;
    final caida = valor / maxValor - 1;
    if (caida < caidaMax) caidaMax = caida;
  }

  // Estadísticas
  final valorFinal = curvaMensual.values.last;
  final anos = math.max(calendario.last.difference(calendario[gInicio]).inDays / 365.25, 0.1);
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
  final ibexPct = (cierreIbex[nG - 1] / cierreIbex[gInicio] - 1) * 100;

  final mejores = porValor.entries.toList()
    ..sort((a, b) => (b.value[2]).compareTo(a.value[2]));

  final total = valorFinal / capitalInicial - 1;
  return {
    'mercado': mercado == Mercado.eeuu ? 'eeuu' : 'espana',
    'indice': nombreDe(indiceDe(mercado)),
    'desde': calendario[gInicio].millisecondsSinceEpoch,
    'hasta': calendario.last.millisecondsSinceEpoch,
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
    'erroresDatos': erroresDatos,
    'ordenesEjecutadas': ordenesEjecutadas,
    'ordenesNoEjecutadas': ordenesNoEjecutadas,
    'rotadas': rotadas,
    'rotadasMediaPct': rotadas == 0 ? 0.0 : sumaRotadas / rotadas,
    'senalesSinHueco': sinHueco,
    'diasLlenaPct': diasTotal == 0 ? 0.0 : diasLlena / diasTotal * 100,
    'retroceso': retroceso,
    'escape': escape,
    'porEntrada': porEntrada.map((k, v) => MapEntry(k, {
          'operaciones': v[0],
          'aciertosPct': v[0] == 0 ? 0.0 : v[1] / v[0] * 100,
          'mediaPct': v[0] == 0 ? 0.0 : v[2] / v[0],
          'mediaR': v[0] == 0 ? 0.0 : v[3] / v[0],
        })),
    'aciertosPct': ops == 0 ? 0.0 : aciertos / ops * 100,
    'factorBeneficio': sumaPer < 0 ? sumaGan / -sumaPer : null,
    'ibexPct': ibexPct,
    'ibexAnualPct': (math.pow(1 + ibexPct / 100, 1 / anos) - 1) * 100,
    'porAnio': porAnio,
    'pesosAntes': pesosAntes,
    'pesos': pesos,
    'umbral': umbral,
    'mediaR': mediaR,
    'porCondicion': porCondicion.map((k, v) => MapEntry(k, {
          'veces': v[0],
          'aciertosPct': v[0] == 0 ? 0.0 : v[1] / v[0] * 100,
          'mediaR': v[0] == 0 ? 0.0 : v[2] / v[0],
        })),
    'mejoresValores': [
      for (final e in mejores.take(5))
        {'simbolo': e.key, 'empresa': nombreDe(e.key), 'ops': e.value[0], 'resultado': e.value[2]}
    ],
    'peoresValores': [
      for (final e in mejores.reversed.take(5))
        {'simbolo': e.key, 'empresa': nombreDe(e.key), 'ops': e.value[0], 'resultado': e.value[2]}
    ],
  };
}


/// Prueba histórica de las compras por subida fuerte: al cierre de un día en
/// el que un valor sube un 3 % o más rompiendo el máximo de la víspera con
/// volumen, se compra a ese cierre, con el mismo stop, objetivo y tiempo
/// máximo que el resto de operaciones.
Map<String, dynamic> probarSubidasFuertes(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final desde = DateTime((args['anioDesde'] as int?) ?? 2005);
  final capitalInicial = (args['capital'] as num?)?.toDouble() ?? 100000;
  final importe = (args['importe'] as num?)?.toDouble() ?? 10000;
  final maxOps = (args['maxOps'] as int?) ?? 5;
  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final almacen = Almacen(ruta);
  final indice = almacen.leerSerieCompleta(indiceDe(mercado));
  if (indice == null || indice.velas.length < 300) {
    return {'error': 'Falta el histórico del ${nombreDe(indiceDe(mercado))}.'};
  }
  final calendario = [for (final v in indice.velas) v.fecha];
  final nG = calendario.length;
  final indiceGlobal = <int, int>{
    for (var g = 0; g < nG; g++) calendario[g].millisecondsSinceEpoch: g
  };
  final liquidezMin = liquidezMinimaPara(importe);

  final ap = <Float32List>[], mx = <Float32List>[], mn = <Float32List>[], ci = <Float32List>[];
  final atr = <Float32List>[], senal = <Float32List>[];
  final sobre200 = <Uint8List>[];
  for (final s in valoresDe(mercado).keys) {
    final serie = almacen.leerSerieCompleta(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final v = serie.velas;
    final a = _vacia(nG), x = _vacia(nG), n = _vacia(nG), c = _vacia(nG);
    final t = _vacia(nG), se = _vacia(nG);
    final so = Uint8List(nG);
    for (var i = 0; i < v.length; i++) {
      final g = indiceGlobal[v[i].fecha.millisecondsSinceEpoch];
      if (g == null) continue;
      a[g] = v[i].apertura;
      x[g] = v[i].maximo;
      n[g] = v[i].minimo;
      c[g] = v[i].cierre;
      if (i < 31) continue;
      final ant = v[i - 1];
      final atrAnt = ind.atr14[i - 1];
      if (atrAnt == null || atrAnt <= 0 || ant.cierre <= 0) continue;
      final varDia = (v[i].cierre / ant.cierre - 1) * 100;
      if (varDia < subidaFuerte || varDia > 25) continue;
      if (v[i].cierre <= ant.maximo || v[i].cierre < precioMinimo) continue;
      final liq = ind.liquidez20[i - 1];
      if (liq == null || liq < liquidezMin) continue;
      double vol = 0;
      for (var k = i - 20; k < i; k++) {
        vol += v[k].volumen;
      }
      vol /= 20;
      if (vol <= 0 || v[i].volumen < 1.5 * vol) continue;
      final rsi = ind.rsi14[i];
      if (rsi != null && rsi > 80) continue;
      final m14 = ind.mm14[i];
      if (m14 != null && m14 > 0 && v[i].cierre / m14 - 1 > 0.15) continue;
      // Saltos imposibles en el último mes: suelen ser errores de datos
      var limpio = true;
      for (var k = i - 29; k < i; k++) {
        final previo = v[k - 1].cierre;
        final r = previo > 0 ? v[k].cierre / previo : 9.0;
        if (r > 1.5 || r < 0.5) limpio = false;
      }
      if (!limpio) continue;
      se[g] = varDia;
      t[g] = atrAnt;
      final m200 = ind.mm200[i];
      so[g] = m200 != null && v[i].cierre > m200 ? 1 : 0;
    }
    ap.add(a);
    mx.add(x);
    mn.add(n);
    ci.add(c);
    atr.add(t);
    senal.add(se);
    sobre200.add(so);
  }
  final nV = ci.length;
  if (nV == 0) return {'error': 'No hay datos descargados.'};

  var gInicio = 0;
  while (gInicio < nG && calendario[gInicio].isBefore(desde)) {
    gInicio++;
  }
  if (gInicio >= nG - 1) return {'error': 'No hay datos desde ese año.'};

  double caja = capitalInicial;
  var posiciones = <_Pos>[];
  final ultimoCierre = Float64List(nV)..fillRange(0, nV, double.nan);
  // Estadísticas por grupo: [0] bajo la media de 200, [1] sobre ella
  final ops = [0, 0], aciertos = [0, 0];
  final sumaPct = [0.0, 0.0];
  double sumaGan = 0, sumaPer = 0;
  double maxValor = capitalInicial, caidaMax = 0, valorFinal = capitalInicial;
  var erroresDatos = 0;

  void cerrar(_Pos p, double precioSalida) {
    final sospechoso = Aprendizaje.resultadoSospechoso(p.entrada, precioSalida);
    final precio = sospechoso ? p.entrada : precioSalida;
    final venta = precio * (1 - Riesgo.deslizamiento);
    final ingreso = p.acciones * venta * (1 - Riesgo.comision);
    final res = ingreso - p.coste;
    caja += ingreso;
    if (sospechoso) {
      erroresDatos++;
      return;
    }
    final grupo = p.mascara;
    ops[grupo]++;
    sumaPct[grupo] += res / p.coste * 100;
    if (res > 0) {
      aciertos[grupo]++;
      sumaGan += res;
    } else {
      sumaPer += res;
    }
  }

  for (var g = gInicio; g < nG; g++) {
    // 1) Gestión de las posiciones abiertas (compradas en cierres anteriores)
    final siguen = <_Pos>[];
    for (final p in posiciones) {
      final k = p.valor;
      final cierre = ci[k][g];
      if (cierre.isNaN) {
        siguen.add(p);
        continue;
      }
      final apertura = ap[k][g], maximo = mx[k][g], minimo = mn[k][g];
      p.sesiones++;
      if (apertura <= p.stop) {
        cerrar(p, apertura);
      } else if (apertura >= p.objetivo) {
        cerrar(p, apertura);
      } else if (minimo <= p.stop) {
        cerrar(p, p.stop);
      } else if (maximo >= p.objetivo) {
        cerrar(p, p.objetivo);
      } else if (p.sesiones >= Riesgo.sesionesRuptura) {
        cerrar(p, cierre);
      } else {
        p.stop = stopDeSeguimiento(
            entrada: p.entrada,
            stopInicial: p.stopInicial,
            stopActual: p.stop,
            cierre: cierre,
            usd: mercado == Mercado.eeuu);
        siguen.add(p);
      }
    }
    posiciones = siguen;

    // 2) Subidas fuertes de hoy: se compra al cierre
    final cand = <List<num>>[];
    for (var k = 0; k < nV; k++) {
      final cierre = ci[k][g];
      if (cierre.isNaN) continue;
      ultimoCierre[k] = cierre;
      final sv = senal[k][g];
      if (sv.isNaN) continue;
      if (posiciones.every((p) => p.valor != k)) cand.add([sv, k]);
    }
    if (cand.isNotEmpty && posiciones.length < maxOps) {
      cand.sort((a, b) => b[0].compareTo(a[0]));
      for (final c in cand.take(maxOps - posiciones.length)) {
        final k = c[1].toInt();
        final entrada = ci[k][g] * (1 + Riesgo.deslizamiento);
        final acciones =
            (math.min(importe, caja) / (entrada * (1 + Riesgo.comision))).floor();
        if (acciones <= 0) continue;
        final coste = acciones * entrada * (1 + Riesgo.comision);
        final stop = entrada - Riesgo.multiplicadorAtrStop * atr[k][g];
        if (stop <= 0) continue;
        caja -= coste;
        posiciones.add(_Pos(k, sobre200[k][g], entrada, stop,
            entrada + Riesgo.ratioOtrasCompras * (entrada - stop), coste, acciones));
      }
    }

    // 3) Valor de la cartera
    var valor = caja;
    for (final p in posiciones) {
      final u = ultimoCierre[p.valor];
      valor += p.acciones * (u.isNaN ? p.entrada : u);
    }
    valorFinal = valor;
    if (valor > maxValor) maxValor = valor;
    final caida = valor / maxValor - 1;
    if (caida < caidaMax) caidaMax = caida;
  }

  final anos = math.max(calendario.last.difference(calendario[gInicio]).inDays / 365.25, 0.1);
  final total = valorFinal / capitalInicial - 1;
  final cierreIni = indice.velas[gInicio].cierre, cierreFin = indice.velas[nG - 1].cierre;
  final indicePct = cierreIni > 0 ? cierreFin / cierreIni - 1 : 0.0;
  Map<String, dynamic> grupo(int i) => {
        'operaciones': ops[i],
        'aciertosPct': ops[i] == 0 ? 0.0 : aciertos[i] / ops[i] * 100,
        'mediaPct': ops[i] == 0 ? 0.0 : sumaPct[i] / ops[i],
      };
  final n = ops[0] + ops[1];
  return {
    'mercado': mercado == Mercado.eeuu ? 'eeuu' : 'espana',
    'indice': nombreDe(indiceDe(mercado)),
    'desde': calendario[gInicio].millisecondsSinceEpoch,
    'hasta': calendario.last.millisecondsSinceEpoch,
    'valores': nV,
    'operaciones': n,
    'aciertosPct': n == 0 ? 0.0 : (aciertos[0] + aciertos[1]) / n * 100,
    'mediaPct': n == 0 ? 0.0 : (sumaPct[0] + sumaPct[1]) / n,
    'factorBeneficio': sumaPer < 0 ? sumaGan / -sumaPer : null,
    'rentabilidadAnualPct': (math.pow(1 + total, 1 / anos) - 1) * 100,
    'caidaMaxPct': caidaMax * 100,
    'indiceAnualPct': (math.pow(1 + indicePct, 1 / anos) - 1) * 100,
    'sobreMedia200': grupo(1),
    'bajoMedia200': grupo(0),
    'erroresDatos': erroresDatos,
  };
}

/// Mide, señal a señal, cómo salen las operaciones según la forma de entrar al día
/// siguiente de la señal: en el precio previsto (orden limitada por debajo del cierre) o
/// al momento, cuando el valor no baja a ese precio y se va hacia arriba.
///
/// A diferencia del entrenamiento, aquí no hay capital, ni huecos en la cartera, ni
/// aprendizaje por el camino: cada señal se sigue por separado con las reglas iniciales.
/// Así se comparan las dos formas de entrar con miles de casos y sin que el orden de las
/// operaciones cambie el resultado.
///
/// [variantes] = lista de [mínimo, máximo, retraso] en ATR para la compra al momento.
Map<String, dynamic> medirEntradas(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final desde = DateTime((args['anioDesde'] as int?) ?? 2005);
  final importe = (args['importe'] as num?)?.toDouble() ?? 10000;
  final umbral = (args['umbral'] as num?)?.toDouble() ?? umbralInicial;
  final retroceso = (args['retroceso'] as num?)?.toDouble() ?? retrocesoInicial;
  // Con los pesos que se le pasen (los que tiene ahora el simulador) o con los iniciales
  final pesos = <String, double>{
    ...pesosIniciales,
    ...?(args['pesos'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toDouble())),
  };
  final variantes = [
    for (final v in ((args['variantes'] as List?) ??
        [
          [Riesgo.escapeMinAtr, Riesgo.escapeMaxAtr, Riesgo.escapeRetrasoAtr]
        ]))
      [for (final x in v as List) (x as num).toDouble()]
  ];
  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final usd = mercado == Mercado.eeuu;
  final almacen = Almacen(ruta);
  final indice = almacen.leerSerieCompleta(indiceDe(mercado));
  if (indice == null || indice.velas.length < 300) {
    return {'error': 'Falta el histórico del ${nombreDe(indiceDe(mercado))}.'};
  }
  final calendario = [for (final v in indice.velas) v.fecha];
  final nG = calendario.length;
  final indiceGlobal = <int, int>{
    for (var g = 0; g < nG; g++) calendario[g].millisecondsSinceEpoch: g
  };
  final indIndice = Indicadores.de(indice);
  final bajista = List<bool>.generate(nG,
      (g) => indIndice.mm200[g] != null && indice.velas[g].cierre < indIndice.mm200[g]!);
  var gInicio = 0;
  while (gInicio < nG && calendario[gInicio].isBefore(desde)) {
    gInicio++;
  }

  // [casos, aciertos, suma %, suma de cuadrados]
  List<double> cuenta() => [0, 0, 0, 0];
  void apuntar(List<double> c, double r) {
    c[0] += 1;
    if (r > 0) c[1] += 1;
    c[2] += r;
    c[3] += r * r;
  }

  Map<String, dynamic> resumen(List<double> c) {
    final n = c[0];
    final media = n == 0 ? 0.0 : c[2] / n;
    final varianza = n < 2 ? 0.0 : math.max(0.0, c[3] / n - media * media);
    return {
      'casos': n.toInt(),
      'aciertosPct': n == 0 ? 0.0 : c[1] / n * 100,
      'mediaPct': media,
      'errorPct': n < 2 ? 0.0 : math.sqrt(varianza / n), // error típico de la media
    };
  }

  final soloLimite = cuenta();
  final sinEntrar = cuenta(); // lo que hizo el valor en 5 sesiones cuando no se compró
  final porVariante = [
    for (final _ in variantes) {'limite': cuenta(), 'alMomento': cuenta(), 'todas': cuenta()}
  ];
  var senales = 0;

  for (final s in valoresDe(mercado).keys) {
    final serie = almacen.leerSerieCompleta(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final v = serie.velas;

    /// Resultado (%) de comprar en la sesión [i] a [entrada] con ese stop y ese objetivo.
    double? resultado(int i, double entrada, double stopInicial, double objetivoInicial) {
      var stop = stopInicial;
      var objetivo = objetivoInicial;
      var sesiones = 0;
      for (var x = i; x < v.length; x++) {
        final nueva = x == i;
        sesiones++;
        double? salida;
        if (!nueva && v[x].apertura <= stop) {
          salida = v[x].apertura;
        } else if (!nueva && v[x].apertura >= objetivo) {
          salida = v[x].apertura;
        } else if (v[x].minimo <= stop) {
          salida = stop;
        } else if (!nueva && v[x].maximo >= objetivo) {
          salida = objetivo;
        } else {
          final r = revisarAlCierre(
              entrada: entrada,
              stopInicial: stopInicial,
              stop: stop,
              objetivo: objetivo,
              cierre: v[x].cierre,
              sesiones: sesiones,
              plazo: Riesgo.sesionesMaximas,
              conRitmo: sigueConRitmo(serie, ind, x),
              usd: usd);
          if (r.vender) {
            salida = v[x].cierre;
          } else {
            stop = r.stop;
            objetivo = r.objetivo;
          }
        }
        if (salida != null) {
          if (Aprendizaje.resultadoSospechoso(entrada, salida)) return null;
          final venta = salida * (1 - Riesgo.deslizamiento) * (1 - Riesgo.comision);
          return (venta / (entrada * (1 + Riesgo.comision)) - 1) * 100;
        }
      }
      return null; // sigue abierta al acabar los datos
    }

    var libreDesde = 0; // una señal por valor cada 5 sesiones, para no contar la misma varias veces
    for (var i = 200; i < v.length - 1; i++) {
      if (i < libreDesde || v[i].fecha.isBefore(desde)) continue;
      final g = indiceGlobal[v[i].fecha.millisecondsSinceEpoch];
      if (g == null || g < gInicio) continue;
      final atr = ind.atr14[i];
      if (atr == null) continue;
      final c = condicionesEn(serie, ind, i,
          mercadoBajista: bajista[g], liquidezMin: liquidezMinimaPara(importe));
      if (c == null || puntuar(c, pesos) < umbral) continue;
      final cierre = v[i].cierre;
      final plan = planOrden(cierre, atr, retroceso, usd: usd);
      if (plan.entrada <= 0 || plan.stop <= 0) continue;
      senales++;
      libreDesde = i + 5;
      final hoy = v[i + 1];
      final tocaLimite = hoy.minimo <= plan.entrada;
      final rLimite = tocaLimite ? resultado(i + 1, plan.entrada, plan.stop, plan.objetivo) : null;
      if (rLimite != null) apuntar(soloLimite, rLimite);
      if (!tocaLimite && i + 5 < v.length) {
        apuntar(sinEntrar, (v[i + 5].cierre / cierre - 1) * 100);
      }
      for (var k = 0; k < variantes.length; k++) {
        final disparo = cierre + variantes[k][0] * atr, tope = cierre + variantes[k][1] * atr;
        var porLimite = tocaLimite;
        var alMomento = hoy.apertura <= tope && hoy.maximo >= disparo;
        if (porLimite && alMomento) {
          // Las dos cosas el mismo día: se toma la que queda más cerca de la apertura
          if (hoy.apertura >= disparo) {
            porLimite = false;
          } else if (hoy.apertura <= plan.entrada ||
              hoy.apertura - plan.entrada <= disparo - hoy.apertura) {
            alMomento = false;
          } else {
            porLimite = false;
          }
        }
        if (porLimite) {
          if (rLimite != null) {
            apuntar(porVariante[k]['limite']!, rLimite);
            apuntar(porVariante[k]['todas']!, rLimite);
          }
          continue;
        }
        if (!alMomento) continue;
        final visto =
            math.min(hoy.maximo, math.max(hoy.apertura, disparo) + variantes[k][2] * atr);
        final entrada = visto * (1 + Riesgo.deslizamiento);
        final stop = entrada - Riesgo.multiplicadorAtrStop * atr;
        if (stop <= 0) continue;
        final r = resultado(
            i + 1, entrada, stop, entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop));
        if (r == null) continue;
        apuntar(porVariante[k]['alMomento']!, r);
        apuntar(porVariante[k]['todas']!, r);
      }
    }
  }

  return {
    'mercado': mercado == Mercado.eeuu ? 'eeuu' : 'espana',
    'desde': desde.year,
    'senales': senales,
    'soloLimite': resumen(soloLimite),
    'sinEntrar5': resumen(sinEntrar),
    'variantes': [
      for (var k = 0; k < variantes.length; k++)
        {
          'min': variantes[k][0],
          'max': variantes[k][1],
          'retraso': variantes[k][2],
          'limite': resumen(porVariante[k]['limite']!),
          'alMomento': resumen(porVariante[k]['alMomento']!),
          'todas': resumen(porVariante[k]['todas']!),
        }
    ],
  };
}

/// Las formas de salir que se comparan en el repaso diario del histórico. La primera
/// es la que usa el simulador (y la referencia de las diferencias); 'antes' es la de las
/// versiones 0.7.6 y 0.7.7 (objetivo y plazo fijos); 'fijo' (sin mover el stop) y
/// 'pegado' (subiéndolo más) llevan el mismo objetivo y plazo que la primera.
const variantesDeStop = <Map<String, dynamic>>[
  {
    'nombre': 'ahora',
    'seguir': 'curva',
    'potencia': 1.0,
    'factor': Riesgo.stopAntes,
    'ritmo': Riesgo.stopRitmo,
    'paso': Riesgo.stopPaso,
    'desde2': Riesgo.stopDesde2,
    'ritmo2': Riesgo.stopRitmo2,
    ..._objetivoQueSube,
  },
  // Lo que hacía hasta la 0.7.7: mismo stop (sin acelerar), objetivo fijo y plazo fijo
  {
    'nombre': 'antes',
    'seguir': 'curva',
    'potencia': 1.0,
    'factor': Riesgo.stopAntes,
    'ritmo': Riesgo.stopRitmo,
    'paso': Riesgo.stopPaso,
  },
  {'nombre': 'fijo', 'seguir': 'cierre', 'distancia': 99.0, ..._objetivoQueSube},
  // Subiendo más el stop: tres cuartos de lo que sube el valor desde que gana 1R
  {
    'nombre': 'pegado',
    'seguir': 'curva',
    'potencia': 1.0,
    'factor': Riesgo.stopAntes,
    'ritmo': 0.75,
    'paso': Riesgo.stopPaso,
    ..._objetivoQueSube,
  },
];

/// El objetivo y el plazo de la 0.7.8, para las variantes de [medirSalidas]: el objetivo
/// sube mientras el valor sigue con buen ritmo y, cumplido el plazo, la operación sigue
/// mientras vaya ganando al cierre.
const _objetivoQueSube = <String, dynamic>{
  'fuerte': 'ritmo',
  'movil': true,
  'margenR': Riesgo.objetivoMargen,
  'objPaso': Riesgo.objetivoPaso,
  'prorroga': true,
  'sigue': 'ganando',
  'sesionesTope': Riesgo.sesionesTope,
};

/// Entornos de la bolsa por los que [medirSalidas] separa el resultado de las señales
/// (con la forma de salir de ahora): según el índice esté por encima o por debajo de
/// su media de 200 sesiones, y según esté más alto o más bajo que hace 20 sesiones.
const entornosDeBolsa = <String>[
  'sobre_media_200',
  'bajo_media_200',
  'subiendo_un_mes',
  'cayendo_un_mes',
  'bajo_media_200_y_cayendo',
];

/// Cómo acaba una operación con una forma de salir (para [medirSalidas]).
class _Salida {
  final double r; // resultado neto en %
  final int sesiones;
  final int tipo; // 0 = stop, 1 = objetivo, 2 = plazo
  final double devuelto; // lo que cae desde el mejor cierre hasta la venta, en %
  final int x; // vela de la venta
  const _Salida(this.r, this.sesiones, this.tipo, this.devuelto, this.x);
}

/// Lo que se va sumando de una forma de salir al medirla.
class _CuentaSalida {
  double n = 0, aciertos = 0, suma = 0, cuadrados = 0, sesiones = 0, devuelto = 0;
  final porTipo = <double>[0, 0, 0];
  double perdidas = 0, nPerdidas = 0, ganancias = 0, nGanancias = 0;
  double exceso = 0, nExceso = 0; // frente al índice en los mismos días
  double dif = 0, dif2 = 0, nDif = 0; // frente a la primera variante, operación a operación
  // Por mitades del periodo (antes y después del año de corte)
  final nMitad = <double>[0, 0], sumaMitad = <double>[0, 0], aciertosMitad = <double>[0, 0];
  final excesoMitad = <double>[0, 0], nExcesoMitad = <double>[0, 0];
}

/// Mide, señal a señal, cómo salen las operaciones según la forma de mover el stop
/// mientras el valor sube. Las entradas son las de siempre (en el precio previsto o al
/// momento); lo que cambia es la salida. Como [medirEntradas]: sin capital ni
/// aprendizaje por medio, con las reglas que se le pasen (o las iniciales).
///
/// Todo va en veces el riesgo inicial (R = precio de compra − stop inicial).
/// [variantes] = lista de mapas con:
///   'nombre'    texto para el informe
///   'seguir'    'no' (solo al precio de entrada cuando gana 1R, como hasta la 0.7.4),
///               'cierre' (sigue al cierre más alto), 'maximo' (sigue al máximo más alto),
///               'escalones' (sube un escalón cada vez que gana medio riesgo más) o
///               'curva' (ver [nivelDeStop]: sube poco a poco hasta que gana 1R y desde
///               ahí sigue al cierre)
///   'distancia' a cuánto queda el stop del mejor cierre
///   'desde'     ganancia al cierre a partir de la cual empieza a seguirlo ('cierre')
///   'potencia'  y 'factor': la forma de la subida antes de ganar 1R ('curva')
///   'ritmo'     cuánto sube el stop por cada 1 que sube el cierre desde que gana 1R
///   'paso'      el stop se mueve en escalones de este tamaño ('curva')
///   'dias'      sesiones cerradas en ganancia a partir de las cuales el stop sube a
///               'nivelDias' (R respecto a la compra, o 'minimo' = el mínimo desde la
///               compra); 'diasSeguidos' = true si tienen que ser seguidas
///   'minimoDe'  estando en ganancia, el stop sube al mínimo de las últimas N sesiones
///   'holgura'   lo más cerca del cierre que pueden dejarlo esas dos reglas (0,25)
///   'objetivo'  true = se vende al llegar al objetivo; false = se deja correr
///   'objetivoR' a cuántos R se pone el objetivo (por defecto, el de siempre)
///   'sesiones'  plazo máximo
///   'estrechar' true = la distancia se acorta según gana (1R → 0,75R → 0,5R)
///   'ritmo2'    y 'desde2': desde que gana 'desde2' R el stop sube a 'ritmo2' ('curva')
///   'fuerte'    cómo se decide, al cierre de cada sesión, si el valor «sigue fuerte»:
///               'siempre'; 'ritmo' (cierra sobre su media de 14 y esa media sube);
///               'maximos' (ha marcado su mejor cierre en las 5 últimas sesiones);
///               'senal' (hoy volvería a tener señal de compra); 'puntos' (su
///               puntuación es al menos 'puntosMin'); 'ganando' (cierra por encima de
///               la compra) o 'protegida' (el stop ya está en la compra o más arriba)
///   'movil'     true = mientras sigue fuerte el objetivo sube con el valor: queda al
///               menos a 'margenR' R por encima del cierre (con 'objPaso', en
///               escalones de ese tamaño)
///   'prorroga'  true = al acabar el plazo no se vende mientras cumpla el criterio
///               'sigue' (por defecto, el de 'fuerte'), como mucho hasta
///               'sesionesTope' sesiones
///   'flojoDistancia' si deja de estar fuerte ganando al menos 'flojoDesde' R, el stop
///               sube hasta quedar a esa distancia (en R) del cierre
///
/// Con 'detalle' = true en los argumentos devuelve además cada señal ('senales'), para
/// estudiarlas fuera.
///
/// De cada variante devuelve, además del resultado medio y los aciertos: la pérdida
/// media de las que pierden y la ganancia media de las que ganan, el resultado frente
/// al índice en los mismos días ('excesoPct'), la diferencia con la primera variante
/// operación a operación ('difPct' ± 'difErrorPct') y el resultado en cada mitad del
/// periodo ('mitades', antes y después de 'corte').
Map<String, dynamic> medirSalidas(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final desde = DateTime((args['anioDesde'] as int?) ?? 2005);
  final corte = DateTime((args['corte'] as int?) ?? 2016);
  final importe = (args['importe'] as num?)?.toDouble() ?? 10000;
  final umbral = (args['umbral'] as num?)?.toDouble() ?? umbralInicial;
  final retroceso = (args['retroceso'] as num?)?.toDouble() ?? retrocesoInicial;
  // Con los pesos que se le pasen (los que tiene ahora el simulador) o con los iniciales
  final pesos = <String, double>{
    ...pesosIniciales,
    ...?(args['pesos'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toDouble())),
  };
  final variantes = [
    for (final v in ((args['variantes'] as List?) ?? variantesDeStop))
      Map<String, dynamic>.from(v as Map)
  ];
  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final usd = mercado == Mercado.eeuu;
  final almacen = Almacen(ruta);
  final indice = almacen.leerSerieCompleta(indiceDe(mercado));
  if (indice == null || indice.velas.length < 300) {
    return {'error': 'Falta el histórico del ${nombreDe(indiceDe(mercado))}.'};
  }
  final indIndice = Indicadores.de(indice);
  final bajistaEn = <int, bool>{
    for (var g = 0; g < indice.velas.length; g++)
      indice.velas[g].fecha.millisecondsSinceEpoch:
          indIndice.mm200[g] != null && indice.velas[g].cierre < indIndice.mm200[g]!
  };
  final cierreIndice = <int, double>{
    for (final x in indice.velas) x.fecha.millisecondsSinceEpoch: x.cierre
  };
  // ¿El índice está por debajo de donde estaba hace 20 sesiones (un mes)?
  final cayendoEn = <int, bool>{
    for (var g = 20; g < indice.velas.length; g++)
      indice.velas[g].fecha.millisecondsSinceEpoch:
          indice.velas[g].cierre < indice.velas[g - 20].cierre
  };

  final conDetalle = args['detalle'] == true;
  final detalle = <Map<String, dynamic>>[];
  int dia(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
  final cuentas = [for (final _ in variantes) _CuentaSalida()];
  // La forma de salir de ahora (la primera), según cómo estaba la bolsa al dar la señal
  final porEntorno = [for (final _ in entornosDeBolsa) _CuentaSalida()];
  var senales = 0;

  for (final s in valoresDe(mercado).keys) {
    final serie = almacen.leerSerieCompleta(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final v = serie.velas;
    // Puntuación del valor al cierre de cada sesión (solo se calcula si hace falta)
    final puntosDe = <int, double?>{};
    double? puntosEn(int x) => puntosDe.putIfAbsent(x, () {
          final cond = condicionesEn(serie, ind, x,
              mercadoBajista: bajistaEn[v[x].fecha.millisecondsSinceEpoch] ?? false,
              liquidezMin: liquidezMinimaPara(importe));
          return cond == null ? null : puntuar(cond, pesos);
        });

    _Salida? seguir(int k, int i, double entrada, double stopInicial, double objetivoBase) {
      final va = variantes[k];
      final modo = (va['seguir'] as String?) ?? 'no';
      final distancia = (va['distancia'] as num?)?.toDouble() ?? 1.0;
      final desdeR = (va['desde'] as num?)?.toDouble() ?? 0.0;
      final potencia = (va['potencia'] as num?)?.toDouble() ?? 0.0;
      final factor = (va['factor'] as num?)?.toDouble() ?? 1.0;
      final ritmo = (va['ritmo'] as num?)?.toDouble() ?? 1.0;
      final paso = (va['paso'] as num?)?.toDouble() ?? 0.0;
      final dias = (va['dias'] as num?)?.toInt() ?? 0;
      final diasSeguidos = va['diasSeguidos'] == true;
      final alMinimo = va['nivelDias'] == 'minimo';
      final nivelDias = alMinimo ? 0.0 : ((va['nivelDias'] as num?)?.toDouble() ?? 0.0);
      final minimoDe = (va['minimoDe'] as num?)?.toInt() ?? 0;
      final holgura = (va['holgura'] as num?)?.toDouble() ?? 0.25;
      final conObjetivo = va['objetivo'] != false;
      final objetivoR = (va['objetivoR'] as num?)?.toDouble();
      var objetivo =
          objetivoR == null ? objetivoBase : entrada + objetivoR * (entrada - stopInicial);
      final plazo = (va['sesiones'] as num?)?.toInt() ?? Riesgo.sesionesMaximas;
      final estrechar = va['estrechar'] == true;
      final desde2 = (va['desde2'] as num?)?.toDouble() ?? 2.0;
      final ritmo2 = (va['ritmo2'] as num?)?.toDouble();
      final fuerte = va['fuerte'] as String?;
      final movil = va['movil'] == true;
      final margenR = (va['margenR'] as num?)?.toDouble() ?? 2.0;
      final puntosMin = (va['puntosMin'] as num?)?.toDouble() ?? umbral;
      final objPaso = (va['objPaso'] as num?)?.toDouble() ?? 0.0;
      final prorroga = va['prorroga'] == true;
      final sigue = (va['sigue'] as String?) ?? fuerte;
      final tope = (va['sesionesTope'] as num?)?.toInt() ?? 120;
      final flojo = (va['flojoDistancia'] as num?)?.toDouble();
      final flojoDesde = (va['flojoDesde'] as num?)?.toDouble() ?? 1.0;
      final riesgo = entrada - stopInicial;
      var stop = stopInicial;
      // ¿Cumple el criterio al cierre de la sesión x? (solo con lo que se sabe ese día);
      // [xDelMejor] = la sesión de su mejor cierre desde la compra
      bool cumple(String? criterio, int x, int xDelMejor) {
        switch (criterio) {
          case 'siempre':
            return true;
          case 'ritmo':
            return sigueConRitmo(serie, ind, x);
          case 'maximos':
            return x - xDelMejor < 5;
          case 'senal':
            return (puntosEn(x) ?? -99.0) >= umbral;
          case 'puntos':
            return (puntosEn(x) ?? -99.0) >= puntosMin;
          case 'ganando':
            return v[x].cierre > entrada;
          case 'protegida':
            return stop >= entrada - 1e-9;
          default:
            return false;
        }
      }

      var sesiones = 0;
      var mejorCierre = entrada;
      var xMejor = i;
      var ganando = 0, seguidas = 0;
      var minimoDesde = entrada;
      for (var x = i; x < v.length; x++) {
        final nueva = x == i;
        sesiones++;
        double? salida;
        var tipo = 0;
        if (!nueva && v[x].apertura <= stop) {
          salida = v[x].apertura;
        } else if (!nueva && conObjetivo && v[x].apertura >= objetivo) {
          salida = v[x].apertura;
          tipo = 1;
        } else if (v[x].minimo <= stop) {
          salida = stop;
        } else if (!nueva && conObjetivo && v[x].maximo >= objetivo) {
          salida = objetivo;
          tipo = 1;
        } else {
          final cierre = v[x].cierre;
          // ¿Sigue fuerte al cierre de hoy? ¿Y cumple lo que se pide para seguir pasado
          // el plazo?
          final xm = cierre > mejorCierre ? x : xMejor;
          final fuerteHoy = fuerte != null && cumple(fuerte, x, xm);
          final sigueHoy = sigue == fuerte ? fuerteHoy : cumple(sigue, x, xm);
          if (sesiones >= plazo && !(prorroga && sigueHoy && sesiones < tope)) {
            salida = cierre;
            tipo = 2;
          } else {
            // Mientras sigue fuerte, el objetivo se aleja con el precio
            if (movil && fuerteHoy) {
              final nuevoObjetivo = nivelDeObjetivo(
                  entrada: entrada,
                  stopInicial: stopInicial,
                  cierre: cierre,
                  margen: margenR,
                  paso: objPaso);
              if (nuevoObjetivo > objetivo) objetivo = nuevoObjetivo;
            }
            // Al cierre de la sesión se revisa el stop: nunca baja
            if (cierre > mejorCierre) {
              mejorCierre = cierre;
              xMejor = x;
            }
            if (cierre > entrada) {
              ganando++;
              seguidas++;
            } else {
              seguidas = 0;
            }
            if (v[x].minimo < minimoDesde) minimoDesde = v[x].minimo;
            var d = distancia;
            if (estrechar) {
              final gana = (mejorCierre - entrada) / riesgo;
              d = gana >= 1.5 ? 0.5 : (gana >= 1.0 ? 0.75 : 1.0);
            }
            double nuevo = stop;
            if (modo == 'cierre') {
              if (mejorCierre - entrada >= desdeR * riesgo) nuevo = mejorCierre - d * riesgo;
            } else if (modo == 'curva') {
              nuevo = nivelDeStop(
                  entrada: entrada,
                  stopInicial: stopInicial,
                  mejorCierre: mejorCierre,
                  potencia: potencia,
                  factor: factor,
                  distancia: d,
                  ritmo: ritmo,
                  paso: paso,
                  desde2: desde2,
                  ritmo2: ritmo2);
            } else if (modo == 'maximo') {
              nuevo = (nueva ? cierre : v[x].maximo) - d * riesgo;
            } else if (modo == 'escalones') {
              // Cada medio riesgo ganado al cierre, el stop sube otro medio
              final escalones = ((mejorCierre - entrada) / (0.5 * riesgo)).floor();
              if (escalones >= 2) nuevo = entrada + (escalones - 2) * 0.5 * riesgo;
            } else if (cierre >= entrada + riesgo && stop < entrada) {
              nuevo = entrada;
            }
            // Lleva varias sesiones en ganancia: el stop sube a un nivel fijo o al mínimo
            // que ha marcado desde la compra (sin acercarlo demasiado al cierre)
            if (dias > 0 && cierre > entrada && (diasSeguidos ? seguidas : ganando) >= dias) {
              final nivel = math.min(alMinimo ? minimoDesde : entrada + nivelDias * riesgo,
                  cierre - holgura * riesgo);
              if (nivel > nuevo) nuevo = nivel;
            }
            // Estando en ganancia, el stop sube al mínimo de las últimas sesiones
            if (minimoDe > 0 && cierre > entrada) {
              var minimo = v[x].minimo;
              for (var y = math.max(i, x - minimoDe + 1); y < x; y++) {
                if (v[y].minimo < minimo) minimo = v[y].minimo;
              }
              final nivel = math.min(minimo, cierre - holgura * riesgo);
              if (nivel > nuevo) nuevo = nivel;
            }
            // Ya no se le ve fuerza y la operación gana: el stop se acerca al cierre
            if (flojo != null &&
                fuerte != null &&
                !fuerteHoy &&
                cierre >= entrada + flojoDesde * riesgo) {
              final nivel = cierre - flojo * riesgo;
              if (nivel > nuevo) nuevo = nivel;
            }
            if (nuevo > stop) stop = nuevo;
          }
        }
        if (salida != null) {
          if (Aprendizaje.resultadoSospechoso(entrada, salida)) return null;
          final venta = salida * (1 - Riesgo.deslizamiento) * (1 - Riesgo.comision);
          final r = (venta / (entrada * (1 + Riesgo.comision)) - 1) * 100;
          return _Salida(r, sesiones, tipo, (mejorCierre - salida) / entrada * 100, x);
        }
      }
      return null;
    }

    var libreDesde = 0;
    for (var i = 200; i < v.length - 1; i++) {
      if (i < libreDesde || v[i].fecha.isBefore(desde)) continue;
      final bajista = bajistaEn[v[i].fecha.millisecondsSinceEpoch];
      if (bajista == null) continue;
      final atr = ind.atr14[i];
      if (atr == null) continue;
      final c = condicionesEn(serie, ind, i,
          mercadoBajista: bajista, liquidezMin: liquidezMinimaPara(importe));
      if (c == null || puntuar(c, pesos) < umbral) continue;
      final cierre = v[i].cierre;
      final plan = planOrden(cierre, atr, retroceso, usd: usd);
      if (plan.entrada <= 0 || plan.stop <= 0) continue;
      libreDesde = i + 5;
      // La entrada, como la hace el simulador: en el precio previsto o al momento
      final hoy = v[i + 1];
      final disparo = cierre + Riesgo.escapeMinAtr * atr, tope = cierre + Riesgo.escapeMaxAtr * atr;
      var porLimite = hoy.minimo <= plan.entrada;
      var alMomento = hoy.apertura <= tope && hoy.maximo >= disparo;
      if (porLimite && alMomento) {
        if (hoy.apertura >= disparo) {
          porLimite = false;
        } else if (hoy.apertura <= plan.entrada ||
            hoy.apertura - plan.entrada <= disparo - hoy.apertura) {
          alMomento = false;
        } else {
          porLimite = false;
        }
      }
      double entrada, stop, objetivo;
      if (porLimite) {
        entrada = plan.entrada;
        stop = plan.stop;
        objetivo = plan.objetivo;
      } else if (alMomento) {
        final visto = math.min(
            hoy.maximo, math.max(hoy.apertura, disparo) + Riesgo.escapeRetrasoAtr * atr);
        entrada = visto * (1 + Riesgo.deslizamiento);
        stop = entrada - Riesgo.multiplicadorAtrStop * atr;
        objetivo = entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop);
        if (stop <= 0) continue;
      } else {
        continue;
      }
      senales++;
      final mitad = hoy.fecha.isBefore(corte) ? 0 : 1;
      final indiceAlEntrar = cierreIndice[v[i].fecha.millisecondsSinceEpoch];
      _Salida? primera;
      for (var k = 0; k < variantes.length; k++) {
        final sal = seguir(k, i + 1, entrada, stop, objetivo);
        if (k == 0) primera = sal;
        if (sal == null) continue;
        final cu = cuentas[k];
        final r = sal.r;
        cu.n += 1;
        cu.suma += r;
        cu.cuadrados += r * r;
        cu.sesiones += sal.sesiones;
        cu.devuelto += sal.devuelto;
        cu.porTipo[sal.tipo] += 1;
        cu.nMitad[mitad] += 1;
        cu.sumaMitad[mitad] += r;
        if (r > 0) {
          cu.aciertos += 1;
          cu.aciertosMitad[mitad] += 1;
          cu.ganancias += r;
          cu.nGanancias += 1;
        } else {
          cu.perdidas += r;
          cu.nPerdidas += 1;
        }
        final indiceAlSalir = cierreIndice[v[sal.x].fecha.millisecondsSinceEpoch];
        if (indiceAlEntrar != null && indiceAlSalir != null && indiceAlEntrar > 0) {
          final e = r - (indiceAlSalir / indiceAlEntrar - 1) * 100;
          cu.exceso += e;
          cu.nExceso += 1;
          cu.excesoMitad[mitad] += e;
          cu.nExcesoMitad[mitad] += 1;
        }
        if (primera != null) {
          final dif = r - primera.r;
          cu.dif += dif;
          cu.dif2 += dif * dif;
          cu.nDif += 1;
        }
        if (k == 0 && conDetalle) {
          detalle.add({
            's': s,
            'senal': dia(v[i].fecha),
            'compra': dia(hoy.fecha),
            'forma': porLimite ? 'L' : 'M',
            'entrada': entrada,
            'stop': stop,
            'objetivo': objetivo,
            'atr': atr,
            'puntos': puntuar(c, pesos),
            'r': r,
            'sesiones': sal.sesiones,
            'tipo': sal.tipo,
          });
        }
        if (k == 0) {
          // Lo mismo, apuntado según el entorno de la bolsa el día de la señal
          final cayendo = cayendoEn[v[i].fecha.millisecondsSinceEpoch] ?? false;
          for (final e in [bajista ? 1 : 0, cayendo ? 3 : 2, bajista && cayendo ? 4 : -1]) {
            if (e < 0) continue;
            final ce = porEntorno[e];
            ce.n += 1;
            ce.suma += r;
            ce.cuadrados += r * r;
            ce.nMitad[mitad] += 1;
            ce.sumaMitad[mitad] += r;
            if (r > 0) {
              ce.aciertos += 1;
              ce.aciertosMitad[mitad] += 1;
            }
          }
        }
      }
    }
  }

  double entre(double a, double b) => b == 0 ? 0.0 : a / b;

  Map<String, dynamic> entorno(int e) {
    final c = porEntorno[e];
    final media = entre(c.suma, c.n);
    final varianza = c.n < 2 ? 0.0 : math.max(0.0, c.cuadrados / c.n - media * media);
    return {
      'nombre': entornosDeBolsa[e],
      'casos': c.n.toInt(),
      'mediaPct': media,
      'errorPct': c.n < 2 ? 0.0 : math.sqrt(varianza / c.n),
      'aciertosPct': entre(c.aciertos, c.n) * 100,
      'mitades': [
        for (var m = 0; m < 2; m++)
          {
            'casos': c.nMitad[m].toInt(),
            'mediaPct': entre(c.sumaMitad[m], c.nMitad[m]),
            'aciertosPct': entre(c.aciertosMitad[m], c.nMitad[m]) * 100,
          }
      ],
    };
  }

  Map<String, dynamic> resumen(int k) {
    final c = cuentas[k];
    final n = c.n;
    final media = entre(c.suma, n);
    final varianza = n < 2 ? 0.0 : math.max(0.0, c.cuadrados / n - media * media);
    final dif = entre(c.dif, c.nDif);
    final varDif = c.nDif < 2 ? 0.0 : math.max(0.0, c.dif2 / c.nDif - dif * dif);
    return {
      'nombre': variantes[k]['nombre'],
      'casos': n.toInt(),
      'aciertosPct': entre(c.aciertos, n) * 100,
      'mediaPct': media,
      'errorPct': n < 2 ? 0.0 : math.sqrt(varianza / n),
      'sesiones': entre(c.sesiones, n),
      'porSesionPct': entre(c.suma, c.sesiones),
      'porStopPct': entre(c.porTipo[0], n) * 100,
      'porObjetivoPct': entre(c.porTipo[1], n) * 100,
      'porPlazoPct': entre(c.porTipo[2], n) * 100,
      'devueltoPct': entre(c.devuelto, n),
      'perdidaMediaPct': entre(c.perdidas, c.nPerdidas),
      'gananciaMediaPct': entre(c.ganancias, c.nGanancias),
      'excesoPct': entre(c.exceso, c.nExceso),
      'difPct': dif,
      'difErrorPct': c.nDif < 2 ? 0.0 : math.sqrt(varDif / c.nDif),
      'mitades': [
        for (var m = 0; m < 2; m++)
          {
            'casos': c.nMitad[m].toInt(),
            'mediaPct': entre(c.sumaMitad[m], c.nMitad[m]),
            'aciertosPct': entre(c.aciertosMitad[m], c.nMitad[m]) * 100,
            'excesoPct': entre(c.excesoMitad[m], c.nExcesoMitad[m]),
          }
      ],
    };
  }

  return {
    'mercado': usd ? 'eeuu' : 'espana',
    'desde': desde.year,
    'corte': corte.year,
    'operaciones': senales,
    'variantes': [for (var k = 0; k < variantes.length; k++) resumen(k)],
    'entornos': [for (var e = 0; e < entornosDeBolsa.length; e++) entorno(e)],
    if (conDetalle) 'senales': detalle,
  };
}

/// ¿Las señales de compra ven venir las subidas fuertes? Recorre todas las sesiones de
/// todos los valores desde [anioDesde] y cuenta, de las subidas fuertes del día
/// siguiente (3 % o más), cuántas tenían señal la víspera; lo mismo con las caídas
/// fuertes, y cada cuánto se da señal. Si las señales no distinguen, los tres
/// porcentajes salen parecidos.
Map<String, dynamic> medirCaptura(Map<String, dynamic> args) {
  final ruta = args['ruta'] as String;
  final desde = DateTime((args['anioDesde'] as int?) ?? 2005);
  final importe = (args['importe'] as num?)?.toDouble() ?? 10000;
  final umbral = (args['umbral'] as num?)?.toDouble() ?? umbralInicial;
  final pesos = <String, double>{
    ...pesosIniciales,
    ...?(args['pesos'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toDouble())),
  };
  final mercado = args['mercado'] == 'eeuu' ? Mercado.eeuu : Mercado.espana;
  final almacen = Almacen(ruta);
  final indice = almacen.leerSerieCompleta(indiceDe(mercado));
  if (indice == null || indice.velas.length < 300) {
    return {'error': 'Falta el histórico del ${nombreDe(indiceDe(mercado))}.'};
  }
  final indIndice = Indicadores.de(indice);
  final bajistaEn = <int, bool>{
    for (var g = 0; g < indice.velas.length; g++)
      indice.velas[g].fecha.millisecondsSinceEpoch:
          indIndice.mm200[g] != null && indice.velas[g].cierre < indIndice.mm200[g]!
  };
  final liquidezMin = liquidezMinimaPara(importe);

  double dias = 0, senales = 0;
  double subidas = 0, subidasConSenal = 0, subidasSinAnalisis = 0;
  double caidas = 0, caidasConSenal = 0, caidasSinAnalisis = 0;
  double sumaMov = 0, sumaMovSenal = 0;
  // Por motivo principal de descarte: [días, subidas fuertes, caídas fuertes, suma del
  // movimiento del día siguiente]
  final porMotivo = <String, List<double>>{};
  for (final s in valoresDe(mercado).keys) {
    final serie = almacen.leerSerieCompleta(s);
    if (serie == null || serie.velas.length < 260) continue;
    final ind = Indicadores.de(serie);
    final v = serie.velas;
    for (var i = 200; i < v.length - 1; i++) {
      if (v[i].fecha.isBefore(desde) || v[i].cierre <= 0) continue;
      final bajista = bajistaEn[v[i].fecha.millisecondsSinceEpoch];
      if (bajista == null) continue;
      final mov = (v[i + 1].cierre / v[i].cierre - 1) * 100;
      if (mov.abs() > 60) continue; // un salto así suele ser un error en los datos
      final sube = mov >= subidaFuerte, cae = mov <= -subidaFuerte;
      final c = condicionesEn(serie, ind, i, mercadoBajista: bajista, liquidezMin: liquidezMin);
      if (c == null) {
        if (sube) subidasSinAnalisis += 1;
        if (cae) caidasSinAnalisis += 1;
        continue;
      }
      dias += 1;
      sumaMov += mov;
      final senal = puntuar(c, pesos) >= umbral;
      if (senal) {
        senales += 1;
        sumaMovSenal += mov;
      } else {
        final motivo = motivoPrincipal(c, pesos)?.condicion ?? 'otros';
        final t = porMotivo[motivo] ??= [0, 0, 0, 0];
        t[0] += 1;
        if (sube) t[1] += 1;
        if (cae) t[2] += 1;
        t[3] += mov;
      }
      if (sube) {
        subidas += 1;
        if (senal) subidasConSenal += 1;
      } else if (cae) {
        caidas += 1;
        if (senal) caidasConSenal += 1;
      }
    }
  }
  double pct(double a, double b) => b == 0 ? 0.0 : a / b * 100;
  return {
    'mercado': mercado == Mercado.eeuu ? 'eeuu' : 'espana',
    'desde': desde.year,
    'dias': dias.toInt(),
    'senales': senales.toInt(),
    'senalPct': pct(senales, dias),
    'subidas': subidas.toInt(),
    'subidasConSenalPct': pct(subidasConSenal, subidas),
    'caidas': caidas.toInt(),
    'caidasConSenalPct': pct(caidasConSenal, caidas),
    'subidasSinAnalisis': subidasSinAnalisis.toInt(),
    'caidasSinAnalisis': caidasSinAnalisis.toInt(),
    // Y al revés: tras una señal, cuántas veces sube o cae con fuerza al día siguiente
    'trasSenalSubePct': pct(subidasConSenal, senales),
    'trasSenalCaePct': pct(caidasConSenal, senales),
    'cualquierDiaSubePct': pct(subidas, dias),
    'cualquierDiaCaePct': pct(caidas, dias),
    // Movimiento medio del día siguiente (%), con señal y un día cualquiera
    'mediaTrasSenalPct': senales == 0 ? 0.0 : sumaMovSenal / senales,
    'mediaCualquierDiaPct': dias == 0 ? 0.0 : sumaMov / dias,
    // Lo que pasó al día siguiente con lo descartado, según el motivo que más pesó
    'motivos': {
      for (final e in porMotivo.entries)
        e.key: {
          'dias': e.value[0].toInt(),
          'subePct': pct(e.value[1], e.value[0]),
          'caePct': pct(e.value[2], e.value[0]),
          'mediaPct': e.value[0] == 0 ? 0.0 : e.value[3] / e.value[0],
        }
    },
  };
}
