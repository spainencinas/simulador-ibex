/// Motor del simulador en tiempo real.
///
/// Cada vez que se ejecuta (al abrir la app, al pulsar actualizar o cada
/// 30 minutos en segundo plano):
/// 1. Descarga los precios nuevos.
/// 2. Ejecuta a la apertura las compras previstas.
/// 3. Vigila las operaciones abiertas: stop loss, objetivo, tiempo máximo.
/// 4. Tras el cierre, analiza todo el mercado (técnico + noticias + dividendos)
///    y prepara las compras de la próxima sesión.
/// 5. Aprende de cada operación cerrada.
library;

import 'dart:math' as math;

import '../analisis/dividendos.dart';
import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../analisis/noticias.dart';
import '../datos/almacen.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import '../datos/yahoo.dart';
import 'aprendizaje.dart';
import 'modelos.dart';

typedef Progreso = void Function(String mensaje);

class Motor {
  final Almacen al;
  Motor(this.al);

  Cartera cargarCartera() {
    final j = al.leerJson('cartera');
    return j == null ? Cartera() : Cartera.fromJson(j);
  }

  void guardarCartera(Cartera c) => al.guardarJson('cartera', c.toJson());

  // -------------------------------------------------------------------------
  // Datos
  // -------------------------------------------------------------------------
  Future<int> actualizarDatos({Progreso? progreso}) async {
    final simbolos = [simboloIndice, ...valoresOperables.keys];
    var errores = 0;
    for (var i = 0; i < simbolos.length; i++) {
      final s = simbolos[i];
      progreso?.call('Descargando ${nombreDe(s)} (${i + 1}/${simbolos.length})');
      final previa = al.leerSerie(s);
      final completa = previa == null ||
          previa.ultimaDescargaCompleta == null ||
          DateTime.now().difference(previa.ultimaDescargaCompleta!).inDays >= 7;
      try {
        final nueva = await descargarSerie(s, completo: completa);
        final Serie serie;
        if (previa == null || completa) {
          serie = nueva;
        } else {
          previa.fusionar(nueva);
          serie = previa;
        }
        if (serie.velas.isNotEmpty) al.guardarSerie(serie);
      } catch (_) {
        errores++;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return errores;
  }

  // -------------------------------------------------------------------------
  // Ciclo completo
  // -------------------------------------------------------------------------
  Future<List<Aviso>> ciclo({Progreso? progreso, bool descargar = true}) async {
    if (!al.cogerBloqueo()) return [];
    try {
      if (descargar) await actualizarDatos(progreso: progreso);
      progreso?.call('Analizando el mercado...');
      final c = cargarCartera();
      final nuevos = <Aviso>[];
      final ahora = DateTime.now();
      final series = <String, Serie>{};
      for (final s in [simboloIndice, ...valoresOperables.keys]) {
        final serie = al.leerSerie(s);
        if (serie != null && serie.velas.isNotEmpty) series[s] = serie;
      }
      if (series.isEmpty) return [];

      _ejecutarOrdenes(c, series, ahora, nuevos);
      _gestionarPosiciones(c, series, ahora, nuevos);
      await _generarSenales(c, series, ahora, nuevos, progreso);
      _registrarEvolucion(c, ahora);
      c.ultimaActualizacion = ahora;
      guardarCartera(c);
      return nuevos;
    } finally {
      al.soltarBloqueo();
    }
  }

  void _avisar(Cartera c, List<Aviso> nuevos, String tipo, String titulo, String texto) {
    c.avisar(tipo, titulo, texto);
    nuevos.add(c.avisos.first);
  }

  // -------------------------------------------------------------------------
  // 1) Compras previstas -> se ejecutan a la apertura
  // -------------------------------------------------------------------------
  void _ejecutarOrdenes(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos) {
    final quedan = <Orden>[];
    for (final o in c.ordenes) {
      final s = series[o.simbolo];
      Vela? vela;
      if (s != null) {
        for (final v in s.velas) {
          if (v.fecha.isAfter(o.fechaSenal)) {
            vela = v;
            break;
          }
        }
      }
      if (vela == null) {
        if (ahora.difference(o.fechaSenal).inDays <= 5) quedan.add(o);
        continue;
      }
      final entrada = vela.apertura * (1 + Riesgo.deslizamiento);
      final disponible = math.min(c.importePorOperacion, c.caja);
      final acciones = (disponible / (entrada * (1 + Riesgo.comision))).floor();
      if (acciones <= 0) {
        _avisar(c, nuevos, 'info', 'No compro ${o.empresa}',
            'No queda liquidez suficiente en la cartera simulada.');
        continue;
      }
      final coste = acciones * entrada * (1 + Riesgo.comision);
      c.caja -= coste;
      final plan = planDesde(entrada, o.atr);
      c.posiciones.add(Posicion(
        simbolo: o.simbolo,
        empresa: o.empresa,
        fechaSenal: o.fechaSenal,
        fechaEntrada: vela.fecha,
        entrada: entrada,
        stopInicial: plan.stop,
        objetivo: plan.objetivo,
        coste: coste,
        puntuacion: o.puntuacion,
        acciones: acciones,
        condiciones: o.condiciones,
        motivos: o.motivos,
        stop: plan.stop,
        ultimoPrecio: vela.cierre,
      ));
      _avisar(
          c,
          nuevos,
          'compra',
          'Comprado: ${o.empresa}',
          'He comprado $acciones acciones a ${fmtPrecio(entrada)} '
              '(${euros(coste)} en total). '
              'Stop loss en ${fmtPrecio(plan.stop)} y objetivo de venta en ${fmtPrecio(plan.objetivo)}.');
    }
    c.ordenes = quedan;
  }

  // -------------------------------------------------------------------------
  // 2) Vigilar operaciones abiertas
  // -------------------------------------------------------------------------
  void _gestionarPosiciones(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos) {
    final siguen = <Posicion>[];
    for (final p in c.posiciones) {
      final s = series[p.simbolo];
      if (s == null) {
        siguen.add(p);
        continue;
      }
      var cerrada = false;
      for (final v in s.velas) {
        if (v.fecha.isBefore(p.fechaEntrada)) continue;
        if (p.ultimaRevisada != null && !v.fecha.isAfter(p.ultimaRevisada!)) continue;
        final nueva = v.fecha == p.fechaEntrada;
        final completa = velaCompleta(v.fecha, ahora);
        p.ultimoPrecio = v.cierre;

        String? motivo;
        double precio = 0;
        if (!nueva && v.apertura <= p.stop) {
          motivo = 'hueco bajo el stop';
          precio = v.apertura;
        } else if (!nueva && v.apertura >= p.objetivo) {
          motivo = 'hueco sobre el objetivo';
          precio = v.apertura;
        } else if (v.minimo <= p.stop) {
          motivo = p.stop >= p.entrada ? 'stop en precio de entrada' : 'stop loss';
          precio = p.stop;
        } else if (v.maximo >= p.objetivo) {
          motivo = 'objetivo alcanzado';
          precio = p.objetivo;
        } else if (completa) {
          p.sesiones++;
          p.ultimaRevisada = v.fecha;
          if (p.sesiones >= Riesgo.sesionesMaximas) {
            motivo = 'tiempo máximo';
            precio = v.cierre;
          } else {
            final riesgo = p.entrada - p.stopInicial;
            if (v.cierre >= p.entrada + riesgo && p.stop < p.entrada) {
              p.stop = p.entrada;
              _avisar(c, nuevos, 'info', 'Subo el stop de ${p.empresa}',
                  'Ya gana más de lo que arriesgaba. Muevo el stop loss al precio de entrada '
                      '(${fmtPrecio(p.entrada)}): esta operación ya no puede perder.');
            }
          }
        }
        if (motivo != null) {
          _cerrar(c, p, precio, v.fecha, motivo, series, nuevos);
          cerrada = true;
          break;
        }
      }
      if (!cerrada) siguen.add(p);
    }
    c.posiciones = siguen;
  }

  void _cerrar(Cartera c, Posicion p, double precio, DateTime fecha, String motivo,
      Map<String, Serie> series, List<Aviso> nuevos) {
    final venta = precio * (1 - Riesgo.deslizamiento);
    final ingreso = p.acciones * venta * (1 - Riesgo.comision);
    final res = ingreso - p.coste;
    c.caja += ingreso;

    // ¿Qué hizo el mercado mientras tanto?
    double varIbex = 0;
    final ibex = series[simboloIndice];
    if (ibex != null) {
      double? ini, fin;
      for (final v in ibex.velas) {
        if (v.fecha.isBefore(p.fechaEntrada)) continue;
        if (v.fecha.isAfter(fecha)) break;
        ini ??= v.apertura;
        fin = v.cierre;
      }
      if (ini != null && fin != null) varIbex = (fin / ini - 1) * 100;
    }

    final leccion = Aprendizaje.leccion(
      acierto: res > 0,
      motivoSalida: motivo,
      variacionIbexPct: varIbex,
      condiciones: p.condiciones,
      pesos: c.pesos,
    );
    final op = Operacion(
      simbolo: p.simbolo,
      empresa: p.empresa,
      fechaEntrada: p.fechaEntrada,
      fechaSalida: fecha,
      entrada: p.entrada,
      stopInicial: p.stopInicial,
      objetivo: p.objetivo,
      salida: venta,
      coste: p.coste,
      resultadoEur: res,
      resultadoPct: res / p.coste * 100,
      puntuacion: p.puntuacion,
      acciones: p.acciones,
      sesiones: p.sesiones,
      motivoSalida: motivo,
      leccion: leccion,
      condiciones: p.condiciones,
    );
    c.operaciones.insert(0, op);

    // Aprendizaje. Si el mercado entero cayó, el valor no tiene toda la culpa:
    // se aprende la mitad.
    final r = varIbex <= -2 && res < 0 ? op.multiploR * 0.5 : op.multiploR;
    c.mediaR = Aprendizaje.aprender(
        pesos: c.pesos, condiciones: p.condiciones, multiploR: r, mediaR: c.mediaR);
    final ultimas = c.operaciones.take(30).map((o) => o.multiploR).toList();
    c.umbral = Aprendizaje.ajustarUmbral(c.umbral, ultimas);

    _avisar(
        c,
        nuevos,
        res > 0 ? 'venta' : 'stop',
        '${res > 0 ? 'Vendido con ganancia' : 'Vendido con pérdida'}: ${p.empresa}',
        'Motivo: $motivo. Vendo ${p.acciones} acciones a ${fmtPrecio(venta)}. '
            'Resultado: ${res >= 0 ? '+' : ''}${euros(res)} '
            '(${res >= 0 ? '+' : ''}${pct(res / p.coste * 100)}). $leccion');
  }

  // -------------------------------------------------------------------------
  // 3) Análisis del mercado y plan para la próxima sesión
  // -------------------------------------------------------------------------
  Future<void> _generarSenales(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, Progreso? progreso) async {
    final ref = series[simboloIndice] ?? series.values.first;
    var iRef = ref.velas.length - 1;
    if (iRef >= 0 && !velaCompleta(ref.velas[iRef].fecha, ahora)) iRef--;
    if (iRef < 0) return;
    final fechaRef = ref.velas[iRef].fecha;
    if (c.ultimaSenal == fechaRef) return;

    // Análisis técnico de todos los valores
    final analisis = <Map<String, dynamic>>[];
    for (final e in valoresOperables.entries) {
      final s = series[e.key];
      if (s == null) continue;
      final i = s.indiceDe(fechaRef);
      if (i < 0) continue;
      final ind = Indicadores.de(s);
      final cond = condicionesEn(s, ind, i);
      if (cond == null) continue;
      analisis.add({
        'simbolo': e.key,
        'empresa': e.value,
        'cond': cond,
        'punt': puntuar(cond, c.pesos),
        'cierre': s.velas[i].cierre,
        'var': i > 0 ? (s.velas[i].cierre / s.velas[i - 1].cierre - 1) * 100 : 0.0,
        'atr': ind.atr14[i]!,
        'rsi': ind.rsi14[i] ?? 0,
        'serie': s,
      });
    }
    analisis.sort((a, b) => (b['punt'] as double).compareTo(a['punt'] as double));

    // Noticias y dividendos de los mejores candidatos y de lo que tengo en cartera
    final noticiasGuardadas = <String, dynamic>{};
    final enCartera = c.posiciones.map((p) => p.simbolo).toSet();
    final revisar = <String>{
      ...analisis.take(8).map((a) => a['simbolo'] as String),
      ...enCartera,
    };
    final tonos = <String, ResumenNoticias>{};
    for (final s in revisar) {
      progreso?.call('Leyendo noticias de ${nombreDe(s)}...');
      try {
        final n = await buscarNoticias(nombreDe(s));
        tonos[s] = n;
        noticiasGuardadas[s] = n.noticias.map((x) => x.toJson()).toList();
      } catch (_) {}
    }
    al.guardarJson('noticias', {
      'fecha': ahora.millisecondsSinceEpoch,
      'datos': noticiasGuardadas,
    });

    for (final a in analisis) {
      final s = a['simbolo'] as String;
      final cond = Map<String, bool>.of(a['cond'] as Map<String, bool>);
      final n = tonos[s];
      cond['noticias_positivas'] = n?.positivas ?? false;
      cond['noticias_negativas'] = n?.negativas ?? false;
      cond['dividendo_proximo'] = infoDividendo(a['serie'] as Serie).atractivoProximo;
      a['cond'] = cond;
      a['punt'] = puntuar(cond, c.pesos);
      a['tono'] = n?.tono;
    }
    analisis.sort((a, b) => (b['punt'] as double).compareTo(a['punt'] as double));

    // Ranking para la pantalla de oportunidades
    al.guardarJson('ranking', {
      'fecha': fechaRef.millisecondsSinceEpoch,
      'umbral': c.umbral,
      'lista': [
        for (final a in analisis)
          {
            'simbolo': a['simbolo'],
            'empresa': a['empresa'],
            'punt': a['punt'],
            'cierre': a['cierre'],
            'var': a['var'],
            'rsi': a['rsi'],
            'tono': a['tono'],
            'cond': a['cond'],
          }
      ],
    });

    // Avisos de noticias negativas sobre lo que tengo
    for (final s in enCartera) {
      final n = tonos[s];
      if (n != null && n.negativas) {
        _avisar(c, nuevos, 'info', 'Ojo con ${nombreDe(s)}',
            'Las noticias recientes son negativas. Mantengo el stop loss y vigilo la apertura.');
      }
    }

    // Selección de compras
    final huecos = c.maxOperaciones - c.posiciones.length - c.ordenes.length;
    final elegidos = analisis
        .where((a) =>
            (a['punt'] as double) >= c.umbral &&
            !enCartera.contains(a['simbolo']) &&
            c.ordenes.every((o) => o.simbolo != a['simbolo']))
        .take(math.max(0, huecos))
        .toList();

    for (final a in elegidos) {
      final cond = a['cond'] as Map<String, bool>;
      final o = Orden(
        simbolo: a['simbolo'] as String,
        empresa: a['empresa'] as String,
        fechaSenal: fechaRef,
        atr: a['atr'] as double,
        puntuacion: a['punt'] as double,
        precioReferencia: a['cierre'] as double,
        condiciones: cond,
        motivos: motivos(cond, c.pesos),
        tonoNoticias: (a['tono'] as double?) ?? 0,
      );
      c.ordenes.add(o);
      final plan = o.planPrevisto;
      final acciones = (c.importePorOperacion / plan.entrada).floor();
      final div = infoDividendo(a['serie'] as Serie);
      final textoDiv = div.proximaFecha != null && div.rentabilidadPct > 0
          ? ' Dividendo estimado hacia el ${fmtFecha(div.proximaFecha!)} '
              '(${pct(div.rentabilidadPct)} anual).'
          : '';
      _avisar(
          c,
          nuevos,
          'plan',
          'Mañana compro ${o.empresa}',
          'Invierto ${euros(acciones * plan.entrada)} ($acciones acciones) a la apertura. '
              'Precio de referencia ${fmtPrecio(plan.entrada)}. '
              'Stop loss ${fmtPrecio(plan.stop)} (−${pct(plan.riesgoPct)}). '
              'Objetivo ${fmtPrecio(plan.objetivo)} (+${pct(plan.beneficioPct)}). '
              'Puntuación ${o.puntuacion.toStringAsFixed(1)}.$textoDiv\n'
              '${o.motivos.join('\n')}');
    }
    if (elegidos.isEmpty && huecos > 0) {
      final mejor = analisis.isEmpty ? null : analisis.first;
      _avisar(
          c,
          nuevos,
          'info',
          'Mañana no compro nada',
          mejor == null
              ? 'No hay datos suficientes.'
              : 'Ningún valor llega al umbral (${c.umbral.toStringAsFixed(1)}). '
                  'El mejor es ${mejor['empresa']} con ${(mejor['punt'] as double).toStringAsFixed(1)}. '
                  'No operar también es una decisión.');
    }
    c.ultimaSenal = fechaRef;
  }

  void _registrarEvolucion(Cartera c, DateTime ahora) {
    final hoy = soloDia(ahora).millisecondsSinceEpoch;
    if (c.evolucion.isNotEmpty && c.evolucion.last['f'] == hoy) {
      c.evolucion.last['v'] = c.valorTotal;
    } else {
      c.evolucion.add({'f': hoy, 'v': c.valorTotal});
    }
    if (c.evolucion.length > 3000) c.evolucion.removeAt(0);
  }
}

// ---------------------------------------------------------------------------
// Formato español
// ---------------------------------------------------------------------------
String numero(double x, [int dec = 2]) {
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

String euros(double x) => '${numero(x, 2)} €';
String fmtPrecio(double x) => '${numero(x, x.abs() < 100 ? 3 : 2)} €';
String pct(double x) => '${numero(x, 2)} %';
String fmtFecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
