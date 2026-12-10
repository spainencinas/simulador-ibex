/// Motor del simulador en tiempo real.
///
/// Cada vez que se ejecuta (al abrir la app, al pulsar actualizar o cada
/// 20 minutos en segundo plano, aunque la app esté cerrada):
/// 1. Descarga los precios nuevos.
/// 2. Ejecuta a la apertura las compras previstas.
/// 3. Vigila las operaciones abiertas: stop loss, objetivo, tiempo máximo.
/// 4. Vigila las noticias de lo que tiene o va a comprar.
/// 5. Tras el cierre, analiza todo el mercado continuo (técnico + noticias +
///    dividendos) y prepara las compras de la próxima sesión.
/// 6. Aprende de cada operación cerrada.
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

  /// Fecha de la última sesión que ya debería estar cerrada según el reloj
  /// (no tiene en cuenta los festivos).
  static DateTime ultimaSesionEsperada(DateTime ahora) {
    var d = soloDia(ahora);
    final cerrada =
        ahora.weekday <= 5 && ahora.hour * 60 + ahora.minute >= 17 * 60 + 45;
    if (!cerrada) d = d.subtract(const Duration(days: 1));
    while (d.weekday > 5) {
      d = d.subtract(const Duration(days: 1));
    }
    return d;
  }

  /// Descarga o actualiza los valores indicados. Devuelve los que fallaron.
  Future<List<String>> actualizarDatos(Iterable<String> simbolos,
      {Progreso? progreso, int maxCompletas = 1000, bool reintentarFallidos = false}) async {
    final lista = simbolos.toList();
    final errores = <String>[];
    final fallidos = al.leerJson('fallidos') ?? <String, dynamic>{};
    final ahora = DateTime.now();
    var completas = 0;
    for (var i = 0; i < lista.length; i++) {
      final s = lista[i];
      progreso?.call('Descargando ${nombreDe(s)} (${i + 1}/${lista.length})');
      if (i % 10 == 0) al.renovarBloqueo();
      var rec = al.leerReciente(s);
      if (rec == null && al.existeCompleta(s)) {
        // Datos de la versión anterior: se crea el archivo de sesiones recientes
        final anterior = al.leerSerieCompleta(s);
        if (anterior != null && anterior.velas.isNotEmpty) {
          al.guardarReciente(anterior);
          rec = anterior.recortada(velasRecientes);
        }
      }
      // Un símbolo que Yahoo no tiene no se reintenta hasta el día siguiente
      final fallo = fallidos[s] as num?;
      if (rec == null &&
          fallo != null &&
          !reintentarFallidos &&
          ahora.millisecondsSinceEpoch - fallo < const Duration(hours: 20).inMilliseconds) {
        errores.add(s);
        continue;
      }
      try {
        var completa =
            rec == null || rec.ultimaDescargaCompleta == null || !al.existeCompleta(s);
        if (!completa && rec != null) {
          final ultima = rec.ultima?.fecha ?? DateTime(2000);
          final dias = math.min(400, math.max(7, ahora.difference(ultima).inDays + 5));
          final nueva = await descargarSerie(s, dias: dias);
          // Si hay un dividendo o un split nuevo, Yahoo reajusta todo el histórico:
          // se vuelve a bajar entero para que las medias sean correctas.
          final divsConocidos = rec.dividendos.map((d) => d.fecha).toSet();
          final splitsConocidos = rec.splits.toSet();
          final eventoNuevo =
              nueva.dividendos.any((d) => !divsConocidos.contains(d.fecha)) ||
                  nueva.splits.any((f) => !splitsConocidos.contains(f));
          if (eventoNuevo) {
            completa = true;
          } else {
            rec.fusionar(nueva);
            al.guardarReciente(rec);
          }
        }
        if (completa) {
          if (rec != null && completas >= maxCompletas) continue;
          final total = await descargarSerie(s, completo: true);
          if (total.velas.isEmpty) throw Exception('sin datos');
          al.guardarSerie(total);
          completas++;
        }
        fallidos.remove(s);
      } catch (_) {
        errores.add(s);
        if (rec == null) fallidos[s] = ahora.millisecondsSinceEpoch;
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    al.guardarJson('fallidos', fallidos);
    return errores;
  }

  // -------------------------------------------------------------------------
  // Ciclo completo
  // -------------------------------------------------------------------------

  /// Un ciclo del simulador. [manual] = el usuario ha pulsado actualizar
  /// (se descarga todo el mercado). En segundo plano solo se descarga todo el
  /// mercado tras el cierre; durante la sesión, solo lo que tengo o voy a comprar.
  Future<List<Aviso>> ciclo({Progreso? progreso, bool manual = false}) async {
    if (!al.cogerBloqueo()) return [];
    try {
      final ahora = DateTime.now();
      var c = cargarCartera();
      final estado = al.leerJson('estado') ?? <String, dynamic>{};
      final esperada = ultimaSesionEsperada(ahora);
      final cierreEsperado =
          DateTime(esperada.year, esperada.month, esperada.day, 17, 45);
      final ultTotal = estado['descargaTotal'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((estado['descargaTotal'] as num).toInt());
      final faltaAnalisis = c.ultimaSenal == null || c.ultimaSenal!.isBefore(esperada);
      final todo = manual ||
          (faltaAnalisis &&
              (ultTotal == null ||
                  ultTotal.isBefore(cierreEsperado) ||
                  ahora.difference(ultTotal).inHours >= 3));

      if (todo) {
        final errores = await actualizarDatos(
            [simboloIndice, ...valoresOperables.keys],
            progreso: progreso,
            maxCompletas: manual ? 1000 : 30,
            reintentarFallidos: manual);
        estado['descargaTotal'] = ahora.millisecondsSinceEpoch;
        estado['errores'] = errores;
      } else {
        await actualizarDatos({
          simboloIndice,
          ...c.ordenes.map((o) => o.simbolo),
          ...c.posiciones.map((p) => p.simbolo),
        }, progreso: progreso);
      }
      al.guardarJson('estado', estado);

      progreso?.call('Analizando...');
      c = cargarCartera(); // por si algo ha cambiado durante la descarga
      final nuevos = <Aviso>[];
      final series = <String, Serie>{};
      for (final s in {
        simboloIndice,
        ...c.ordenes.map((o) => o.simbolo),
        ...c.posiciones.map((p) => p.simbolo),
      }) {
        final r = al.leerReciente(s);
        if (r != null && r.velas.isNotEmpty) series[s] = r;
      }
      final vistas = al.leerJson('noticias_vistas') ?? <String, dynamic>{};

      _ejecutarOrdenes(c, series, ahora, nuevos);
      _gestionarPosiciones(c, series, ahora, nuevos);
      await _vigilarNoticias(c, ahora, nuevos, vistas, progreso);
      await _generarSenales(c, series[simboloIndice] ?? al.leerReciente('SAN.MC'),
          ahora, nuevos, vistas, progreso);
      _registrarEvolucion(c, ahora);
      c.ultimaActualizacion = ahora;
      guardarCartera(c);
      al.guardarJson('noticias_vistas', vistas);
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
  // 3) Vigilancia de noticias de lo que tengo o voy a comprar
  // -------------------------------------------------------------------------
  Future<void> _vigilarNoticias(Cartera c, DateTime ahora, List<Aviso> nuevos,
      Map<String, dynamic> vistas, Progreso? progreso) async {
    final simbolos = {
      ...c.posiciones.map((p) => p.simbolo),
      ...c.ordenes.map((o) => o.simbolo),
    };
    for (final s in simbolos) {
      progreso?.call('Revisando noticias de ${nombreDe(s)}...');
      ResumenNoticias r;
      try {
        r = await buscarNoticias(nombreNoticias(s));
      } catch (_) {
        continue;
      }
      final previas = ((vistas[s] as List?) ?? const []).cast<String>().toSet();
      final nuevasNegativas = r.noticias
          .where((n) =>
              n.tono < 0 &&
              !previas.contains(n.enlace) &&
              (n.fecha == null || ahora.difference(n.fecha!).inHours <= 48))
          .toList();
      _marcarVistas(vistas, s, r);
      if (nuevasNegativas.isEmpty) continue;
      final titular = nuevasNegativas.first;

      Orden? orden;
      for (final o in c.ordenes) {
        if (o.simbolo == s) orden = o;
      }
      if (orden != null && r.negativas) {
        c.ordenes.remove(orden);
        _avisar(c, nuevos, 'info', 'Cancelo la compra de ${orden.empresa}',
            'Han salido noticias negativas: "${titular.titulo}" (${titular.fuente}). '
                'Prefiero no entrar hasta ver cómo reacciona el mercado.');
        continue;
      }
      Posicion? pos;
      for (final p in c.posiciones) {
        if (p.simbolo == s) pos = p;
      }
      if (pos != null) {
        _avisar(c, nuevos, 'info', 'Noticia negativa: ${pos.empresa}',
            '"${titular.titulo}" (${titular.fuente}). Mantengo el stop loss en '
                '${fmtPrecio(pos.stop)}: si el precio lo toca, vendo automáticamente.');
      }
    }
  }

  void _marcarVistas(Map<String, dynamic> vistas, String s, ResumenNoticias r) {
    final previas = ((vistas[s] as List?) ?? const []).cast<String>().toList();
    for (final n in r.noticias) {
      if (!previas.contains(n.enlace)) previas.add(n.enlace);
    }
    vistas[s] = previas.length > 80 ? previas.sublist(previas.length - 80) : previas;
  }

  // -------------------------------------------------------------------------
  // 4) Análisis de todo el mercado y plan para la próxima sesión
  // -------------------------------------------------------------------------
  Future<void> _generarSenales(Cartera c, Serie? ref, DateTime ahora,
      List<Aviso> nuevos, Map<String, dynamic> vistas, Progreso? progreso) async {
    if (ref == null || ref.velas.isEmpty) return;
    var iRef = ref.velas.length - 1;
    if (!velaCompleta(ref.velas[iRef].fecha, ahora)) iRef--;
    if (iRef < 0) return;
    final fechaRef = ref.velas[iRef].fecha;
    if (c.ultimaSenal == fechaRef) return;

    // Análisis técnico de todos los valores, de uno en uno (poca memoria)
    final analisis = <Map<String, dynamic>>[];
    final simbolos = valoresOperables.keys.toList();
    for (var k = 0; k < simbolos.length; k++) {
      final simbolo = simbolos[k];
      if (k % 10 == 0) progreso?.call('Analizando ${k + 1} de ${simbolos.length} valores...');
      final s = al.leerReciente(simbolo);
      if (s == null) continue;
      final i = s.indiceDe(fechaRef);
      if (i < 1) continue;
      final ind = Indicadores.de(s);
      final cond = condicionesEn(s, ind, i);
      if (cond == null) continue;
      final div = infoDividendo(s, referencia: ahora);
      analisis.add({
        'simbolo': simbolo,
        'empresa': nombreDe(simbolo),
        'mercado': mercadoDe(simbolo),
        'cond': cond,
        'punt': puntuar(cond, c.pesos),
        'cierre': s.velas[i].cierre,
        'var': (s.velas[i].cierre / s.velas[i - 1].cierre - 1) * 100,
        'atr': ind.atr14[i]!,
        'rsi': ind.rsi14[i] ?? 0.0,
        'divAtractivo': div.atractivoProximo,
        'divRent': div.rentabilidadPct,
        'divFecha': div.proximaFecha?.millisecondsSinceEpoch,
      });
    }
    if (analisis.isEmpty) return;
    int porPuntos(Map<String, dynamic> a, Map<String, dynamic> b) =>
        (b['punt'] as double).compareTo(a['punt'] as double);
    analisis.sort(porPuntos);

    // Noticias de los mejores candidatos
    final tonos = <String, ResumenNoticias>{};
    final candidatos = analisis
        .where((a) => (a['punt'] as double) >= c.umbral - 2.5)
        .take(10)
        .toList();
    for (final a in candidatos) {
      final s = a['simbolo'] as String;
      progreso?.call('Leyendo noticias de ${a['empresa']}...');
      try {
        final n = await buscarNoticias(nombreNoticias(s));
        tonos[s] = n;
        _marcarVistas(vistas, s, n);
      } catch (_) {}
    }
    al.guardarJson('noticias', {
      'fecha': ahora.millisecondsSinceEpoch,
      'datos': {
        for (final e in tonos.entries)
          e.key: e.value.noticias.map((x) => x.toJson()).toList()
      },
    });

    for (final a in analisis) {
      final s = a['simbolo'] as String;
      final cond = Map<String, bool>.of(a['cond'] as Map<String, bool>);
      final n = tonos[s];
      cond['noticias_positivas'] = n?.positivas ?? false;
      cond['noticias_negativas'] = n?.negativas ?? false;
      cond['dividendo_proximo'] = a['divAtractivo'] as bool;
      a['cond'] = cond;
      a['punt'] = puntuar(cond, c.pesos);
      a['tono'] = n?.tono;
    }
    analisis.sort(porPuntos);

    // Ranking para la pantalla de oportunidades
    al.guardarJson('ranking', {
      'fecha': fechaRef.millisecondsSinceEpoch,
      'umbral': c.umbral,
      'analizados': analisis.length,
      'lista': [
        for (final a in analisis)
          {
            'simbolo': a['simbolo'],
            'empresa': a['empresa'],
            'mercado': a['mercado'],
            'punt': a['punt'],
            'cierre': a['cierre'],
            'var': a['var'],
            'rsi': a['rsi'],
            'tono': a['tono'],
            'divRent': a['divRent'],
            'cond': a['cond'],
          }
      ],
    });

    // Selección de compras
    final enCartera = c.posiciones.map((p) => p.simbolo).toSet();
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
      final divFecha = a['divFecha'] as int?;
      final divRent = a['divRent'] as double;
      final textoDiv = divFecha != null && divRent > 0
          ? ' Dividendo estimado hacia el '
              '${fmtFecha(DateTime.fromMillisecondsSinceEpoch(divFecha))} '
              '(${pct(divRent)} anual).'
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
      final mejor = analisis.first;
      _avisar(
          c,
          nuevos,
          'info',
          'Mañana no compro nada',
          'He analizado ${analisis.length} valores y ninguno llega al umbral '
              '(${c.umbral.toStringAsFixed(1)}). El mejor es ${mejor['empresa']} con '
              '${(mejor['punt'] as double).toStringAsFixed(1)} puntos. '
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
