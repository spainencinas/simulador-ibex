/// Motor del simulador en tiempo real.
///
/// Cada vez que se ejecuta (al abrir la app, al pulsar actualizar o cada
/// 20 minutos en segundo plano, aunque la app esté cerrada):
/// 1. Descarga los precios nuevos.
/// 2. Ejecuta las órdenes de compra si el precio llega al previsto la víspera.
/// 3. Vigila las operaciones abiertas: stop loss, objetivo, tiempo máximo.
/// 4. Vigila las noticias de lo que tiene o va a comprar.
/// 5. Tras el cierre de cada bolsa (Madrid 17:35, Nueva York 22:00 hora
///    española) analiza todos sus valores (técnico + noticias + dividendos) y
///    prepara las compras de la próxima sesión.
/// 6. Aprende de cada operación cerrada.
library;

import 'dart:math' as math;

import '../analisis/dividendos.dart';
import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../analisis/noticias.dart';
import '../datos/almacen.dart';
import '../datos/horario.dart';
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

  static String _claveDescarga(Mercado m) =>
      m == Mercado.espana ? 'descargaTotal' : 'descargaTotalEeuu';

  static String archivoRanking(Mercado m) => m == Mercado.espana ? 'ranking' : 'ranking_eeuu';

  static DateTime? ultimaSenalDe(Cartera c, Mercado m) =>
      m == Mercado.espana ? c.ultimaSenal : c.ultimaSenalEeuu;

  // -------------------------------------------------------------------------
  // Datos
  // -------------------------------------------------------------------------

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
        // Datos de una versión anterior: se crea el archivo de sesiones recientes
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
        if (rec != null && !completa) {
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
          if (eventoNuevo && s != simboloCambio) {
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
  /// (se descargan todos los valores). En segundo plano, cada bolsa se
  /// descarga entera solo tras su cierre; durante la sesión solo se descarga
  /// lo que tengo o voy a comprar.
  Future<List<Aviso>> ciclo({Progreso? progreso, bool manual = false}) async {
    if (!al.cogerBloqueo()) return [];
    try {
      final ahora = DateTime.now();
      var c = cargarCartera();
      final estado = al.leerJson('estado') ?? <String, dynamic>{};

      // ¿Qué bolsas hay que descargar enteras?
      final enteras = <Mercado>[];
      for (final m in Mercado.values) {
        final esperada = ultimaSesionEsperada(m, ahora);
        final ultSenal = ultimaSenalDe(c, m);
        final faltaAnalisis = ultSenal == null || ultSenal.isBefore(esperada);
        final ms = estado[_claveDescarga(m)] as num?;
        final ultTotal = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms.toInt());
        if (manual ||
            (faltaAnalisis &&
                (ultTotal == null ||
                    antesDelCierre(m, ultTotal, esperada) ||
                    ahora.difference(ultTotal).inHours >= 3))) {
          enteras.add(m);
        }
      }

      final aDescargar = <String>{
        simboloIndice,
        simboloIndiceEeuu,
        simboloCambio,
        ...c.ordenes.map((o) => o.simbolo),
        ...c.posiciones.map((p) => p.simbolo),
        // Durante la sesión, los mejores candidatos por si hay que entrar a mitad del día
        for (final m in Mercado.values)
          if (franjaIntradia(m, ahora)) ...vigiladosIntradia(m, c),
        for (final m in enteras) ...valoresDe(m).keys,
      };
      final errores = await actualizarDatos(aDescargar,
          progreso: progreso,
          maxCompletas: manual ? 1000 : 30,
          reintentarFallidos: manual);
      for (final m in enteras) {
        estado[_claveDescarga(m)] = ahora.millisecondsSinceEpoch;
      }
      if (enteras.isNotEmpty) estado['errores'] = errores;
      al.guardarJson('estado', estado);

      progreso?.call('Analizando...');
      c = cargarCartera(); // por si algo ha cambiado durante la descarga
      final cambio = al.leerReciente(simboloCambio)?.ultima?.cierre;
      if (cambio != null && cambio > 0) c.cambioUsd = cambio;

      final nuevos = <Aviso>[];
      final series = <String, Serie>{};
      for (final s in {
        simboloIndice,
        simboloIndiceEeuu,
        simboloCambio,
        ...c.ordenes.map((o) => o.simbolo),
        ...c.posiciones.map((p) => p.simbolo),
        ...c.ordenesSombra.map((o) => o.simbolo),
        ...c.posicionesSombra.map((p) => p.simbolo),
      }) {
        final r = al.leerReciente(s);
        if (r != null && r.velas.isNotEmpty) series[s] = r;
      }
      final vistas = al.leerJson('noticias_vistas') ?? <String, dynamic>{};

      _ejecutarOrdenes(c, series, ahora, nuevos);
      _ejecutarOrdenes(c, series, ahora, nuevos, sombra: true);
      _gestionarPosiciones(c, series, ahora, nuevos);
      _gestionarPosiciones(c, series, ahora, nuevos, sombra: true);
      await _vigilarNoticias(c, ahora, nuevos, vistas, progreso);
      for (final m in Mercado.values) {
        await _entradasIntradia(m, c, series, ahora, nuevos);
      }
      for (final m in Mercado.values) {
        await _generarSenales(m, c, series[indiceDe(m)], ahora, nuevos, vistas, progreso);
      }
      // Limpieza del contador de entradas a mitad de sesión (solo los últimos días)
      if (c.intradia.length > 20) {
        final claves = c.intradia.keys.toList();
        for (final k in claves.take(claves.length - 20)) {
          c.intradia.remove(k);
        }
      }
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

  /// Dólares por euro en una fecha (o el último conocido).
  double _cambioEn(Map<String, Serie> series, DateTime fecha, Cartera c) {
    final s = series[simboloCambio];
    if (s != null) {
      double? valor;
      for (final v in s.velas) {
        if (v.fecha.isAfter(fecha)) break;
        valor = v.cierre;
      }
      if (valor != null && valor > 0) return valor;
    }
    return c.cambioUsd;
  }

  // -------------------------------------------------------------------------
  // 1) Órdenes de compra limitadas: se compra solo si el precio llega al
  //    previsto la víspera, y exactamente a ese precio.
  //    [sombra] = simulaciones fuera de la cartera: mismas reglas, sin usar el
  //    capital y sin avisos.
  // -------------------------------------------------------------------------
  void _ejecutarOrdenes(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, {bool sombra = false}) {
    final quedan = <Orden>[];
    for (final o in sombra ? c.ordenesSombra : c.ordenes) {
      final s = series[o.simbolo];
      Vela? vela; // la sesión en la que vale la orden
      if (s != null) {
        for (final v in s.velas) {
          if (!v.fecha.isBefore(o.validaDesde)) {
            vela = v;
            break;
          }
        }
      }
      if (vela == null) {
        // Todavía no ha empezado la sesión (o no hay datos): la orden sigue viva
        if (ahora.difference(o.validaDesde).inDays <= 5) quedan.add(o);
        continue;
      }
      final mercado = mercadoDeSimbolo(o.simbolo);
      final moneda = monedaDe(o.simbolo);
      final usd = esEeuu(o.simbolo);

      if (vela.minimo > o.entrada) {
        if (!velaCompletaEn(mercado, vela.fecha, ahora)) {
          quedan.add(o); // la sesión sigue abierta: todavía puede llegar
          continue;
        }
        // La sesión ha cerrado sin llegar al precio: la orden caduca
        c.retroceso = Aprendizaje.ajustarRetroceso(c.retroceso, ejecutada: false);
        if (sombra) {
          c.sombraNoEjecutadas++;
          continue;
        }
        c.ordenesNoEjecutadas++;
        _avisar(
            c,
            nuevos,
            'info',
            'No he comprado ${o.empresa}',
            'El precio no bajó a ${fmtPrecio(o.entrada, moneda)}: el mínimo de la sesión fue '
                '${fmtPrecio(vela.minimo, moneda)} y cerró a ${fmtPrecio(vela.cierre, moneda)}. '
                'La previsión de entrada no se ha cumplido y la orden caduca. Para las próximas '
                'pondré el precio de compra algo más cerca del cierre.');
        continue;
      }

      // El precio ha llegado al previsto: se compra exactamente a ese precio
      final cambio = usd ? _cambioEn(series, vela.fecha, c) : 1.0;
      if (cambio <= 0) {
        quedan.add(o); // sin tipo de cambio todavía: se intenta en el próximo ciclo
        continue;
      }
      final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
      final entrada = o.entrada;
      final disponible =
          sombra ? c.importePorOperacion : math.min(c.importePorOperacion, c.caja); // euros
      final acciones = (disponible * cambio / (entrada * (1 + comisionCompra))).floor();
      if (acciones <= 0) {
        if (!sombra) {
          _avisar(c, nuevos, 'info', 'No compro ${o.empresa}',
              'No queda liquidez suficiente en la cartera simulada para comprar ni una acción.');
        }
        continue;
      }
      final coste = acciones * entrada * (1 + comisionCompra) / cambio; // euros
      c.retroceso = Aprendizaje.ajustarRetroceso(c.retroceso, ejecutada: true);
      final posicion = Posicion(
        simbolo: o.simbolo,
        empresa: o.empresa,
        fechaSenal: o.fechaSenal,
        fechaEntrada: vela.fecha,
        entrada: entrada,
        stopInicial: o.stop,
        objetivo: o.objetivo,
        coste: coste,
        puntuacion: o.puntuacion,
        acciones: acciones,
        condiciones: o.condiciones,
        motivos: o.motivos,
        stop: o.stop,
        ultimoPrecio: vela.cierre,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: usd ? (c.cambioUsd > 0 ? c.cambioUsd : cambio) : 1,
      );
      if (sombra) {
        c.sombraEjecutadas++;
        c.posicionesSombra.add(posicion);
        continue;
      }
      c.caja -= coste;
      c.ordenesEjecutadas++;
      c.posiciones.add(posicion);
      _avisar(
          c,
          nuevos,
          'compra',
          'Comprado: ${o.empresa}',
          'El precio ha bajado a ${fmtPrecio(entrada, moneda)}, el previsto la víspera: he '
              'comprado $acciones acciones a ese precio (${euros(coste)} en total'
              '${usd ? ', al cambio de ${numero(cambio, 4)} \$/€' : ''}). '
              'Stop loss en ${fmtPrecio(o.stop, moneda)} y objetivo de venta en '
              '${fmtPrecio(o.objetivo, moneda)}, los fijados la víspera.');
    }
    if (sombra) {
      c.ordenesSombra = quedan;
    } else {
      c.ordenes = quedan;
    }
  }

  // -------------------------------------------------------------------------
  // 2) Vigilar operaciones abiertas (de la cartera o fuera de ella)
  // -------------------------------------------------------------------------
  void _gestionarPosiciones(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, {bool sombra = false}) {
    final siguen = <Posicion>[];
    for (final p in sombra ? c.posicionesSombra : c.posiciones) {
      if (p.enDolares && c.cambioUsd > 0) p.ultimoCambio = c.cambioUsd;
      final s = series[p.simbolo];
      if (s == null) {
        siguen.add(p);
        continue;
      }
      final mercado = mercadoDeSimbolo(p.simbolo);
      final moneda = monedaDe(p.simbolo);
      var cerrada = false;
      for (final v in s.velas) {
        if (v.fecha.isBefore(p.fechaEntrada)) continue;
        if (p.ultimaRevisada != null && !v.fecha.isAfter(p.ultimaRevisada!)) continue;
        final nueva = v.fecha == p.fechaEntrada;
        final completa = velaCompletaEn(mercado, v.fecha, ahora);
        p.ultimoPrecio = v.cierre;

        // El día de una compra a mitad de sesión, el mínimo de antes de comprar
        // no cuenta: solo un mínimo nuevo o el precio actual.
        var minimo = v.minimo;
        if (nueva && p.minimoEntrada != null && v.minimo >= p.minimoEntrada!) {
          minimo = math.min(v.cierre, p.entrada);
        }

        String? motivo;
        double precio = 0;
        if (!nueva && v.apertura <= p.stop) {
          motivo = 'hueco bajo el stop';
          precio = v.apertura;
        } else if (!nueva && v.apertura >= p.objetivo) {
          motivo = 'hueco sobre el objetivo';
          precio = v.apertura;
        } else if (minimo <= p.stop) {
          motivo = p.stop >= p.entrada ? 'stop en precio de entrada' : 'stop loss';
          precio = p.stop;
        } else if (!nueva && v.maximo >= p.objetivo) {
          // El día de la compra no se cuenta el objetivo: el máximo pudo ser antes de comprar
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
              if (!sombra) {
                _avisar(c, nuevos, 'info', 'Subo el stop de ${p.empresa}',
                    'Ya gana más de lo que arriesgaba. Muevo el stop loss al precio de entrada '
                        '(${fmtPrecio(p.entrada, moneda)}): esta operación ya no puede perder.');
              }
            }
          }
        }
        if (motivo != null) {
          _cerrar(c, p, precio, v.fecha, motivo, series, nuevos, sombra: sombra);
          cerrada = true;
          break;
        }
      }
      if (!cerrada) siguen.add(p);
    }
    if (sombra) {
      c.posicionesSombra = siguen;
    } else {
      c.posiciones = siguen;
    }
  }

  void _cerrar(Cartera c, Posicion p, double precio, DateTime fecha, String motivo,
      Map<String, Serie> series, List<Aviso> nuevos, {bool sombra = false}) {
    final usd = p.enDolares;
    final cambio = usd ? _cambioEn(series, fecha, c) : 1.0;
    final comisionVenta = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
    // Un salto imposible es un error de datos: se cierra sin resultado y no se aprende
    final sospechoso = Aprendizaje.resultadoSospechoso(p.entrada, precio);
    if (sospechoso) {
      precio = p.entrada;
      motivo = '$motivo (datos dudosos de Yahoo: cierro sin resultado)';
    }
    final venta = precio * (1 - Riesgo.deslizamiento);
    final ingreso = p.acciones * venta * (1 - comisionVenta) / (cambio > 0 ? cambio : 1);
    final res = ingreso - p.coste;
    if (!sombra) c.caja += ingreso;

    // ¿Qué hizo el mercado (su índice) mientras tanto?
    double varIndice = 0;
    final indice = series[indiceDe(mercadoDeSimbolo(p.simbolo))];
    if (indice != null) {
      double? ini, fin;
      for (final v in indice.velas) {
        if (v.fecha.isBefore(p.fechaEntrada)) continue;
        if (v.fecha.isAfter(fecha)) break;
        ini ??= v.apertura;
        fin = v.cierre;
      }
      if (ini != null && fin != null) varIndice = (fin / ini - 1) * 100;
    }

    final leccion = Aprendizaje.leccion(
      acierto: res > 0,
      motivoSalida: motivo,
      variacionIbexPct: varIndice,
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
      moneda: p.moneda,
      intradia: p.intradia,
    );
    if (sombra) {
      c.operacionesSombra.insert(0, op);
      if (c.operacionesSombra.length > 500) c.operacionesSombra.removeLast();
    } else {
      c.operaciones.insert(0, op);
    }

    // Aprendizaje (también de las simulaciones fuera de cartera: más datos,
    // aprende antes). Si el mercado entero cayó, el valor no tiene toda la
    // culpa: se aprende la mitad. El umbral solo se ajusta con la cartera.
    if (!sospechoso) {
      final r = varIndice <= -2 && res < 0 ? op.multiploR * 0.5 : op.multiploR;
      c.mediaR = Aprendizaje.aprender(
          pesos: c.pesos, condiciones: p.condiciones, multiploR: r, mediaR: c.mediaR);
      if (!sombra) {
        final ultimas = c.operaciones.take(30).map((o) => o.multiploR).toList();
        c.umbral = Aprendizaje.ajustarUmbral(c.umbral, ultimas);
      }
    }
    if (sombra) return;

    _avisar(
        c,
        nuevos,
        res > 0 ? 'venta' : 'stop',
        '${res > 0 ? 'Vendido con ganancia' : 'Vendido con pérdida'}: ${p.empresa}',
        'Motivo: $motivo. Vendo ${p.acciones} acciones a ${fmtPrecio(venta, monedaDe(p.simbolo))}. '
            'Resultado: ${res >= 0 ? '+' : ''}${euros(res)} '
            '(${res >= 0 ? '+' : ''}${pct(res / p.coste * 100)}). $leccion');
  }

  // -------------------------------------------------------------------------
  // 2 bis) Entradas a mitad de sesión: si un buen candidato mejora con fuerza
  //        durante el día, se compra al precio del momento
  // -------------------------------------------------------------------------

  /// ¿Está la bolsa en la franja en la que se permiten entradas a mitad de
  /// sesión? (desde 30 minutos después de abrir hasta 45 antes de cerrar)
  static bool franjaIntradia(Mercado m, DateTime ahora) {
    final h = horaMercado(m, ahora);
    if (h.weekday > 5) return false;
    final minuto = h.hour * 60 + h.minute;
    final cierre = m == Mercado.espana ? 17 * 60 + 30 : 16 * 60;
    return minuto >= minutoApertura(m) + 30 && minuto <= cierre - 45;
  }

  /// Candidatos a vigilar durante la sesión: los mejores del último análisis
  /// que todavía no tengo ni voy a comprar.
  List<String> vigiladosIntradia(Mercado m, Cartera c) {
    final ranking = al.leerJson(archivoRanking(m));
    final ocupados = {
      ...c.posiciones.map((p) => p.simbolo),
      ...c.ordenes.map((o) => o.simbolo),
      ...c.posicionesSombra.map((p) => p.simbolo),
      ...c.ordenesSombra.map((o) => o.simbolo),
    };
    return [
      for (final e in ((ranking?['lista'] as List?) ?? const []))
        if (!ocupados.contains((e as Map)['simbolo']) &&
            ((e['punt'] as num?) ?? 0) >= c.umbral - 2)
          e['simbolo'] as String
    ].take(15).toList();
  }

  Future<void> _entradasIntradia(Mercado m, Cartera c, Map<String, Serie> series,
      DateTime ahora, List<Aviso> nuevos) async {
    if (!franjaIntradia(m, ahora)) return;
    final h = horaMercado(m, ahora);
    final hoy = DateTime(h.year, h.month, h.day);
    final clave = '${hoy.year}-${hoy.month}-${hoy.day}|${m.name}';
    var hechas = c.intradia[clave] ?? 0;
    if (hechas >= 3) return;
    final ranking = al.leerJson(archivoRanking(m));
    final previos = <String, Map>{
      for (final e in ((ranking?['lista'] as List?) ?? const []))
        (e as Map)['simbolo'] as String: e
    };
    final indice = series[indiceDe(m)];
    final bajista = indice != null && mercadoBajistaEn(indice, hoy);
    final usd = m == Mercado.eeuu;
    final moneda = usd ? r'$' : '€';

    for (final simbolo in vigiladosIntradia(m, c)) {
      final s = series[simbolo] ?? al.leerReciente(simbolo);
      if (s == null || s.velas.length < 3) continue;
      final i = s.velas.length - 1;
      if (s.velas[i].fecha != hoy) continue; // aún no hay datos de hoy
      final ind = Indicadores.de(s);
      final cond = condicionesEn(s, ind, i, mercadoBajista: bajista);
      if (cond == null) continue;
      final antes = previos[simbolo];
      final condAntes = (antes?['cond'] as Map?) ?? const {};
      cond['noticias_positivas'] = condAntes['noticias_positivas'] == true;
      cond['noticias_negativas'] = condAntes['noticias_negativas'] == true;
      cond['dividendo_proximo'] = condAntes['dividendo_proximo'] == true;
      final punt = puntuar(cond, c.pesos);
      final precio = s.velas[i].cierre; // último precio conocido
      // Más exigente que al cierre: tiene que superar el umbral con margen y subir en el día
      if (punt < c.umbral + 0.5 || precio <= s.velas[i - 1].cierre) continue;
      final atr = ind.atr14[i - 1];
      if (atr == null || atr <= 0) continue;

      final entrada = redondearPrecio(precio * (1 + Riesgo.deslizamiento), usd: usd);
      final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
      final objetivo = redondearPrecio(
          entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop),
          usd: usd);
      if (stop <= 0) continue;
      final cambio = usd ? c.cambioUsd : 1.0;
      if (cambio <= 0) continue;
      final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
      final huecos = c.maxOperaciones - c.posiciones.length - c.ordenes.length;
      final enCartera = huecos > 0 && c.caja >= c.importePorOperacion * 0.5;
      final disponible =
          enCartera ? math.min(c.importePorOperacion, c.caja) : c.importePorOperacion;
      final acciones = (disponible * cambio / (entrada * (1 + comisionCompra))).floor();
      if (acciones <= 0) continue;
      final coste = acciones * entrada * (1 + comisionCompra) / cambio;
      final puntAntes = (antes?['punt'] as num?)?.toDouble();
      final posicion = Posicion(
        simbolo: simbolo,
        empresa: nombreDe(simbolo),
        fechaSenal: hoy,
        fechaEntrada: hoy,
        entrada: entrada,
        stopInicial: stop,
        objetivo: objetivo,
        coste: coste,
        puntuacion: punt,
        acciones: acciones,
        condiciones: cond,
        motivos: [
          '+ Ha mejorado durante la sesión: ${punt.toStringAsFixed(1)} puntos'
              '${puntAntes == null ? '' : ' (al cierre anterior tenía ${puntAntes.toStringAsFixed(1)})'}',
          ...motivos(cond, c.pesos),
        ],
        stop: stop,
        ultimoPrecio: precio,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: cambio,
        intradia: true,
        minimoEntrada: s.velas[i].minimo,
      );
      hechas++;
      c.intradia[clave] = hechas;
      if (enCartera) {
        c.caja -= coste;
        c.posiciones.add(posicion);
        _avisar(
            c,
            nuevos,
            'compra',
            'Compra a mitad de sesión: ${nombreDe(simbolo)}',
            'Ha mejorado con fuerza durante el día (${punt.toStringAsFixed(1)} puntos'
                '${puntAntes == null ? '' : ', ayer ${puntAntes.toStringAsFixed(1)}'}). '
                'He comprado $acciones acciones al precio del momento, '
                '${fmtPrecio(entrada, moneda)} (${euros(coste)}). '
                'Stop loss ${fmtPrecio(stop, moneda)} (−${pct((entrada - stop) / entrada * 100)}). '
                'Objetivo ${fmtPrecio(objetivo, moneda)} '
                '(+${pct((objetivo - entrada) / entrada * 100)}).');
      } else {
        c.posicionesSombra.add(posicion); // cartera llena: se simula fuera
      }
      if (hechas >= 3) break;
    }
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
        r = await buscarNoticias(nombreNoticias(s), ingles: esEeuu(s));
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
                '${fmtPrecio(pos.stop, monedaDe(s))}: si el precio lo toca, vendo automáticamente.');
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
  // 4) Análisis de una bolsa entera y plan para su próxima sesión
  // -------------------------------------------------------------------------
  Future<void> _generarSenales(Mercado mercado, Cartera c, Serie? ref, DateTime ahora,
      List<Aviso> nuevos, Map<String, dynamic> vistas, Progreso? progreso) async {
    if (ref == null || ref.velas.isEmpty) return;
    var iRef = ref.velas.length - 1;
    if (!velaCompletaEn(mercado, ref.velas[iRef].fecha, ahora)) iRef--;
    if (iRef < 0) return;
    final fechaRef = ref.velas[iRef].fecha;
    if (ultimaSenalDe(c, mercado) == fechaRef) return;

    final usd = mercado == Mercado.eeuu;
    final etiqueta = nombreMercado(mercado);
    final bajista = mercadoBajistaEn(ref, fechaRef);

    // Análisis técnico de todos los valores, de uno en uno (poca memoria)
    final analisis = <Map<String, dynamic>>[];
    final simbolos = valoresDe(mercado).keys.toList();
    for (var k = 0; k < simbolos.length; k++) {
      final simbolo = simbolos[k];
      if (k % 10 == 0) {
        progreso?.call('$etiqueta: analizando ${k + 1} de ${simbolos.length} valores...');
      }
      final s = al.leerReciente(simbolo);
      if (s == null) continue;
      final i = s.indiceDe(fechaRef);
      if (i < 1) continue;
      final ind = Indicadores.de(s);
      final cond = condicionesEn(s, ind, i, mercadoBajista: bajista);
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
        final n = await buscarNoticias(nombreNoticias(s), ingles: usd);
        tonos[s] = n;
        _marcarVistas(vistas, s, n);
      } catch (_) {}
    }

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
    al.guardarJson(archivoRanking(mercado), {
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

    // Selección de compras (los huecos son comunes a las dos bolsas)
    final enCartera = c.posiciones.map((p) => p.simbolo).toSet();
    final huecos = c.maxOperaciones - c.posiciones.length - c.ordenes.length;
    final elegidos = analisis
        .where((a) =>
            (a['punt'] as double) >= c.umbral &&
            !enCartera.contains(a['simbolo']) &&
            c.ordenes.every((o) => o.simbolo != a['simbolo']))
        .take(math.max(0, huecos))
        .toList();

    final hora = aperturaEnEspana(mercado, ahora);
    for (final a in elegidos) {
      final cond = a['cond'] as Map<String, bool>;
      final cierre = a['cierre'] as double;
      final prevision = planOrden(cierre, a['atr'] as double, c.retroceso, usd: usd);
      if (prevision.entrada <= 0 || prevision.stop <= 0) continue;
      final sesion = sesionDeLaOrden(mercado, fechaRef, ahora);
      final cuando = nombreSesion(mercado, sesion, ahora);
      final deSesion = cuando.startsWith('el ') ? 'del ${cuando.substring(3)}' : 'de $cuando';
      final o = Orden(
        simbolo: a['simbolo'] as String,
        empresa: a['empresa'] as String,
        fechaSenal: fechaRef,
        validaDesde: sesion,
        atr: a['atr'] as double,
        puntuacion: a['punt'] as double,
        precioReferencia: cierre,
        entrada: prevision.entrada,
        stop: prevision.stop,
        objetivo: prevision.objetivo,
        condiciones: cond,
        motivos: motivos(cond, c.pesos),
        tonoNoticias: (a['tono'] as double?) ?? 0,
      );
      c.ordenes.add(o);
      final plan = o.planPrevisto;
      final moneda = monedaDe(o.simbolo);
      final cambio = usd ? (c.cambioUsd > 0 ? c.cambioUsd : 1.0) : 1.0;
      final acciones = (c.importePorOperacion * cambio / plan.entrada).floor();
      final importeEur = acciones * plan.entrada / cambio;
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
          'Orden de compra para $cuando: ${o.empresa}${usd ? ' (Nasdaq)' : ''}',
          'Compraré $acciones acciones exactamente a ${fmtPrecio(plan.entrada, moneda)} '
              '(orden limitada, válida solo para la sesión $deSesion, que abre a las $hora hora '
              'española). El último cierre fue ${fmtPrecio(cierre, moneda)}: si no baja hasta mi '
              'precio (−${pct(o.retrocesoPct)}), no compro. '
              'Serían ${euros(importeEur)}'
              '${usd ? ' (unos ${numero(acciones * plan.entrada, 0)} \$)' : ''}. '
              'Stop loss ${fmtPrecio(plan.stop, moneda)} (−${pct(plan.riesgoPct)}). '
              'Objetivo ${fmtPrecio(plan.objetivo, moneda)} (+${pct(plan.beneficioPct)}). '
              'Puntuación ${o.puntuacion.toStringAsFixed(1)}.$textoDiv\n'
              '${o.motivos.join('\n')}');
    }
    if (elegidos.isEmpty && huecos > 0) {
      final mejor = analisis.first;
      _avisar(
          c,
          nuevos,
          'info',
          '$etiqueta: ${nombreSesion(mercado, sesionDeLaOrden(mercado, fechaRef, ahora), ahora)} no compro nada',
          'He analizado ${analisis.length} valores y ninguno llega al umbral '
              '(${c.umbral.toStringAsFixed(1)}). El mejor es ${mejor['empresa']} con '
              '${(mejor['punt'] as double).toStringAsFixed(1)} puntos. '
              'No operar también es una decisión.');
    }

    // Simulaciones fuera de la cartera: otros candidatos cerca del umbral (o que
    // no caben), con las mismas reglas. No usan el capital; sirven para aprender.
    final ocupados = {
      ...c.posiciones.map((p) => p.simbolo),
      ...c.ordenes.map((o) => o.simbolo),
      ...c.posicionesSombra.map((p) => p.simbolo),
      ...c.ordenesSombra.map((o) => o.simbolo),
    };
    if (c.posicionesSombra.length < 40) {
      final extra = analisis
          .where((a) =>
              (a['punt'] as double) >= c.umbral - 1.0 && !ocupados.contains(a['simbolo']))
          .take(8);
      for (final a in extra) {
        final cierre = a['cierre'] as double;
        final prevision = planOrden(cierre, a['atr'] as double, c.retroceso, usd: usd);
        if (prevision.entrada <= 0 || prevision.stop <= 0) continue;
        final cond = a['cond'] as Map<String, bool>;
        c.ordenesSombra.add(Orden(
          simbolo: a['simbolo'] as String,
          empresa: a['empresa'] as String,
          fechaSenal: fechaRef,
          validaDesde: sesionDeLaOrden(mercado, fechaRef, ahora),
          atr: a['atr'] as double,
          puntuacion: a['punt'] as double,
          precioReferencia: cierre,
          entrada: prevision.entrada,
          stop: prevision.stop,
          objetivo: prevision.objetivo,
          condiciones: cond,
          motivos: motivos(cond, c.pesos),
          tonoNoticias: (a['tono'] as double?) ?? 0,
        ));
      }
    }

    if (mercado == Mercado.espana) {
      c.ultimaSenal = fechaRef;
    } else {
      c.ultimaSenalEeuu = fechaRef;
    }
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

/// Precio de una acción, con su moneda (€ o $).
String fmtPrecio(double x, [String moneda = '€']) =>
    '${numero(x, x.abs() < 100 ? 3 : 2)} $moneda';
String pct(double x) => '${numero(x, 2)} %';
String fmtFecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
