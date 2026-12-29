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

import 'dart:isolate';
import 'dart:math' as math;

import '../analisis/dividendos.dart';
import '../analisis/escaneo.dart';
import '../analisis/escapadas.dart';
import '../analisis/escenarios.dart';
import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../analisis/noticias.dart';
import '../analisis/prediccion.dart';
import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import '../datos/yahoo.dart';
import '../noticias/foco.dart';
import '../noticias/fuentes.dart' show Titular;
import '../noticias/podcasts.dart';
import 'aprendizaje.dart';
import 'backtest.dart';
import 'modelos.dart';

typedef Progreso = void Function(String mensaje);

/// Ejecuta el entrenamiento con el histórico en un hilo aparte.
Future<Map<String, dynamic>> ejecutarEntrenamiento(Map<String, dynamic> args) =>
    Isolate.run(() => entrenarConHistorico(args));

/// Mide en el histórico, en un hilo aparte, las dos formas de entrar: en el precio
/// previsto o al momento, cuando el valor se escapa hacia arriba.
Future<Map<String, dynamic>> ejecutarMedicionEntradas(Map<String, dynamic> args) =>
    Isolate.run(() => medirEntradas(args));

/// Mide en el histórico, en un hilo aparte, cómo salen las operaciones según se lleve
/// el stop: fijo, subiéndolo cuando ya gana lo que arriesgaba o pegado desde el principio.
Future<Map<String, dynamic>> ejecutarMedicionSalidas(Map<String, dynamic> args) =>
    Isolate.run(() => medirSalidas(args));

/// Mide en el histórico, en un hilo aparte, cuántas subidas (y caídas) fuertes tenían
/// señal de compra la víspera.
Future<Map<String, dynamic>> ejecutarMedicionCaptura(Map<String, dynamic> args) =>
    Isolate.run(() => medirCaptura(args));

/// Ejecuta la prueba histórica de las compras por subida fuerte en un hilo aparte.
Future<Map<String, dynamic>> ejecutarPruebaSubidas(Map<String, dynamic> args) =>
    Isolate.run(() => probarSubidasFuertes(args));

/// Las compras por noticia se venden, como muy tarde, al cierre de la sesión
/// siguiente a la compra: en el histórico de la bolsa española (2019-2026), lo
/// que sube por una buena noticia tiende a devolver parte en los días
/// posteriores (ver investigacion/estudio.py).
const _sesionesNoticia = 2;

/// Sube cada vez que una versión cambia las reglas de compra o de salida: el repaso
/// diario del histórico hecho con las reglas anteriores deja de valer y se repite.
const versionDeReglas = 3;

/// Noticias malas tras las que, en ese mismo histórico, el valor siguió
/// cayendo con claridad en las sesiones siguientes.
const _malasQueSiguenCayendo = {'resultados_malos', 'insolvencia'};

/// Entrena el radar de movimientos fuertes en un hilo aparte.
Future<Map<String, dynamic>> ejecutarRadar(Map<String, dynamic> args) =>
    Isolate.run(() => entrenarRadar(args));

class Motor {
  final Almacen al;
  Motor(this.al);

  /// Operaciones cerradas en el ciclo en curso (para el diario de aprendizaje).
  final List<Operacion> _cerradas = [];
  // De esas, las que son simulaciones extra (fuera de la cartera)
  final Set<Operacion> _cerradasExtra = {};

  Cartera cargarCartera() {
    final j = al.leerJson('cartera');
    return j == null ? Cartera() : Cartera.fromJson(j);
  }

  void guardarCartera(Cartera c) => al.guardarJson('cartera', c.toJson());

  /// Históricos completos ya leídos en este repaso de escenarios (el índice, el
  /// petróleo y los tipos sirven para todos los valores).
  final Map<String, Serie> _completas = {};

  /// El repaso de escenarios de un valor: qué hizo otras veces que hubo una guerra, un
  /// cambio de gobierno, una subida fuerte del petróleo, una caída fuerte de la bolsa
  /// o una subida de tipos, y en cuántas habría saltado un stop a [stopPct] % de la
  /// compra. Vacío si falta el histórico del valor o el de su índice.
  List<ResultadoEscenario> repasoDe(String simbolo, double stopPct, {DateTime? ahora}) {
    try {
      Serie? completa(String s) {
        final ya = _completas[s];
        if (ya != null) return ya;
        final leida = al.leerSerieCompleta(s);
        if (leida != null) _completas[s] = leida;
        return leida;
      }

      final valor = al.leerSerieCompleta(simbolo);
      final indice = completa(indiceDe(mercadoDeSimbolo(simbolo)));
      if (valor == null || indice == null || valor.velas.length < 60) return const [];
      return repasarEscenarios(
          valor: valor,
          indice: indice,
          petroleo: completa(simboloPetroleo),
          tipos: completa(simboloTipos),
          stopPct: stopPct,
          ahora: ahora);
    } catch (_) {
      return const []; // el repaso es un añadido: si falla, la orden se pone igual
    }
  }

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
          // Yahoo retira la última sesión de las bolsas europeas durante unas horas
          // tras la medianoche: se conservan las velas más recientes que ya teníamos.
          if (rec != null && rec.velas.isNotEmpty) {
            final ultima = total.velas.last.fecha;
            total.velas.addAll(rec.velas.where((v) => v.fecha.isAfter(ultima)));
          }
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
                    ahora.difference(ultTotal).inMinutes >= 60))) {
          enteras.add(m);
        }
      }

      // Escaneo de toda la bolsa (velas, patrones, subidas fuertes): con la
      // sesión abierta, en cada análisis (como mucho cada 15 minutos), y al cierre
      final escanear = <Mercado>{...enteras};
      for (final m in Mercado.values) {
        final ms = estado['escaneo_${m.name}'] as num?;
        final ult = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms.toInt());
        if (sesionAbierta(m, ahora)) {
          if (ult == null || ahora.difference(ult).inMinutes >= 14) escanear.add(m);
        } else if (ult == null || antesDelCierre(m, ult, ultimaSesionEsperada(m, ahora))) {
          // Bolsa cerrada: que haya siempre un escaneo del cierre de la última sesión
          escanear.add(m);
        }
      }

      final aDescargar = <String>{
        simboloIndice,
        simboloIndiceEeuu,
        simboloCambio,
        // Para el repaso de escenarios de las compras
        simboloPetroleo,
        simboloTipos,
        ...c.ordenes.map((o) => o.simbolo),
        ...c.posiciones.map((p) => p.simbolo),
        ...c.reales.map((p) => p.simbolo),
        // Durante la sesión, los mejores candidatos por si hay que entrar a mitad del día
        for (final m in Mercado.values)
          if (franjaIntradia(m, ahora)) ...vigiladosIntradia(m, c),
        for (final m in escanear) ...valoresDe(m).keys,
      };
      final errores = await actualizarDatos(aDescargar,
          progreso: progreso,
          maxCompletas: manual ? 1000 : 30,
          reintentarFallidos: manual);
      for (final m in enteras) {
        estado[_claveDescarga(m)] = ahora.millisecondsSinceEpoch;
      }
      for (final m in escanear) {
        estado['escaneo_${m.name}'] = ahora.millisecondsSinceEpoch;
      }
      if (enteras.isNotEmpty) estado['errores'] = errores;
      al.guardarJson('estado', estado);

      progreso?.call('Analizando...');
      c = cargarCartera(); // por si algo ha cambiado durante la descarga
      _cerradas.clear();
      _cerradasExtra.clear();
      _completas.clear();
      final pesosAntes = Map<String, double>.of(c.pesos);
      final umbralAntes = c.umbral;
      final retrocesoAntes = c.retroceso;
      final ejecutadasAntes = c.ordenesEjecutadas + c.sombraEjecutadas;
      final noEjecutadasAntes = c.ordenesNoEjecutadas + c.sombraNoEjecutadas;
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
        ...c.reales.map((p) => p.simbolo),
      }) {
        final r = al.leerReciente(s);
        if (r != null && r.velas.isNotEmpty) series[s] = r;
      }
      final vistas = al.leerJson('noticias_vistas') ?? <String, dynamic>{};

      // Primero las ventas ya ordenadas (dejan el dinero libre) y después las compras
      _venderProgramadas(c, series, ahora, nuevos);
      _ejecutarOrdenes(c, series, ahora, nuevos);
      _ejecutarOrdenes(c, series, ahora, nuevos, sombra: true);
      _gestionarPosiciones(c, series, ahora, nuevos);
      _gestionarPosiciones(c, series, ahora, nuevos, sombra: true);
      // Lo comprado de verdad: mismas reglas, pero solo aviso (con alarma)
      _gestionarPosiciones(c, series, ahora, nuevos, reales: true);
      _recordarVentasPendientes(c, ahora, nuevos);

      // Lo primero, el plan de compras: en cuanto hay un cierre nuevo se analiza la bolsa
      // entera y se ponen las órdenes. Y se guarda ya, por si Android corta el trabajo en
      // segundo plano antes de acabar con las noticias y el escáner.
      for (final m in Mercado.values) {
        await _generarSenales(m, c, series[indiceDe(m)], ahora, nuevos, vistas, progreso);
      }
      // Órdenes recién puestas con la sesión en marcha: si el precio ya está ahí, se compra
      if (c.ordenes.any((o) => o.creada == ahora) || c.ordenesSombra.any((o) => o.creada == ahora)) {
        for (final o in [...c.ordenes, ...c.ordenesSombra]) {
          if (series.containsKey(o.simbolo)) continue;
          final r = al.leerReciente(o.simbolo);
          if (r != null && r.velas.isNotEmpty) series[o.simbolo] = r;
        }
        _ejecutarOrdenes(c, series, ahora, nuevos);
        _ejecutarOrdenes(c, series, ahora, nuevos, sombra: true);
      }
      // Y los valores con orden que no bajan a mi precio y se van hacia arriba: al momento
      for (final m in Mercado.values) {
        _comprasAlMomento(m, c, series, ahora, nuevos);
        _comprasAlMomento(m, c, series, ahora, nuevos, sombra: true);
      }
      // Alarmas de compra pedidas para órdenes que ya no existen: se quitan
      c.vigiladas.removeWhere((s) => !c.ordenes.any((o) => o.simbolo == s));
      c.ultimaActualizacion = ahora;
      guardarCartera(c);
      al.guardarJson('noticias_vistas', vistas);

      await _vigilarNoticias(c, ahora, nuevos, vistas, progreso);
      await _vigilar(c, series, estado, ahora, nuevos, progreso);
      for (final m in escanear) {
        progreso?.call('${nombreMercado(m)}: analizando velas y patrones de todo el mercado...');
        try {
          _escanear(m, c, series, ahora, nuevos);
          estado.remove('errorEscaner');
        } catch (e) {
          // Un fallo del escáner no debe parar el resto del simulador
          estado['errorEscaner'] = '${nombreMercado(m)}: $e';
        }
      }
      al.guardarJson('estado', estado);
      for (final m in Mercado.values) {
        await _entradasIntradia(m, c, series, ahora, nuevos);
      }
      // Limpieza del contador de entradas a mitad de sesión (solo los últimos días)
      if (c.intradia.length > 20) {
        final claves = c.intradia.keys.toList();
        for (final k in claves.take(claves.length - 20)) {
          c.intradia.remove(k);
        }
      }
      // Subidas fuertes que no tenía: por qué las descarté o por qué no las vi. Antes
      // del radar, que sustituye la predicción de la víspera por la de mañana.
      estado.remove('errorEscapadas');
      for (final m in Mercado.values) {
        try {
          _revisarEscapadas(m, c, ahora, nuevos);
        } catch (e) {
          estado['errorEscapadas'] = '${nombreMercado(m)}: $e';
        }
      }
      // Radar de movimientos fuertes para la próxima sesión de cada bolsa
      for (final m in Mercado.values) {
        try {
          _radar(m, c, ahora, nuevos);
          estado.remove('errorRadar');
        } catch (e) {
          estado['errorRadar'] = '${nombreMercado(m)}: $e';
        }
      }
      al.guardarJson('estado', estado);
      _anotarAprendizaje(c, pesosAntes, umbralAntes, retrocesoAntes, ejecutadasAntes,
          noEjecutadasAntes);
      _registrarEvolucion(c, ahora);
      c.ultimaActualizacion = ahora;
      guardarCartera(c);
      al.guardarJson('noticias_vistas', vistas);
      // Lo último, los podcasts: es lo menos urgente y lo que más puede tardar. Todo lo
      // anterior ya está guardado, por si Android corta el trabajo en segundo plano.
      await _escuchar(c, estado, ahora, nuevos, progreso);
      al.guardarJson('estado', estado);
      guardarCartera(c);
      return nuevos;
    } finally {
      _completas.clear();
      al.soltarBloqueo();
    }
  }

  void _avisar(Cartera c, List<Aviso> nuevos, String tipo, String titulo, String texto) {
    c.avisar(tipo, titulo, texto);
    nuevos.add(c.avisos.first);
  }

  /// Dice que ha entrado en un valor (la posición ya está en la cartera): lo comprado,
  /// lo invertido en él, cómo va y lo que hay invertido en total en ese momento.
  /// [forma]: cómo ha entrado, para el título («al momento», «por una noticia»...);
  /// [detalle]: el porqué y el plan (stop y objetivo).
  void _avisarEntrada(Cartera c, List<Aviso> nuevos, Posicion p, DateTime ahora,
      {String forma = '', required String detalle}) {
    p.registrada = ahora;
    _avisar(c, nuevos, 'compra', 'He entrado en ${p.empresa}${forma.isEmpty ? '' : ' ($forma)'}',
        '${textoDeEntrada(c, p)} $detalle');
    // El usuario pidió que le avisara para comprarla de verdad: alarma
    if (c.vigiladas.remove(p.simbolo)) {
      final mon = monedaDe(p.simbolo);
      _avisar(
          c,
          nuevos,
          'alarma',
          'COMPRA ${p.empresa}: el simulador acaba de entrar',
          'Me pediste que te avisara para comprarla. El simulador ha entrado'
              '${forma.isEmpty ? '' : ' ($forma)'} a ${fmtPrecio(p.entrada, mon)} y ahora cotiza '
              'a ${fmtPrecio(p.ultimoPrecio, mon)}. Stop loss en ${fmtPrecio(p.stop, mon)} y '
              'precio de venta en ${fmtPrecio(p.objetivo, mon)}. Si la compras, márcala en la '
              'app («La he comprado») con tu precio y tus acciones, y la sigo con alarmas.');
    }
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
  //    previsto, y exactamente a ese precio. Lo normal es que la orden se ponga
  //    la víspera y valga toda la sesión; si se pone con la sesión ya empezada,
  //    vale desde ese momento y solo cuentan los precios vistos desde entonces.
  //    [sombra] = simulaciones fuera de la cartera: mismas reglas, sin usar el
  //    capital y sin avisos.
  // -------------------------------------------------------------------------

  /// Hora de Madrid en texto ("10:21").
  static String _horaMin(DateTime t) {
    final h = horaMadrid(t);
    return '${h.hour}:${h.minute.toString().padLeft(2, '0')}';
  }

  /// "hoy a las 10:21" o "el 15/12/2026 a las 10:21" (hora española).
  static String _cuandoSePuso(DateTime creada, DateTime ahora) {
    final a = horaMadrid(creada), b = horaMadrid(ahora);
    final mismoDia = a.year == b.year && a.month == b.month && a.day == b.day;
    return '${mismoDia ? 'hoy' : 'el ${fmtFecha(a)}'} a las ${_horaMin(creada)}';
  }

  void _ejecutarOrdenes(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, {bool sombra = false}) {
    final quedan = <Orden>[];
    for (final o in sombra ? c.ordenesSombra : c.ordenes) {
      final s = series[o.simbolo];
      // Órdenes de versiones anteriores que se dejaron para un día después aunque la
      // sesión siguiente a la señal ya estaba en marcha: valen ya, desde este momento
      // (si esa sesión ya ha terminado, se retiran más abajo).
      if (o.creada == null && s != null) {
        for (final v in s.velas) {
          if (v.fecha.isAfter(o.fechaSenal) && v.fecha.isBefore(o.validaDesde)) {
            o.validaDesde = v.fecha;
            o.creada = ahora;
            o.minimoVisto = v.minimo;
            break;
          }
        }
      }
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

      final creada = o.creada;
      final tardia = creada != null && puestaConLaSesionEmpezada(mercado, creada, vela.fecha);
      var llega = vela.minimo <= o.entrada;
      var precioCompra = o.entrada;
      // Si se compra a mitad de sesión, el mínimo de antes de comprar no cuenta para el stop
      double? minimoEntrada;
      if (creada != null && tardia) {
        if (!antesDelCierre(mercado, creada, vela.fecha)) {
          // Se puso con esa sesión ya terminada: no llegó a estar viva
          if (!sombra) {
            _avisar(c, nuevos, 'info', 'Retiro la orden de compra de ${o.empresa}',
                'Se calculó con el cierre del ${fmtFecha(o.fechaSenal)} y la sesión en la que '
                    'valía ya ha pasado: una señal de hace más de un día ya no sirve.');
          }
          continue;
        }
        // Solo valen los precios vistos desde que se puso la orden
        final visto = o.minimoVisto;
        if (creada == ahora) {
          // Recién puesta. Si el precio ya ha perdido el stop previsto, la señal ha dejado
          // de valer; y si está en mi precio o por debajo, la orden se ejecuta ahora mismo
          // al precio que hay (una orden limitada compra a su precio o mejor).
          if (vela.cierre <= o.stop) {
            if (!sombra) {
              _avisar(c, nuevos, 'info', 'Retiro la orden de compra de ${o.empresa}',
                  'El precio (${fmtPrecio(vela.cierre, moneda)}) ya está por debajo del stop '
                      'previsto (${fmtPrecio(o.stop, moneda)}): la señal ha dejado de valer.');
            }
            continue;
          }
          llega = vela.cierre <= o.entrada;
          if (llega) {
            precioCompra = math.min(o.entrada,
                redondearPrecio(vela.cierre * (1 + Riesgo.deslizamiento), usd: usd));
            minimoEntrada = vela.minimo;
          }
        } else if (visto != null && vela.minimo < visto && vela.minimo <= o.entrada) {
          llega = true; // ha marcado un mínimo nuevo por debajo de mi precio: ha pasado por él
        } else if (vela.cierre <= o.entrada) {
          llega = true; // el precio de ahora está en mi precio o por debajo
          if (visto != null) minimoEntrada = vela.minimo;
        } else {
          llega = false;
        }
        o.minimoVisto = visto == null ? vela.minimo : math.min(visto, vela.minimo);
      }

      if (!llega) {
        if (!velaCompletaEn(mercado, vela.fecha, ahora)) {
          quedan.add(o); // la sesión sigue abierta: todavía puede llegar
          continue;
        }
        if (creada != null && tardia) {
          // No tuvo la sesión entera: no enseña nada sobre el precio de compra
          if (!sombra) {
            _avisar(
                c,
                nuevos,
                'info',
                'No he comprado ${o.empresa}',
                'Puse la orden ${_cuandoSePuso(creada, ahora)}, con la sesión ya empezada, y desde '
                    'entonces el precio no bajó a ${fmtPrecio(o.entrada, moneda)} (cerró a '
                    '${fmtPrecio(vela.cierre, moneda)}). La orden caduca.');
          }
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

      // El precio ha llegado al previsto: se compra exactamente a ese precio (o al que
      // había, si era mejor, cuando la orden se puso con la sesión empezada)
      final cambio = usd ? _cambioEn(series, vela.fecha, c) : 1.0;
      if (cambio <= 0) {
        quedan.add(o); // sin tipo de cambio todavía: se intenta en el próximo ciclo
        continue;
      }
      final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
      final entrada = precioCompra;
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
      if (!tardia) c.retroceso = Aprendizaje.ajustarRetroceso(c.retroceso, ejecutada: true);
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
        origen: o.origen,
        minimoEntrada: minimoEntrada,
        maxSesiones: o.origen == 'noticia' ? _sesionesNoticia : Riesgo.sesionesMaximas,
        objetivoMovil: o.origen != 'noticia',
      );
      if (sombra) {
        c.sombraEjecutadas++;
        c.posicionesSombra.add(posicion);
        continue;
      }
      c.caja -= coste;
      c.ordenesEjecutadas++;
      c.posiciones.add(posicion);
      final fijado = creada != null && tardia
          ? 'el que fijé al poner la orden (${_cuandoSePuso(creada, ahora)})'
          : 'el previsto la víspera';
      final llegada = entrada < o.entrada
          ? 'Al poner la orden el precio ya estaba por debajo del previsto '
              '(${fmtPrecio(o.entrada, moneda)}) y he comprado al precio del momento'
          : 'El precio ha bajado al de mi orden, $fijado';
      _avisarEntrada(c, nuevos, posicion, ahora,
          detalle: '$llegada. Stop loss en ${fmtPrecio(o.stop, moneda)} y objetivo de venta en '
              '${fmtPrecio(o.objetivo, moneda)}, los fijados ${tardia ? 'entonces' : 'la víspera'}.');
    }
    if (sombra) {
      c.ordenesSombra = quedan;
    } else {
      c.ordenes = quedan;
    }
  }

  // -------------------------------------------------------------------------
  // 1 bis) Compra al momento: un valor con orden de compra que no baja a mi
  //        precio y se va hacia arriba se compra al precio que hay, sin esperar.
  //        Tiene que haber subido de verdad (media subida normal de un día sobre
  //        el cierre anterior) y no tanto como para llegar tarde.
  // -------------------------------------------------------------------------
  void _comprasAlMomento(Mercado m, Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, {bool sombra = false}) {
    if (!c.compraAlMomento || !franjaIntradia(m, ahora)) return;
    final h = horaMercado(m, ahora);
    final hoy = DateTime(h.year, h.month, h.day);
    final usd = m == Mercado.eeuu;
    final quedan = <Orden>[];
    for (final o in sombra ? c.ordenesSombra : c.ordenes) {
      quedan.add(o);
      if (mercadoDeSimbolo(o.simbolo) != m || o.origen == 'noticia') continue;
      final s = series[o.simbolo] ?? al.leerReciente(o.simbolo);
      if (s == null || s.velas.length < 2) continue;
      final v = s.velas.last;
      // Solo en la sesión en la que vale la orden, y con precios de hoy
      if (v.fecha != hoy || hoy.isBefore(o.validaDesde)) continue;
      if (!s.velas[s.velas.length - 2].fecha.isBefore(o.validaDesde)) continue;
      final precio = v.cierre;
      final disparo = o.precioReferencia + Riesgo.escapeMinAtr * o.atr;
      final tope = o.precioReferencia + Riesgo.escapeMaxAtr * o.atr;
      if (precio < disparo) continue; // no se ha escapado
      if (precio > tope || v.maximo > tope) continue; // ya es tarde: no se persigue
      final entrada = redondearPrecio(precio * (1 + Riesgo.deslizamiento), usd: usd);
      final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * o.atr, usd: usd);
      if (stop <= 0) continue;
      final objetivo = redondearPrecio(
          entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop),
          usd: usd);
      final cambio = usd ? c.cambioUsd : 1.0;
      if (cambio <= 0) continue;
      final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
      final disponible =
          sombra ? c.importePorOperacion : math.min(c.importePorOperacion, c.caja);
      final acciones = (disponible * cambio / (entrada * (1 + comisionCompra))).floor();
      if (acciones <= 0) continue;
      final coste = acciones * entrada * (1 + comisionCompra) / cambio;
      final moneda = monedaDe(o.simbolo);
      final subida = (precio / o.precioReferencia - 1) * 100;
      final posicion = Posicion(
        simbolo: o.simbolo,
        empresa: o.empresa,
        fechaSenal: o.fechaSenal,
        fechaEntrada: hoy,
        entrada: entrada,
        stopInicial: stop,
        objetivo: objetivo,
        coste: coste,
        puntuacion: o.puntuacion,
        acciones: acciones,
        condiciones: o.condiciones,
        motivos: [
          '+ No ha bajado a mi precio (${fmtPrecio(o.entrada, moneda)}) y se va hacia arriba '
              '(+${pct(subida)}): comprada al momento',
          ...o.motivos,
        ],
        stop: stop,
        ultimoPrecio: precio,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: cambio,
        intradia: true,
        maxSesiones: Riesgo.sesionesMaximas,
        objetivoMovil: true,
        origen: 'escape',
        minimoEntrada: v.minimo,
      );
      quedan.removeLast();
      // La orden limitada no se ha cumplido: el precio previsto quedaba demasiado abajo
      final creada = o.creada;
      final tardia = creada != null && puestaConLaSesionEmpezada(m, creada, hoy);
      if (!tardia) c.retroceso = Aprendizaje.ajustarRetroceso(c.retroceso, ejecutada: false);
      if (sombra) {
        if (!tardia) c.sombraNoEjecutadas++;
        c.posicionesSombra.add(posicion);
        continue;
      }
      if (!tardia) c.ordenesNoEjecutadas++;
      c.caja -= coste;
      c.posiciones.add(posicion);
      _avisarEntrada(c, nuevos, posicion, ahora,
          forma: 'al momento',
          detalle: 'No ha bajado a mi precio (${fmtPrecio(o.entrada, moneda)}) y se va hacia '
              'arriba: está un ${pct(subida)} por encima del último cierre, así que he comprado '
              'al precio del momento. '
              'Stop loss ${fmtPrecio(stop, moneda)} (−${pct((entrada - stop) / entrada * 100)}). '
              'Objetivo ${fmtPrecio(objetivo, moneda)} '
              '(+${pct((objetivo - entrada) / entrada * 100)}).');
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
  /// [sombra] = las simulaciones fuera de la cartera (sin avisos ni capital). [reales] =
  /// lo que el usuario ha comprado de verdad: mismas reglas, pero la app no vende por
  /// él; cuando toca vender lo apunta en la posición y hace sonar la alarma.
  void _gestionarPosiciones(Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos, {bool sombra = false, bool reales = false}) {
    final siguen = <Posicion>[];
    final subidos = <_StopSubido>[]; // stops y objetivos subidos en esta pasada
    final pasadas = <Posicion>[]; // han cumplido el plazo en esta pasada y siguen
    for (final p in reales ? c.reales : (sombra ? c.posicionesSombra : c.posiciones)) {
      if (p.enDolares && c.cambioUsd > 0) p.ultimoCambio = c.cambioUsd;
      final s = series[p.simbolo];
      if (s == null) {
        siguen.add(p);
        continue;
      }
      if (p.tocaVender) {
        // Comprada de verdad con la venta ya avisada: solo se sigue su precio
        p.ultimoPrecio = s.velas.last.cierre;
        siguen.add(p);
        continue;
      }
      final mercado = mercadoDeSimbolo(p.simbolo);
      final stopAntes = p.stop, objetivoAntes = p.objetivo;
      double cierreQueLoSube = 0;
      var cerrada = false;
      Indicadores? ind; // solo hace falta si hay un cierre que revisar
      for (var k = 0; k < s.velas.length; k++) {
        final v = s.velas[k];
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
          motivo = motivoDeStop(p);
          precio = p.stop;
        } else if (!nueva && v.maximo >= p.objetivo) {
          // El día de la compra no se cuenta el objetivo: el máximo pudo ser antes de comprar
          motivo = 'objetivo alcanzado';
          precio = p.objetivo;
        } else if (completa) {
          p.sesiones++;
          p.ultimaRevisada = v.fecha;
          // Al cierre: el plazo (pasado el plazo sigue si lleva el objetivo móvil y va
          // ganando), el objetivo (sube si mantiene el ritmo) y el stop (sube en función
          // de lo que haya subido el valor). Ni el stop ni el objetivo bajan.
          ind ??= Indicadores.de(s);
          final r = revisarAlCierre(
              entrada: p.entrada,
              stopInicial: p.stopInicial,
              stop: p.stop,
              objetivo: p.objetivo,
              cierre: v.cierre,
              sesiones: p.sesiones,
              plazo: p.plazo,
              conRitmo: p.objetivoMovil && sigueConRitmo(s, ind, k),
              movil: p.objetivoMovil,
              usd: p.enDolares);
          if (r.vender) {
            motivo = p.origen == 'noticia' ? 'fin del plazo de la noticia' : 'tiempo máximo';
            precio = v.cierre;
          } else {
            if (p.sesiones == p.plazo) pasadas.add(p);
            if (r.objetivo > p.objetivo) {
              p.objetivo = r.objetivo;
              p.cambiosObjetivo.add(CambioStop(v.fecha, r.objetivo));
              cierreQueLoSube = v.cierre;
            }
            if (r.stop > p.stop) {
              p.stop = r.stop;
              p.cambiosStop.add(CambioStop(v.fecha, r.stop));
              cierreQueLoSube = v.cierre;
            }
          }
        }
        if (motivo != null) {
          if (reales) {
            p.ventaMotivo = motivo;
            p.ventaPrecio = precio;
            p.ventaFecha = v.fecha;
            p.ventaAvisada = ahora;
            _alarmaDeVenta(c, nuevos, p);
          } else {
            _cerrar(c, p, precio, v.fecha, motivo, series, nuevos, sombra: sombra);
            cerrada = true;
          }
          break;
        }
      }
      if (!cerrada) {
        siguen.add(p);
        if (!p.tocaVender && (p.stop > stopAntes || p.objetivo > objetivoAntes)) {
          subidos.add(_StopSubido(p, stopAntes, cierreQueLoSube, objetivoAntes));
        }
      }
    }
    if (reales) {
      c.reales = siguen;
      _alarmasDeCambios(c, nuevos, subidos);
    } else if (sombra) {
      c.posicionesSombra = siguen;
    } else {
      c.posiciones = siguen;
      _avisarStopsSubidos(c, nuevos, subidos);
      _avisarPasadasDePlazo(c, nuevos, [
        for (final p in pasadas)
          if (siguen.contains(p)) p
      ]);
    }
  }

  /// Operaciones que han cumplido su plazo y siguen abiertas porque van ganando.
  void _avisarPasadasDePlazo(Cartera c, List<Aviso> nuevos, List<Posicion> pasadas) {
    for (final p in pasadas) {
      final mon = monedaDe(p.simbolo);
      _avisar(
          c,
          nuevos,
          'info',
          'Mantengo ${p.empresa} pasado el plazo',
          'Ha cumplido las ${p.plazo} sesiones de plazo y sigue por encima del precio de '
              'compra (cerró a ${fmtPrecio(p.ultimoPrecio, mon)}; la compré a '
              '${fmtPrecio(p.entrada, mon)}): no la vendo mientras siga cerrando por encima, '
              'como mucho hasta la sesión ${Riesgo.sesionesTope}. Su stop está en '
              '${fmtPrecio(p.stop, mon)} y el objetivo en ${fmtPrecio(p.objetivo, mon)}.');
    }
  }

  // -------------------------------------------------------------------------
  // 2 ter) Compradas por mí: lo que el usuario ha comprado de verdad siguiendo a la
  //        app. Se llevan con las mismas reglas, pero la app no vende por él: avisa
  //        con alarma cuando toca vender o mover el stop o el precio de venta.
  // -------------------------------------------------------------------------

  /// El motivo de una venta, dicho en la alarma.
  /// (Para las pruebas.) El cambio de valores sin fuerza con un análisis dado a mano.
  /// [tras]: la sesión analizada. Si se da y la bolsa está cerrada, la venta queda
  /// ordenada para la apertura siguiente.
  List<Aviso> probarRotacion(
      Cartera c, Mercado mercado, List<Map<String, dynamic>> analisis, DateTime ahora,
      {DateTime? tras}) {
    final nuevos = <Aviso>[];
    _rotar(c, mercado, analisis, ahora, nuevos, tras: tras);
    return nuevos;
  }

  /// (Para las pruebas.) Las ventas ordenadas por falta de fuerza, con las velas dadas.
  List<Aviso> probarVentasProgramadas(Cartera c, Map<String, Serie> series, DateTime ahora) {
    final nuevos = <Aviso>[];
    _venderProgramadas(c, series, ahora, nuevos);
    return nuevos;
  }

  /// Ventas ordenadas por falta de fuerza: se hacen en la apertura de la primera sesión
  /// posterior a la orden. Van antes que las compras: primero se vende y, con ese
  /// dinero ya libre, entra (si llega a su precio) la orden de compra del otro valor.
  void _venderProgramadas(
      Cartera c, Map<String, Serie> series, DateTime ahora, List<Aviso> nuevos) {
    for (final p in c.posiciones.where((p) => p.enVenta).toList()) {
      final s = series[p.simbolo];
      if (s == null) continue;
      Vela? apertura;
      for (final v in s.velas) {
        if (v.fecha.isAfter(p.cambioTras!)) {
          apertura = v;
          break;
        }
      }
      if (apertura == null) continue;
      _cerrar(c, p, apertura.apertura, apertura.fecha, motivoSinFuerza, series, nuevos);
      c.posiciones.remove(p);
      c.rotaciones.add({
        's': p.simbolo,
        'e': p.empresa,
        'f': apertura.fecha.millisecondsSinceEpoch,
        'p': apertura.apertura,
        'por': p.cambioPor ?? 'otro valor',
      });
    }
  }

  /// Motivo de venta de un valor que se cambia por otro con más fuerza.
  static const motivoSinFuerza = 'ha perdido fuerza y hay otro valor con más';

  /// Con la cartera llena: si un valor que llevo ya no tiene la puntuación con la que
  /// se compró (ha bajado del umbral) y hay otro esperando sitio que le saca ventaja,
  /// lo vende para dejarle el hueco, o solo lo propone, según [Cartera.rotacion].
  void _rotar(Cartera c, Mercado mercado, List<Map<String, dynamic>> analisis, DateTime ahora,
      List<Aviso> nuevos,
      {DateTime? tras}) {
    if (c.rotacion == 'no') return;
    final huecos = c.maxOperaciones - c.ocupadas;
    final int libres = huecos > 0 ? huecos : 0;
    final tengo = {...c.posiciones.map((p) => p.simbolo), ...c.ordenes.map((o) => o.simbolo)};
    final candidatos = [
      for (final a in analisis)
        if ((a['punt'] as double) >= c.umbral && !tengo.contains(a['simbolo'])) a
    ];
    if (candidatos.length <= libres) return;
    final deHoy = {for (final a in analisis) a['simbolo'] as String: a};
    double puntos(Posicion p) => deHoy[p.simbolo]!['punt'] as double;
    final flojas = [
      for (final p in c.posiciones)
        if (mercadoDeSimbolo(p.simbolo) == mercado &&
            !p.enVenta &&
            deHoy[p.simbolo] != null &&
            p.sesiones >= Riesgo.rotarDesde &&
            puntos(p) < c.umbral)
          p
    ]..sort((a, b) => puntos(a).compareTo(puntos(b)));
    var k = libres;
    for (final p in flojas) {
      if (k >= candidatos.length) break;
      final otro = candidatos[k];
      final suyos = puntos(p), delOtro = otro['punt'] as double;
      if (delOtro < suyos + Riesgo.rotarVentaja) break;
      k++;
      final a = deHoy[p.simbolo]!;
      final precio = (a['precioHoy'] as double?) ?? (a['cierre'] as double);
      final moneda = monedaDe(p.simbolo);
      final lleva = (precio / p.entrada - 1) * 100;
      final porQue = '${p.empresa} se compró con ${p.puntuacion.toStringAsFixed(1)} puntos y hoy '
          'tiene ${suyos.toStringAsFixed(1)}, por debajo de los ${c.umbral.toStringAsFixed(1)} que '
          'pido para comprar. ${otro['empresa']} tiene ${delOtro.toStringAsFixed(1)} y no cabe: la '
          'cartera está llena. ${p.empresa} lleva ${p.sesiones} sesiones y va '
          '${lleva >= 0 ? '+' : ''}${pct(lleva)} a ${fmtPrecio(precio, moneda)}.';
      const aviso = 'En el repaso de 20 años, cambiar así de valor no ha dado más que esperar al '
          'stop o al objetivo: mido cada cambio para ver si aquí sale mejor.';
      if (c.rotacion == 'avisar') {
        final hoy = ahora.year * 10000 + ahora.month * 100 + ahora.day;
        final clave = 'rot_${p.simbolo}';
        if (c.intradia[clave] == hoy) continue;
        c.intradia[clave] = hoy;
        _avisar(c, nuevos, 'info', 'Propongo cambiar ${p.empresa} por ${otro['empresa']}',
            '$porQue No lo vendo: en Configuración tienes puesto que solo te lo proponga. $aviso');
        continue;
      }
      // Con la bolsa cerrada no se puede vender: la orden de venta queda puesta para la
      // apertura, y la de compra del otro valor se pone después, por el camino de siempre
      if (tras != null && !sesionEnMarcha(mercado, ahora)) {
        p.cambioTras = tras;
        p.cambioPor = otro['empresa'] as String;
        _avisar(c, nuevos, 'info', 'Orden de venta: ${p.empresa}, para comprar ${otro['empresa']}',
            '$porQue Primero la venta: ${p.empresa} se vende en la apertura de la próxima sesión, '
            'al precio que abra. Después, la compra: pongo la orden de ${otro['empresa']} a su '
            'precio, como cualquier otra; si no baja hasta ahí, no se compra y el dinero se queda '
            'libre. $aviso');
        continue;
      }
      _avisar(c, nuevos, 'info', 'Vendo ${p.empresa} para comprar ${otro['empresa']}',
          '$porQue Primero la venta: la vendo ahora, al precio del momento. Después pongo la '
          'orden de compra de ${otro['empresa']} a su precio, como cualquier otra; si no baja '
          'hasta ahí, no se compra. $aviso');
      _cerrar(c, p, precio, ahora, motivoSinFuerza, const {}, nuevos);
      c.posiciones.remove(p);
      c.rotaciones.add({
        's': p.simbolo,
        'e': p.empresa,
        'f': ahora.millisecondsSinceEpoch,
        'p': precio,
        'por': otro['empresa'],
      });
    }
  }

  /// A las 20 sesiones de cada venta por falta de fuerza: ¿qué ha hecho después el
  /// valor vendido? Si ha bajado, se hizo bien en soltarlo.
  void _medirRotaciones(Cartera c, Mercado mercado) {
    if (c.rotaciones.isEmpty) return;
    final quedan = <Map<String, dynamic>>[];
    for (final r in c.rotaciones) {
      final simbolo = r['s'] as String;
      final s = mercadoDeSimbolo(simbolo) == mercado ? al.leerReciente(simbolo) : null;
      if (s == null) {
        quedan.add(r);
        continue;
      }
      final cuando = DateTime.fromMillisecondsSinceEpoch((r['f'] as num).toInt());
      final despues = [
        for (final v in s.velas)
          if (v.fecha.isAfter(cuando)) v
      ];
      if (despues.length < 20) {
        quedan.add(r);
        continue;
      }
      final cambio = (despues[19].cierre / (r['p'] as num).toDouble() - 1) * 100;
      c.rotacionesMedidas++;
      c.rotacionesSuma += cambio;
      final media = c.rotacionesSuma / c.rotacionesMedidas;
      c.anotar(
          'entrenamiento',
          'Qué pasó después de cambiar ${r['e']}',
          'Vendí ${r['e']} el ${cuando.day}/${cuando.month} porque había perdido fuerza, para '
              'dejar sitio a ${r['por']}. 20 sesiones después ${r['e']} está '
              '${cambio >= 0 ? '+' : ''}${pct(cambio)}: '
              '${cambio <= 0 ? 'hice bien en soltarlo' : 'habría ganado más quedándomelo'}. '
              'En ${c.rotacionesMedidas} ${c.rotacionesMedidas == 1 ? 'cambio medido' : 'cambios medidos'}, '
              'lo vendido ha hecho después ${media >= 0 ? '+' : ''}${pct(media)} de media.');
    }
    c.rotaciones = quedan;
  }

  static String motivoEnClaro(String motivo) => switch (motivo) {
        'objetivo alcanzado' => 'ha llegado al precio de venta',
        'hueco sobre el objetivo' => 'ha abierto por encima del precio de venta',
        'hueco bajo el stop' => 'ha abierto por debajo del stop',
        'tiempo máximo' || 'fin del plazo de la noticia' => 'se ha acabado el plazo',
        _ => 'ha tocado el stop',
      };

  static String _conSigno(double x, String Function(double) f) =>
      '${x >= 0 ? '+' : '−'}${f(x.abs())}';

  void _alarmaDeVenta(Cartera c, List<Aviso> nuevos, Posicion p, {bool recordatorio = false}) {
    final mon = monedaDe(p.simbolo);
    final precio = p.ventaPrecio ?? p.ultimoPrecio;
    final r = p.resultadoPctSiVendeA(precio);
    final claro = motivoEnClaro(p.ventaMotivo ?? '');
    _avisar(
        c,
        nuevos,
        'alarma',
        '${recordatorio ? 'SIGUE PENDIENTE: vende' : 'VENDE'} ${p.empresa}: $claro',
        'Tu compra de ${p.empresa} (${p.acciones} acciones a ${fmtPrecio(p.precioCompra, mon)}): '
            '$claro (${fmtPrecio(precio, mon)}'
            '${p.ventaFecha == null ? '' : ', sesión del ${fmtFecha(p.ventaFecha!)}'}). '
            'Según las reglas del simulador, toca vender. Vendiendo a ese precio saldría '
            '${_conSigno(r / 100 * p.coste, euros)} (${_conSigno(r, pct)}); ahora cotiza a '
            '${fmtPrecio(p.ultimoPrecio, mon)}. Cuando vendas, márcalo en la app («La he '
            'vendido») con tu precio.');
  }

  /// Una alarma por cada comprada de verdad a la que hay que mover el stop o el precio
  /// de venta.
  void _alarmasDeCambios(Cartera c, List<Aviso> nuevos, List<_StopSubido> subidos) {
    for (final x in subidos) {
      final p = x.posicion;
      final mon = monedaDe(p.simbolo);
      final subeStop = p.stop > x.antes, subeObjetivo = p.objetivo > x.objetivoAntes;
      final String titulo;
      if (subeStop && subeObjetivo) {
        titulo = 'SUBE EL STOP de ${p.empresa} a ${fmtPrecio(p.stop, mon)} y la venta a '
            '${fmtPrecio(p.objetivo, mon)}';
      } else if (subeStop) {
        titulo = 'SUBE EL STOP de ${p.empresa} a ${fmtPrecio(p.stop, mon)}';
      } else {
        titulo = 'SUBE EL PRECIO DE VENTA de ${p.empresa} a ${fmtPrecio(p.objetivo, mon)}';
      }
      final partes = <String>[
        if (subeStop)
          'el stop pasa de ${fmtPrecio(x.antes, mon)} a ${fmtPrecio(p.stop, mon)} (si se da '
              'la vuelta y vendes ahí: ${_conSigno(p.resultadoPctSiVendeA(p.stop), pct)})',
        if (subeObjetivo)
          'el precio de venta pasa de ${fmtPrecio(x.objetivoAntes, mon)} a '
              '${fmtPrecio(p.objetivo, mon)} porque $_porQueSubeElObjetivo',
      ];
      _avisar(
          c,
          nuevos,
          'alarma',
          titulo,
          'Tu compra de ${p.empresa} cerró a ${fmtPrecio(x.cierre, mon)}. Según las reglas '
              'del simulador, ${partes.join(' y ')}. Si tienes esas órdenes puestas en tu '
              'bróker, cámbialas.');
    }
  }

  /// Vuelve a hacer sonar, una vez al día y en horas de día, la alarma de las compradas
  /// de verdad que ya tocaba vender y siguen sin marcar como vendidas.
  void _recordarVentasPendientes(Cartera c, DateTime ahora, List<Aviso> nuevos) {
    final hora = horaMadrid(ahora).hour;
    if (hora < 9 || hora >= 22) return;
    for (final p in c.reales) {
      final ult = p.ventaAvisada;
      if (!p.tocaVender || (ult != null && ahora.difference(ult).inHours < 20)) continue;
      p.ventaAvisada = ahora;
      _alarmaDeVenta(c, nuevos, p, recordatorio: true);
    }
  }

  /// El usuario dice que ha comprado de verdad [simbolo]: [acciones] a [precio]. Si el
  /// simulador tiene ese valor, la comprada de verdad copia su plan (stop, objetivo,
  /// sesiones) tal como está ahora; si solo hay orden, usa el stop de la orden; y si no
  /// hay nada, pone el stop a la distancia de siempre del precio pagado.
  /// Devuelve un mensaje de error, o null si queda apuntada.
  String? marcarComprada(String simbolo,
      {required double precio, required int acciones, DateTime? ahora}) {
    if (precio <= 0 || acciones <= 0) return 'Pon el precio y el número de acciones.';
    if (al.ocupado) return 'El análisis está trabajando ahora mismo. Prueba en un momento.';
    final c = cargarCartera();
    if (c.realDe(simbolo) != null) return 'Ya la tienes apuntada como comprada.';
    final t = ahora ?? DateTime.now();
    final usd = esEeuu(simbolo);
    final mon = monedaDe(simbolo);
    final cambio = usd ? (c.cambioUsd > 0 ? c.cambioUsd : 1.0) : 1.0;
    final coste = acciones * precio / cambio; // euros; las comisiones de su bróker no las sé
    Posicion? modelo;
    for (final x in [...c.posiciones, ...c.posicionesSombra]) {
      if (x.simbolo == simbolo) {
        modelo = x;
        break;
      }
    }
    final Posicion real;
    final String plan;
    if (modelo != null) {
      real = Posicion(
        simbolo: simbolo,
        empresa: modelo.empresa,
        fechaSenal: modelo.fechaSenal,
        fechaEntrada: modelo.fechaEntrada,
        entrada: modelo.entrada,
        stopInicial: modelo.stopInicial,
        objetivo: modelo.objetivo,
        coste: coste,
        puntuacion: modelo.puntuacion,
        acciones: acciones,
        condiciones: modelo.condiciones,
        motivos: modelo.motivos,
        stop: modelo.stop,
        ultimoPrecio: modelo.ultimoPrecio,
        sesiones: modelo.sesiones,
        ultimaRevisada: modelo.ultimaRevisada,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: cambio,
        intradia: modelo.intradia,
        ruptura: modelo.ruptura,
        origen: modelo.origen,
        minimoEntrada: modelo.minimoEntrada,
        maxSesiones: modelo.maxSesiones,
        cambiosStop: List.of(modelo.cambiosStop),
        registrada: t,
        objetivoInicial: modelo.objetivoInicial,
        cambiosObjetivo: List.of(modelo.cambiosObjetivo),
        objetivoMovil: modelo.objetivoMovil,
        real: true,
        precioReal: precio,
      );
      plan = 'Lleva el mismo plan que la operación del simulador';
    } else {
      final serie = al.leerReciente(simbolo);
      if (serie == null || serie.velas.length < 20) return 'Todavía no tengo datos de ese valor.';
      final ultima = serie.velas.last;
      final completa = velaCompletaEn(mercadoDeSimbolo(simbolo), ultima.fecha, t);
      Orden? orden;
      for (final o in [...c.ordenes, ...c.ordenesSombra]) {
        if (o.simbolo == simbolo) {
          orden = o;
          break;
        }
      }
      double stop, objetivo;
      if (orden != null && orden.stop < precio) {
        // El stop de la orden (es un nivel del valor) y el objetivo a la distancia de
        // siempre, contada desde el precio que ha pagado
        stop = orden.stop;
        objetivo =
            redondearPrecio(precio + Riesgo.ratioBeneficioRiesgo * (precio - stop), usd: usd);
        plan = 'Lleva el stop de la orden de compra y el objetivo a '
            '${numero(Riesgo.ratioBeneficioRiesgo, 0)} veces lo arriesgado desde tu precio';
      } else {
        final atr = Indicadores.de(serie).atr14.last;
        if (atr == null || atr <= 0) return 'Todavía no tengo datos suficientes de ese valor.';
        stop = redondearPrecio(precio - Riesgo.multiplicadorAtrStop * atr, usd: usd);
        if (stop <= 0) return 'No puedo calcular un stop para ese precio.';
        objetivo =
            redondearPrecio(precio + Riesgo.ratioBeneficioRiesgo * (precio - stop), usd: usd);
        plan = 'El simulador no tiene este valor: le pongo el stop y el objetivo a la '
            'distancia de siempre de tu precio';
      }
      real = Posicion(
        simbolo: simbolo,
        empresa: nombreDe(simbolo),
        fechaSenal: orden?.fechaSenal ?? ultima.fecha,
        fechaEntrada: ultima.fecha,
        entrada: precio,
        stopInicial: stop,
        objetivo: objetivo,
        coste: coste,
        puntuacion: orden?.puntuacion ?? 0,
        acciones: acciones,
        condiciones: orden?.condiciones ?? const {},
        motivos: orden?.motivos ?? const [],
        stop: stop,
        ultimoPrecio: ultima.cierre,
        // Con la sesión ya cerrada, esa vela no cuenta: se sigue desde la siguiente
        ultimaRevisada: completa ? ultima.fecha : null,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: cambio,
        intradia: !completa,
        minimoEntrada: completa ? null : ultima.minimo,
        maxSesiones: Riesgo.sesionesMaximas,
        registrada: t,
        objetivoMovil: true,
        real: true,
        precioReal: precio,
      );
    }
    c.reales.add(real);
    c.vigiladas.remove(simbolo);
    c.avisar(
        'info',
        'Apuntada como comprada: ${real.empresa}',
        '$acciones acciones a ${fmtPrecio(precio, mon)} (${euros(coste)}). $plan: stop en '
            '${fmtPrecio(real.stop, mon)} y precio de venta en ${fmtPrecio(real.objetivo, mon)}. '
            'Te avisaré con alarma cuando toque vender o mover el stop o el precio de venta. '
            'La app no vende por ti, y la alarma puede llegar con retraso: un stop de verdad, '
            'mejor puesto también en tu bróker.');
    guardarCartera(c);
    return null;
  }

  /// El usuario dice que ha vendido su comprada de verdad de [simbolo] a [precio].
  /// Pasa a sus operaciones cerradas con el resultado (sin las comisiones de su bróker).
  String? marcarVendida(String simbolo, {required double precio, DateTime? ahora}) {
    if (precio <= 0) return 'Pon el precio al que has vendido.';
    if (al.ocupado) return 'El análisis está trabajando ahora mismo. Prueba en un momento.';
    final c = cargarCartera();
    final p = c.realDe(simbolo);
    if (p == null) return 'No la tengo apuntada como comprada.';
    final t = ahora ?? DateTime.now();
    final cambio = p.enDolares ? (c.cambioUsd > 0 ? c.cambioUsd : p.ultimoCambio) : 1.0;
    final ingreso = p.acciones * precio / (cambio > 0 ? cambio : 1);
    final res = ingreso - p.coste;
    final dia = fechaSesion(mercadoDeSimbolo(simbolo), t);
    c.operacionesReales.insert(
        0,
        Operacion(
          simbolo: p.simbolo,
          empresa: p.empresa,
          fechaEntrada: p.fechaEntrada,
          fechaSalida: dia,
          entrada: p.precioCompra,
          stopInicial: p.stopInicial,
          objetivo: p.objetivo,
          salida: precio,
          coste: p.coste,
          resultadoEur: res,
          resultadoPct: p.coste > 0 ? res / p.coste * 100 : 0,
          puntuacion: p.puntuacion,
          acciones: p.acciones,
          sesiones: p.sesiones,
          motivoSalida: p.ventaMotivo ?? 'vendida por ti',
          leccion: '',
          condiciones: p.condiciones,
          moneda: p.moneda,
          intradia: p.intradia,
          ruptura: p.ruptura,
          origen: p.origen,
          stopFinal: p.stop,
          cambiosStop: List.of(p.cambiosStop),
          objetivoInicial: p.objetivoSubido ? p.objetivoInicial : null,
          cambiosObjetivo: List.of(p.cambiosObjetivo),
          real: true,
          precioReal: p.precioReal,
        ));
    c.reales.remove(p);
    c.avisar(
        'info',
        'Apuntada como vendida: ${p.empresa}',
        '${p.acciones} acciones a ${fmtPrecio(precio, monedaDe(simbolo))}. Resultado: '
            '${_conSigno(res, euros)} (${_conSigno(p.coste > 0 ? res / p.coste * 100 : 0, pct)}), '
            'sin contar las comisiones de tu bróker.');
    guardarCartera(c);
    return null;
  }

  /// Quita una comprada de verdad de la lista sin apuntar ninguna venta.
  String? dejarDeSeguir(String simbolo) {
    if (al.ocupado) return 'El análisis está trabajando ahora mismo. Prueba en un momento.';
    final c = cargarCartera();
    c.reales.removeWhere((p) => p.simbolo == simbolo);
    guardarCartera(c);
    return null;
  }

  /// Activa o quita la alarma de compra de un valor con orden pendiente.
  String? vigilarCompra(String simbolo, bool activar) {
    if (al.ocupado) return 'El análisis está trabajando ahora mismo. Prueba en un momento.';
    final c = cargarCartera();
    c.vigiladas.remove(simbolo);
    if (activar) c.vigiladas.add(simbolo);
    guardarCartera(c);
    return null;
  }

  /// El motivo de una venta en el stop, según dónde estuviera el stop.
  static String motivoDeStop(Posicion p) {
    if (!p.stopSubido) return 'stop loss';
    if ((p.stop - p.entrada).abs() <= p.entrada * 0.0005) return 'stop en precio de entrada';
    return p.stop > p.entrada ? 'stop subido' : 'stop subido (pérdida recortada)';
  }

  /// Por qué sube el objetivo (la frase que va en los avisos).
  static const _porQueSubeElObjetivo =
      'sigue con buen ritmo (cierra por encima de su media de 14 sesiones, que va subiendo)';

  /// Un solo aviso con todos los stops y objetivos que se han subido en esta pasada.
  void _avisarStopsSubidos(Cartera c, List<Aviso> nuevos, List<_StopSubido> subidos) {
    if (subidos.isEmpty) return;
    bool enLaCompra(Posicion p) => (p.stop - p.entrada).abs() <= p.entrada * 0.0005;
    // Lo que pasa si el precio se da la vuelta y se vende en el stop nuevo
    String siSeDaLaVuelta(Posicion p) {
      final r = p.resultadoPctSiVendeA(p.stop);
      if (p.stop < p.entrada && !enLaCompra(p)) {
        return 'vendo ahí y la pérdida se queda en un ${pct(r.abs())} (con el stop inicial '
            'sería un ${pct(p.resultadoPctSiVendeA(p.stopInicial).abs())})';
      }
      return r > 0.05
          ? 'vendo ahí y la operación acaba ganando alrededor de un ${pct(r)} en vez de '
              'devolverlo todo'
          : 'vendo ahí y la operación acaba casi en tablas '
              '(${r >= 0 ? '+' : '−'}${pct(r.abs())}, por las comisiones) en vez de en pérdida';
    }

    if (subidos.length == 1) {
      final x = subidos.single;
      final p = x.posicion;
      final antes = x.antes, cierre = x.cierre;
      final mon = monedaDe(p.simbolo);
      final subeStop = p.stop > antes, subeObjetivo = p.objetivo > x.objetivoAntes;
      if (!subeStop) {
        _avisar(
            c,
            nuevos,
            'subestop',
            'Subo el objetivo de ${p.empresa}',
            'Cerró a ${fmtPrecio(cierre, mon)} y $_porQueSubeElObjetivo: subo el precio de '
                'venta de ${fmtPrecio(x.objetivoAntes, mon)} a ${fmtPrecio(p.objetivo, mon)}, '
                'para dejar correr la ganancia. El stop sigue en ${fmtPrecio(p.stop, mon)}.');
        return;
      }
      final primera = antes <= p.stopInicial + 1e-9;
      final String queHaPasado;
      if (enLaCompra(p)) {
        queHaPasado = 'ya gana lo que arriesgaba y el stop pasa al precio de compra';
      } else if (p.stop < p.entrada) {
        queHaPasado = 'va por encima de la compra (${fmtPrecio(p.entrada, mon)})';
      } else {
        queHaPasado = 'sigue subiendo';
      }
      _avisar(
          c,
          nuevos,
          'subestop',
          subeObjetivo
              ? 'Subo el stop y el objetivo de ${p.empresa}'
              : 'Subo el stop de ${p.empresa}',
          'Cerró a ${fmtPrecio(cierre, mon)}: $queHaPasado. '
              'Subo el stop de ${fmtPrecio(antes, mon)} a ${fmtPrecio(p.stop, mon)}'
              '${primera ? '' : ' (el inicial era ${fmtPrecio(p.stopInicial, mon)})'}. '
              'Si el precio se da la vuelta, ${siSeDaLaVuelta(p)}. '
              'El stop solo sube: nunca lo bajo.'
              '${subeObjetivo ? ' Y como $_porQueSubeElObjetivo, subo también el precio de venta '
                  'de ${fmtPrecio(x.objetivoAntes, mon)} a ${fmtPrecio(p.objetivo, mon)}.' : ''}');
      return;
    }
    final conStop = subidos.where((x) => x.posicion.stop > x.antes).length;
    final conObjetivo = subidos.where((x) => x.posicion.objetivo > x.objetivoAntes).length;
    final lineas = <String>[
      if (conStop > 0)
        'Han cerrado más arriba y subo sus stops en función de lo que han subido '
            '(el stop solo sube: nunca lo bajo).',
      if (conObjetivo > 0)
        'A las que siguen con buen ritmo les subo también el precio de venta, para dejar '
            'correr la ganancia.',
    ];
    for (final x in subidos) {
      final p = x.posicion;
      final mon = monedaDe(p.simbolo);
      final subeStop = p.stop > x.antes;
      final partes = <String>[
        if (subeStop)
          'de ${fmtPrecio(x.antes, mon)} a ${fmtPrecio(p.stop, mon)}. '
              'Si se da la vuelta, ${siSeDaLaVuelta(p)}.',
        if (p.objetivo > x.objetivoAntes)
          '${subeStop ? 'Objetivo' : 'objetivo'}: de ${fmtPrecio(x.objetivoAntes, mon)} a '
              '${fmtPrecio(p.objetivo, mon)}.',
      ];
      lineas.add('${p.empresa}: ${partes.join(' ')}');
    }
    final String titulo;
    if (conStop == 0) {
      titulo = 'Subo el objetivo de ${subidos.length} operaciones';
    } else if (conObjetivo == 0) {
      titulo = 'Subo el stop de ${subidos.length} operaciones';
    } else {
      titulo = 'Subo stops y objetivos de ${subidos.length} operaciones';
    }
    _avisar(c, nuevos, 'subestop', titulo, lineas.join('\n'));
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
      ruptura: p.ruptura,
      origen: p.origen,
      stopFinal: p.stop,
      cambiosStop: List.of(p.cambiosStop),
      objetivoInicial: p.objetivoSubido ? p.objetivoInicial : null,
      cambiosObjetivo: List.of(p.cambiosObjetivo),
    );
    _cerradas.add(op);
    if (sombra) _cerradasExtra.add(op);
    if (sombra) {
      c.operacionesSombra.insert(0, op);
      if (c.operacionesSombra.length > 500) c.operacionesSombra.removeLast();
    } else {
      c.operaciones.insert(0, op);
    }

    // Aprendizaje (también de las simulaciones fuera de cartera: más datos,
    // aprende antes). Si el mercado entero cayó, el valor no tiene toda la
    // culpa: se aprende la mitad. El umbral solo se ajusta con la cartera.
    // (Las compras por noticia no enseñan nada sobre las reglas técnicas: su
    // resultado se apunta en la experiencia de cada tipo de noticia.)
    if (!sospechoso && p.origen != 'noticia') {
      final r = varIndice <= -2 && res < 0 ? op.multiploR * 0.5 : op.multiploR;
      c.mediaR = Aprendizaje.aprender(
          pesos: c.pesos, condiciones: p.condiciones, multiploR: r, mediaR: c.mediaR);
      if (!sombra) {
        final ultimas = c.operaciones.take(30).map((o) => o.multiploR).toList();
        c.umbral = Aprendizaje.ajustarUmbral(c.umbral, ultimas);
      }
    }
    if (sombra) return;

    // Lo que queda invertido tras esta venta (las vendidas en esta pasada siguen en la
    // lista de la cartera hasta que termina)
    final quedan = [
      for (final x in c.posiciones)
        if (!_cerradas.any((o) => o.simbolo == x.simbolo && o.fechaEntrada == x.fechaEntrada)) x
    ];
    final invertido = quedan.fold(0.0, (a, x) => a + x.coste);
    _avisar(
        c,
        nuevos,
        res > 0 ? 'venta' : 'stop',
        '${res > 0 ? 'Vendido con ganancia' : 'Vendido con pérdida'}: ${p.empresa}',
        'Motivo: $motivo. Vendo ${p.acciones} acciones a ${fmtPrecio(venta, monedaDe(p.simbolo))}. '
            'Resultado: ${res >= 0 ? '+' : ''}${euros(res)} '
            '(${res >= 0 ? '+' : ''}${pct(res / p.coste * 100)}) sobre ${euros(p.coste)} invertidos. '
            'Tras esta venta ${quedan.isEmpty ? 'no queda nada invertido' : 'quedan ${euros(invertido)} invertidos en ${quedan.length == 1 ? '1 valor' : '${quedan.length} valores'}'} '
            'y hay ${euros(c.caja)} libres. '
            '${p.stopSubido ? 'Stop inicial ${fmtPrecio(p.stopInicial, monedaDe(p.simbolo))}; '
                'al vender estaba subido a ${fmtPrecio(p.stop, monedaDe(p.simbolo))}. ' : ''}'
            '$leccion');
  }

  // -------------------------------------------------------------------------
  // 2 bis) Entradas a mitad de sesión: si un buen candidato mejora con fuerza
  //        durante el día, se compra al precio del momento
  // -------------------------------------------------------------------------

  /// ¿Está abierta la bolsa ahora mismo? (sin contar festivos; se dejan pasar
  /// 20 minutos desde la apertura porque Yahoo da los precios con retraso)
  static bool sesionAbierta(Mercado m, DateTime ahora) {
    final h = horaMercado(m, ahora);
    if (h.weekday > 5) return false;
    final minuto = h.hour * 60 + h.minute;
    final cierre = m == Mercado.espana ? 17 * 60 + 30 : 16 * 60;
    return minuto >= minutoApertura(m) + 20 && minuto <= cierre;
  }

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
      final cond = condicionesEn(s, ind, i,
          mercadoBajista: bajista, liquidezMin: liquidezMinimaPara(c.importePorOperacion));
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
      final huecos = c.maxOperaciones - c.ocupadas;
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
        maxSesiones: Riesgo.sesionesMaximas,
        objetivoMovil: true,
        minimoEntrada: s.velas[i].minimo,
      );
      hechas++;
      c.intradia[clave] = hechas;
      if (enCartera) {
        c.caja -= coste;
        c.posiciones.add(posicion);
        _avisarEntrada(c, nuevos, posicion, ahora,
            forma: 'a mitad de sesión',
            detalle: 'Ha mejorado con fuerza durante el día (${punt.toStringAsFixed(1)} puntos'
                '${puntAntes == null ? '' : ', ayer ${puntAntes.toStringAsFixed(1)}'}) y he '
                'comprado al precio del momento. '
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
  // 2 ter) Escaneo de toda la bolsa con análisis y conclusiones, y compras
  //        por subida fuerte (ruptura con volumen)
  // -------------------------------------------------------------------------
  void _escanear(Mercado m, Cartera c, Map<String, Serie> series, DateTime ahora,
      List<Aviso> nuevos) {
    final ocupados = {
      ...c.posiciones.map((p) => p.simbolo),
      ...c.ordenes.map((o) => o.simbolo),
      ...c.posicionesSombra.map((p) => p.simbolo),
      ...c.ordenesSombra.map((o) => o.simbolo),
    };
    final indice = series[indiceDe(m)] ?? al.leerReciente(indiceDe(m));
    final r = escanearBolsa(
      mercado: m,
      simbolos: valoresDe(m).keys,
      leer: al.leerReciente,
      indice: indice,
      liquidezMin: liquidezMinimaPara(c.importePorOperacion),
      ocupados: ocupados,
      ahora: ahora,
    );
    final fuertes = ((r['fuertes'] as List?) ?? const []).cast<Map<String, dynamic>>();

    // Compras por subida fuerte, solo con la sesión abierta
    final abierta = r['enCurso'] == true && franjaIntradia(m, ahora);
    for (final f in fuertes) {
      if (f['senal'] != true) continue;
      final compra = abierta ? _comprarPorRuptura(m, c, f, indice, ahora, nuevos) : null;
      f['compra'] = compra;
      f['decision'] = switch (compra) {
        'cartera' => 'La he comprado para la cartera.',
        'simulacion' => 'La he comprado en simulación: estas compras están en prueba y '
            'pasarán a la cartera cuando demuestren que funcionan.',
        _ => abierta
            ? 'Cumple mis reglas de compra por impulso, pero hoy ya he hecho el máximo de '
                'compras de este tipo: no entro.'
            : 'Cumple mis reglas de compra por impulso, pero la sesión ya está cerrada: no entro.',
      };
    }
    for (final f in fuertes) {
      f['decision'] ??= 'No compro: ${((f['motivos'] as List?) ?? const ['no cumple las reglas']).join('; ')}.';
      if (f['senal'] == true) f['historico'] = _historicoSubidas(m, f['sobreMedia200'] == true);
    }
    al.guardarJson('escaneo_${m.name}', r);

    // Avisos: subidas fuertes nuevas y resumen del cierre (una vez por sesión)
    final sesion = DateTime.fromMillisecondsSinceEpoch((r['sesion'] as num).toInt());
    final claveDia = '${m.name}|${sesion.year}-${sesion.month}-${sesion.day}';
    final avisados = al.leerJson('avisados') ?? <String, dynamic>{};
    final yaAvisados = ((avisados[claveDia] as List?) ?? const []).cast<String>().toSet();
    final nuevasSubidas = fuertes.where((f) => !yaAvisados.contains(f['simbolo'])).toList();
    if (nuevasSubidas.isNotEmpty) {
      final lineas = [
        for (final f in nuevasSubidas.take(4))
          '${f['empresa']} +${numero((f['var'] as num).toDouble(), 1)} %: ${f['conclusion']} '
              '${f['decision']}'
      ];
      _avisar(
          c,
          nuevos,
          'escaneo',
          '${nombreMercado(m)}: ${nuevasSubidas.length == 1 ? 'sube con fuerza ${nuevasSubidas.first['empresa']}' : '${nuevasSubidas.length} valores suben con fuerza'}',
          '${lineas.join('\n')}${nuevasSubidas.length > 4 ? '\n... y ${nuevasSubidas.length - 4} más.' : ''}\n'
              'Análisis completo en la pestaña Foco, vista Escáner.');
      yaAvisados.addAll(nuevasSubidas.map((f) => f['simbolo'] as String));
      avisados[claveDia] = yaAvisados.toList();
    }
    final claveCierre = 'cierre|$claveDia';
    if (r['enCurso'] != true && avisados[claveCierre] != true) {
      _avisar(c, nuevos, 'escaneo', 'Cierre: ${nombreMercado(m)}',
          '${resumenDeCartera(c)}\n\n${r['conclusion']}');
      avisados[claveCierre] = true;
    }
    // Solo se guardan los últimos días
    if (avisados.length > 40) {
      final claves = avisados.keys.toList();
      for (final k in claves.take(avisados.length - 40)) {
        avisados.remove(k);
      }
    }
    al.guardarJson('avisados', avisados);
  }

  Map? _pruebaSubidas(Mercado m) =>
      (al.leerJson('entrenamiento_auto')?['subidasFuertes'] as Map?)?[m.name] as Map?;

  /// ¿Comprar subidas fuertes ha dado resultado positivo en el histórico de esa bolsa?
  bool _historicoFavorable(Mercado m) =>
      (((_pruebaSubidas(m)?['mediaPct']) as num?) ?? -1) > 0;

  /// Frase con el resultado histórico de comprar subidas fuertes en esa bolsa.
  String? _historicoSubidas(Mercado m, bool sobreMedia200) {
    final g = _pruebaSubidas(m)?[sobreMedia200 ? 'sobreMedia200' : 'bajoMedia200'] as Map?;
    if (g == null || ((g['operaciones'] as num?) ?? 0) < 30) return null;
    final media = (g['mediaPct'] as num).toDouble();
    return 'Dato histórico: desde 2005, comprar en esta bolsa subidas así '
        '(${sobreMedia200 ? 'por encima' : 'por debajo'} de la media de 200 sesiones) ha dado de '
        'media ${media >= 0 ? '+' : ''}${numero(media, 2)} % por operación, con un '
        '${numero((g['aciertosPct'] as num).toDouble(), 0)} % de aciertos en '
        '${g['operaciones']} operaciones.';
  }

  /// Compra por subida fuerte: en la cartera si estas compras ya han demostrado
  /// que funcionan; si no (o si la cartera está llena), en simulación.
  /// Devuelve 'cartera', 'simulacion' o null si no se ha comprado (como mucho,
  /// tres al día por bolsa).
  String? _comprarPorRuptura(Mercado m, Cartera c, Map<String, dynamic> f, Serie? indice,
      DateTime ahora, List<Aviso> nuevos) {
    final h = horaMercado(m, ahora);
    final clave = '${h.year}-${h.month}-${h.day}|${m.name}|ruptura';
    var hechas = c.intradia[clave] ?? 0;
    if (hechas >= 3) return null;
    final simbolo = f['simbolo'] as String;
    final ocupado = c.posiciones.any((p) => p.simbolo == simbolo) ||
        c.ordenes.any((o) => o.simbolo == simbolo) ||
        c.posicionesSombra.any((p) => p.simbolo == simbolo) ||
        c.ordenesSombra.any((o) => o.simbolo == simbolo);
    if (ocupado) return null;
    final usd = m == Mercado.eeuu;
    final moneda = usd ? r'$' : '€';
    final precio = (f['cierre'] as num).toDouble();
    final atr = (f['atr'] as num?)?.toDouble();
    if (atr == null || atr <= 0) return null;
    final entrada = redondearPrecio(precio * (1 + Riesgo.deslizamiento), usd: usd);
    final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
    final objetivo = redondearPrecio(
        entrada + Riesgo.ratioOtrasCompras * (entrada - stop),
        usd: usd);
    if (stop <= 0) return null;
    final cambio = usd ? c.cambioUsd : 1.0;
    if (cambio <= 0) return null;
    final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);
    final huecos = c.maxOperaciones - c.ocupadas;
    final enCartera = _historicoFavorable(m) &&
        c.rupturasProbadasEn(usd) &&
        huecos > 0 &&
        c.caja >= c.importePorOperacion * 0.5;
    final disponible =
        enCartera ? math.min(c.importePorOperacion, c.caja) : c.importePorOperacion;
    final acciones = (disponible * cambio / (entrada * (1 + comisionCompra))).floor();
    if (acciones <= 0) return null;
    final coste = acciones * entrada * (1 + comisionCompra) / cambio;

    // Condiciones de las reglas en este momento (para aprender de la operación)
    final s = al.leerReciente(simbolo);
    Map<String, bool> cond = {};
    if (s != null && s.velas.length > 1) {
      final ultimaFecha = s.velas.last.fecha;
      cond = condicionesEn(s, Indicadores.de(s), s.velas.length - 1,
              mercadoBajista: indice != null && mercadoBajistaEn(indice, ultimaFecha),
              liquidezMin: liquidezMinimaPara(c.importePorOperacion)) ??
          {};
    }
    final hoy = DateTime(h.year, h.month, h.day);
    final posicion = Posicion(
      simbolo: simbolo,
      empresa: nombreDe(simbolo),
      fechaSenal: hoy,
      fechaEntrada: hoy,
      entrada: entrada,
      stopInicial: stop,
      objetivo: objetivo,
      coste: coste,
      puntuacion: puntuar(cond, c.pesos),
      acciones: acciones,
      condiciones: cond,
      motivos: [
        '+ Subida fuerte: +${numero((f['var'] as num).toDouble(), 1)} % rompiendo el máximo de ayer con volumen',
        '${f['conclusion']}',
      ],
      stop: stop,
      ultimoPrecio: precio,
      moneda: usd ? 'USD' : 'EUR',
      cambioEntrada: cambio,
      ultimoCambio: cambio,
      intradia: true,
      ruptura: true,
      maxSesiones: Riesgo.sesionesRuptura,
      minimoEntrada: (f['minimo'] as num).toDouble(),
    );
    hechas++;
    c.intradia[clave] = hechas;
    if (enCartera) {
      c.caja -= coste;
      c.posiciones.add(posicion);
      _avisarEntrada(c, nuevos, posicion, ahora,
          forma: 'por subida fuerte',
          detalle: 'Stop loss ${fmtPrecio(stop, moneda)}, objetivo ${fmtPrecio(objetivo, moneda)}.\n'
              '${f['analisis']}\n${f['conclusion']}');
    } else {
      c.posicionesSombra.add(posicion); // en prueba: se simula fuera de la cartera
    }
    return enCartera ? 'cartera' : 'simulacion';
  }

  // -------------------------------------------------------------------------
  // 3 bis) Vigilante de noticias: lee la prensa, pone en el foco los valores
  //        afectados y simula compras con las noticias favorables
  // -------------------------------------------------------------------------
  /// (Para las pruebas.) Repasa las subidas fuertes de la última sesión cerrada de cada
  /// bolsa con los datos guardados y devuelve los avisos que salen.
  List<Aviso> probarEscapadas(Cartera c, DateTime ahora) {
    final nuevos = <Aviso>[];
    for (final m in Mercado.values) {
      _revisarEscapadas(m, c, ahora, nuevos);
    }
    return nuevos;
  }

  /// (Para las pruebas.) Los pasos de órdenes, posiciones y plan de compras con la
  /// hora que se le diga, con los datos guardados y sin usar la red.
  Future<List<Aviso>> probarOrdenes(Cartera c, DateTime ahora, {bool senales = false}) async {
    final nuevos = <Aviso>[];
    final series = <String, Serie>{};
    void cargar() {
      for (final s in {
        simboloIndice,
        simboloIndiceEeuu,
        ...c.ordenes.map((o) => o.simbolo),
        ...c.posiciones.map((p) => p.simbolo),
        ...c.ordenesSombra.map((o) => o.simbolo),
        ...c.posicionesSombra.map((p) => p.simbolo),
        ...c.reales.map((p) => p.simbolo),
      }) {
        final r = al.leerReciente(s);
        if (r != null && r.velas.isNotEmpty) series[s] = r;
      }
    }

    cargar();
    _ejecutarOrdenes(c, series, ahora, nuevos);
    _ejecutarOrdenes(c, series, ahora, nuevos, sombra: true);
    _gestionarPosiciones(c, series, ahora, nuevos);
    _gestionarPosiciones(c, series, ahora, nuevos, sombra: true);
    _gestionarPosiciones(c, series, ahora, nuevos, reales: true);
    _recordarVentasPendientes(c, ahora, nuevos);
    if (senales) {
      for (final m in Mercado.values) {
        await _generarSenales(m, c, series[indiceDe(m)], ahora, nuevos, <String, dynamic>{}, null,
            sinNoticias: true);
      }
      cargar();
      _ejecutarOrdenes(c, series, ahora, nuevos);
      _ejecutarOrdenes(c, series, ahora, nuevos, sombra: true);
    }
    for (final m in Mercado.values) {
      _comprasAlMomento(m, c, series, ahora, nuevos);
      _comprasAlMomento(m, c, series, ahora, nuevos, sombra: true);
    }
    return nuevos;
  }

  /// (Para las pruebas.) El paso de podcasts y vídeos con los canales dados a mano (id
  /// del podcast o del canal de YouTube -> contenido de su canal) y sin usar la red.
  /// [lista]: de quién son esos canales (si no se da, los de la app). Devuelve los
  /// avisos que genera.
  Future<List<Aviso>> probarPodcasts(Cartera c, DateTime ahora, Map<String, String> canales,
      {List<Podcast>? lista}) async {
    final nuevos = <Aviso>[];
    final estado = al.leerJson('estado') ?? <String, dynamic>{};
    await _escuchar(c, estado, ahora, nuevos, null, canalesDePrueba: canales, lista: lista);
    al.guardarJson('estado', estado);
    return nuevos;
  }

  // -------------------------------------------------------------------------
  // 3 ter) Podcasts de bolsa y canales de YouTube: lee sus canales, apunta de qué
  //        valores hablan y mide después qué hicieron esos valores
  // -------------------------------------------------------------------------
  Future<void> _escuchar(Cartera c, Map<String, dynamic> estado, DateTime ahora,
      List<Aviso> nuevos, Progreso? progreso,
      {Map<String, String>? canalesDePrueba, List<Podcast>? lista}) async {
    final ResumenEscucha r;
    try {
      r = await Escucha(al).ciclo(
          ahora: ahora, progreso: progreso, canalesDePrueba: canalesDePrueba, lista: lista);
      estado.remove('errorPodcasts');
    } catch (e) {
      // Un fallo leyendo podcasts no debe parar el resto del simulador
      estado['errorPodcasts'] = '$e';
      return;
    }
    if (r.lecciones.isNotEmpty) {
      c.anotar('podcasts', 'Qué pasó después de los podcasts', r.lecciones.take(8).join('\n'));
    }
    if (r.leccionesDeVideo.isNotEmpty) {
      c.anotar('podcasts', 'Qué pasó después de los vídeos de YouTube',
          r.leccionesDeVideo.take(8).join('\n'));
    }
    // Revisión mensual: podcasts que empiezo a seguir o dejo de seguir
    if (r.revision != null) c.anotar('podcasts', 'Podcasts nuevos', r.revision!);
    if (r.descubiertos.isNotEmpty || r.retirados.isNotEmpty) {
      final n = r.descubiertos.length;
      _avisar(
          c,
          nuevos,
          'podcasts',
          n == 0
              ? 'Podcasts: dejo de seguir ${r.retirados.length} que ya no publican'
              : (n == 1 ? 'Podcasts: empiezo a seguir uno nuevo' : 'Podcasts: empiezo a seguir $n nuevos'),
          [
            if (n > 0)
              'En la revisión mensual de los podcasts más escuchados he encontrado '
                  '${n == 1 ? 'uno que no seguía, que está activo y habla' : '$n que no seguía, que están activos y hablan'} '
                  'de los valores que analizo: '
                  '${r.descubiertos.map((p) => '${p.nombre} (${p.autor})').join('; ')}. '
                  'Desde hoy leo también sus episodios.',
            if (r.retirados.isNotEmpty)
              'Dejo de seguir, porque llevan dos meses sin publicar: ${r.retirados.join(', ')}.',
          ].join('\n'));
    }
    if (r.nuevos.isEmpty) return;

    // Aviso: episodios y vídeos nuevos que hablan de lo que tengo, de lo que voy a
    // comprar o de lo que el usuario ha comprado de verdad (de cada valor, como mucho
    // una vez al día)
    final mios = {
      ...c.posiciones.map((p) => p.simbolo),
      ...c.ordenes.map((o) => o.simbolo),
      ...c.reales.map((p) => p.simbolo),
    };
    if (mios.isEmpty) return;
    final hoy = '${ahora.year}-${ahora.month}-${ahora.day}';
    final avisados = Map<String, dynamic>.from((estado['podcastsAvisados'] as Map?) ?? const {})
      ..removeWhere((_, dia) => dia != hoy);
    final lineas = <String>[];
    final valores = <String>{};
    var dePodcast = false, deVideo = false;
    for (final e in r.nuevos) {
      final comunes = [
        for (final s in e.valores)
          if (mios.contains(s) && !avisados.containsKey(s)) s
      ];
      if (comunes.isEmpty) continue;
      valores.addAll(comunes);
      final video = esVideo(e.podcast);
      if (video) {
        deVideo = true;
      } else {
        dePodcast = true;
      }
      if (lineas.length < 5) {
        lineas.add('${comunes.map(nombreDe).join(', ')}: «${e.titulo}» '
            '(${r.nombres[e.podcast] ?? e.podcast}${video ? ', en YouTube' : ''}).');
      }
    }
    for (final s in valores) {
      avisados[s] = hoy;
    }
    estado['podcastsAvisados'] = avisados;
    if (valores.isEmpty) return;
    final quien = deVideo ? (dePodcast ? 'Podcasts y vídeos' : 'Vídeos') : 'Podcasts';
    final String comoLeo;
    if (!deVideo) {
      comoLeo = 'Leo el título y las notas de cada episodio, no el audio. En el archivo de estos '
          'podcasts, que nombren un valor no ha anticipado subidas: lo apunto y mido qué pasa '
          'después. Están en la pestaña Foco, vista Podcasts.';
    } else if (!dePodcast) {
      comoLeo = 'Leo el título y la descripción de cada vídeo; no lo veo ni oigo lo que se dice '
          'en él. Que nombren un valor no es una señal de compra: lo apunto y mido qué pasa '
          'después. Están en la pestaña Foco, vista Vídeos.';
    } else {
      comoLeo = 'Leo el título y las notas o la descripción; no oigo el audio ni veo el vídeo. '
          'En el archivo de los podcasts, que nombren un valor no ha anticipado subidas: lo '
          'apunto y mido qué pasa después. Están en la pestaña Foco, vistas Podcasts y Vídeos.';
    }
    _avisar(
        c,
        nuevos,
        'podcasts',
        valores.length == 1
            ? '$quien: hablan de ${nombreDe(valores.first)}'
            : '$quien: hablan de ${valores.length} valores tuyos',
        '${lineas.join('\n')}\n$comoLeo');
  }

  /// (Para las pruebas.) El paso de noticias con titulares dados a mano y sin
  /// usar la red. Devuelve los avisos que genera.
  Future<List<Aviso>> probarNoticias(Cartera c, DateTime ahora, List<Titular> titulares,
      {Map<String, Serie> series = const {}}) async {
    final nuevos = <Aviso>[];
    await _vigilar(c, series, <String, dynamic>{}, ahora, nuevos, null,
        titularesDePrueba: titulares);
    return nuevos;
  }

  Future<void> _vigilar(Cartera c, Map<String, Serie> series, Map<String, dynamic> estado,
      DateTime ahora, List<Aviso> nuevos, Progreso? progreso,
      {List<Titular>? titularesDePrueba}) async {
    final vig = Vigilancia(al);
    final ultima = (vig.leerTodo()['lectura'] as num?)?.toInt();
    // Las noticias se leen como mucho cada 9 minutos; el seguimiento, siempre
    final reciente = ultima != null &&
        ahora.millisecondsSinceEpoch - ultima < const Duration(minutes: 9).inMilliseconds;
    final ResumenVigilancia r;
    try {
      r = await vig.ciclo(
          ahora: ahora,
          soloSeguir: reciente && titularesDePrueba == null,
          progreso: progreso,
          titularesDePrueba: titularesDePrueba,
          refrescar: (simbolos) async {
            if (titularesDePrueba == null) await actualizarDatos(simbolos, maxCompletas: 5);
          });
      estado.remove('errorNoticias');
    } catch (e) {
      // Un fallo leyendo noticias no debe parar el resto del simulador
      estado['errorNoticias'] = '$e';
      return;
    }
    if (r.lecciones.isNotEmpty) {
      c.anotar('noticias', 'Qué pasó después de las noticias', r.lecciones.take(8).join('\n'));
    }
    if (r.nuevas.isEmpty) return;

    // Simulación de compra con las noticias favorables, recientes y con nombre propio
    final todas = Vigilancia.entradasDe(vig.leerTodo());
    for (final e in r.nuevas) {
      final fresca = ahora.difference(e.desde).inHours < 4;
      if (e.directa &&
          e.signo > 0 &&
          !e.ya &&
          e.fuerza >= 0.7 &&
          fresca &&
          e.entrada != null &&
          e.tipo != 'atencion') {
        // Si a la vez hay una noticia en contra del mismo valor, no se compra: la prensa
        // no se pone de acuerdo y no hay ventaja en adivinar quién tiene razón
        final contra = todas
            .where((x) =>
                x.simbolo == e.simbolo &&
                x.directa &&
                x.signo < 0 &&
                x.fuerza >= 0.5 &&
                !x.cerrada &&
                ahora.difference(x.ultima).inHours < 24)
            .toList();
        if (contra.isNotEmpty) {
          e.simulacion = 'No simulo la compra: a la vez hay una noticia en contra '
              '(${contra.first.nombre.toLowerCase()}).';
          continue;
        }
        try {
          e.simulacion = _comprarPorNoticia(e, c, ahora, nuevos);
        } catch (err) {
          e.simulacion = 'No he podido simular la compra ($err).';
        }
      }
    }

    // Noticias malas con nombre propio: se retiran las compras pendientes de ese valor y, si es
    // de las que en el histórico siguen cayendo (resultados peores, problemas graves de deuda),
    // se vende lo que se tenga sin esperar al stop
    for (final e in r.nuevas) {
      if (!e.directa || e.signo >= 0 || e.fuerza < 0.8) continue;
      if (ahora.difference(e.desde).inHours >= 8) continue;
      final titular = e.titulares.isEmpty ? '' : '${e.titulares.first['t']}';
      if (c.ordenes.any((o) => o.simbolo == e.simbolo)) {
        c.ordenes.removeWhere((o) => o.simbolo == e.simbolo);
        _avisar(c, nuevos, 'info', 'Retiro la orden de compra de ${e.empresa}',
            'Ha salido una noticia que le perjudica (${e.nombre.toLowerCase()}): «$titular».');
      }
      c.ordenesSombra.removeWhere((o) => o.simbolo == e.simbolo);
      if (!_malasQueSiguenCayendo.contains(e.tipo)) continue;
      final m = mercadoDeSimbolo(e.simbolo);
      if (!sesionAbierta(m, ahora)) continue; // con la bolsa cerrada manda el stop
      final s = al.leerReciente(e.simbolo);
      final h = horaMercado(m, ahora);
      final hoy = DateTime(h.year, h.month, h.day);
      if (s == null || s.velas.isEmpty || s.velas.last.fecha != hoy) continue;
      final precio = s.velas.last.cierre;
      for (final sombra in [false, true]) {
        final lista = sombra ? c.posicionesSombra : c.posiciones;
        for (final p in lista.where((p) => p.simbolo == e.simbolo).toList()) {
          p.ultimoPrecio = precio;
          _cerrar(c, p, precio, hoy, 'noticia negativa (${e.nombre.toLowerCase()})', series, nuevos,
              sombra: sombra);
          lista.remove(p);
        }
      }
    }

    // Avisos (como mucho 12 al día): lo más importante que entra en el foco
    final dia = '${ahora.year}-${ahora.month}-${ahora.day}';
    final cupo = ((estado['avisosFoco'] as Map?) ?? const {})['dia'] == dia
        ? (((estado['avisosFoco'] as Map)['n'] as num?) ?? 0).toInt()
        : 0;
    var usados = cupo;
    String marca(EntradaFoco e) =>
        e.signo > 0 ? 'le beneficia' : (e.signo < 0 ? 'le perjudica' : 'pendiente');
    final recientes = r.nuevas.where((e) => ahora.difference(e.desde).inHours < 8).toList();
    final destacadas = recientes
        .where((e) =>
            (e.directa && e.fuerza >= 0.7 && e.tipo != 'negocio' && e.tipo != 'directiva') ||
            (!e.directa && e.via != 'macro' && e.fuerza >= 0.35))
        .toList()
      ..sort((a, b) => b.fuerza.compareTo(a.fuerza));
    if (destacadas.isNotEmpty && usados < 12) {
      final nombres = destacadas.map((e) => e.empresa).toSet().toList();
      final titulo = nombres.length == 1
          ? 'En el foco: ${nombres.first} (${marca(destacadas.first)})'
          : 'En el foco: ${nombres.take(3).join(', ')}'
              '${nombres.length > 3 ? ' y ${nombres.length - 3} más' : ''}';
      final lineas = [
        for (final e in destacadas.take(4))
          '${e.empresa} — ${e.nombre} (${marca(e)}). '
              '«${e.titulares.isEmpty ? '' : e.titulares.first['t']}» '
              '(${e.medios.isEmpty ? '' : e.medios.first})'
              '${e.simulacion.isEmpty ? '' : '\n   ${e.simulacion}'}'
      ];
      _avisar(c, nuevos, 'foco', titulo,
          '${lineas.join('\n')}\nEl análisis de cada valor está en la pestaña Foco.');
      usados++;
      for (final e in destacadas) {
        e.avisada = true;
      }
    }
    // Factores generales (tipos, petróleo, aranceles): un solo aviso por factor
    final macro = <String, List<EntradaFoco>>{};
    for (final e in recientes.where((e) => e.via == 'macro')) {
      (macro[e.tipo] ??= []).add(e);
    }
    macro.forEach((tipo, lista) {
      if (usados >= 12) return;
      final favor = lista.where((e) => e.signo > 0).map((e) => e.empresa).take(6).join(', ');
      final contra = lista.where((e) => e.signo < 0).map((e) => e.empresa).take(6).join(', ');
      _avisar(
          c,
          nuevos,
          'foco',
          lista.first.nombre,
          '«${lista.first.titulares.isEmpty ? '' : lista.first.titulares.first['t']}» '
              '(${lista.first.medios.isEmpty ? '' : lista.first.medios.first}).'
              '${favor.isEmpty ? '' : '\nSuele beneficiar a: $favor.'}'
              '${contra.isEmpty ? '' : '\nSuele perjudicar a: $contra.'}');
      usados++;
      for (final e in lista) {
        e.avisada = true;
      }
    });
    estado['avisosFoco'] = {'dia': dia, 'n': usados};
    vig.anotar(r.nuevas);
  }

  /// Simula una compra por una noticia favorable. Con la bolsa abierta compra
  /// al precio del momento; con la bolsa cerrada deja una orden limitada para
  /// la próxima sesión al precio que tenía al salir la noticia (si abre por
  /// encima y no vuelve, no se persigue). Estas compras van fuera de la
  /// cartera hasta que demuestren que funcionan. Devuelve qué ha hecho.
  String _comprarPorNoticia(EntradaFoco e, Cartera c, DateTime ahora, List<Aviso> nuevos) {
    final simbolo = e.simbolo;
    final m = mercadoDeSimbolo(simbolo);
    final ocupado = c.posiciones.any((p) => p.simbolo == simbolo) ||
        c.ordenes.any((o) => o.simbolo == simbolo) ||
        c.posicionesSombra.any((p) => p.simbolo == simbolo) ||
        c.ordenesSombra.any((o) => o.simbolo == simbolo);
    if (ocupado) return 'Ya lo tengo o tengo una orden: no hago otra compra.';
    final s = al.leerReciente(simbolo);
    if (s == null || s.velas.length < 30) return 'Sin datos suficientes para simular la compra.';
    final i = s.velas.length - 1;
    final ind = Indicadores.de(s);
    final atr = ind.atr14[i - 1] ?? ind.atr14[i];
    final precio = s.velas[i].cierre;
    if (atr == null || atr <= 0) return 'Sin datos de volatilidad: no simulo la compra.';
    if (precio < precioMinimo) return 'Cotiza demasiado bajo: no simulo la compra.';
    final liqMin = liquidezMinimaPara(c.importePorOperacion);
    if ((ind.liquidez20[i - 1] ?? 0) < liqMin) {
      return 'Se negocia poco para mi importe por operación: no simulo la compra.';
    }
    final h = horaMercado(m, ahora);
    final clave = '${h.year}-${h.month}-${h.day}|noticia';
    final hechas = c.intradia[clave] ?? 0;
    if (hechas >= 4) return 'Hoy ya he simulado cuatro compras por noticias: no hago más.';
    final usd = m == Mercado.eeuu;
    final moneda = usd ? r'$' : '€';
    final cambio = usd ? c.cambioUsd : 1.0;
    if (cambio <= 0) return 'Sin tipo de cambio: no simulo la compra.';
    final indice = al.leerReciente(indiceDe(m));
    final cond = condicionesEn(s, ind, i,
            mercadoBajista: indice != null && mercadoBajistaEn(indice, s.velas[i].fecha),
            liquidezMin: liqMin) ??
        <String, bool>{};
    final titular = e.titulares.isEmpty ? '' : (e.titulares.first['t'] as String? ?? '');
    final motivosCompra = [
      '+ Noticia: ${e.nombre}',
      if (titular.isNotEmpty) '«$titular»',
      ...motivos(cond, c.pesos),
    ];
    final hoy = DateTime(h.year, h.month, h.day);
    final comisionCompra = Riesgo.comision + (usd ? Riesgo.comisionCambio : 0);

    if (franjaIntradia(m, ahora) && s.velas[i].fecha == hoy) {
      // Bolsa abierta: compra al precio del momento
      final entrada = redondearPrecio(precio * (1 + Riesgo.deslizamiento), usd: usd);
      final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
      if (stop <= 0) return 'No simulo la compra: el stop quedaría en cero.';
      final objetivo = redondearPrecio(
          entrada + Riesgo.ratioOtrasCompras * (entrada - stop),
          usd: usd);
      final huecos = c.maxOperaciones - c.ocupadas;
      final enCartera =
          c.noticiasProbadas && huecos > 0 && c.caja >= c.importePorOperacion * 0.5;
      final disponible =
          enCartera ? math.min(c.importePorOperacion, c.caja) : c.importePorOperacion;
      final acciones = (disponible * cambio / (entrada * (1 + comisionCompra))).floor();
      if (acciones <= 0) return 'El importe por operación no da para una acción.';
      final coste = acciones * entrada * (1 + comisionCompra) / cambio;
      final posicion = Posicion(
        simbolo: simbolo,
        empresa: nombreDe(simbolo),
        fechaSenal: hoy,
        fechaEntrada: hoy,
        entrada: entrada,
        stopInicial: stop,
        objetivo: objetivo,
        coste: coste,
        puntuacion: puntuar(cond, c.pesos),
        acciones: acciones,
        condiciones: cond,
        motivos: motivosCompra,
        stop: stop,
        ultimoPrecio: precio,
        moneda: usd ? 'USD' : 'EUR',
        cambioEntrada: cambio,
        ultimoCambio: cambio,
        intradia: true,
        origen: 'noticia',
        minimoEntrada: s.velas[i].minimo,
        maxSesiones: _sesionesNoticia,
      );
      c.intradia[clave] = hechas + 1;
      final plan = 'a ${fmtPrecio(entrada, moneda)} (stop ${fmtPrecio(stop, moneda)}, '
          'objetivo ${fmtPrecio(objetivo, moneda)})';
      if (enCartera) {
        c.caja -= coste;
        c.posiciones.add(posicion);
        _avisarEntrada(c, nuevos, posicion, ahora,
            forma: 'por una noticia',
            detalle: '${e.nombre}: «$titular». Stop loss ${fmtPrecio(stop, moneda)}, objetivo '
                '${fmtPrecio(objetivo, moneda)}.');
        return 'La he comprado para la cartera $plan.';
      }
      c.posicionesSombra.add(posicion);
      return 'La he comprado en simulación $plan y la venderé, como muy tarde, al cierre de la '
          'próxima sesión. Las compras por noticias están en prueba: pasarán a la cartera cuando '
          'demuestren que funcionan.';
    }

    // Bolsa cerrada: orden limitada para la próxima sesión
    final entrada = redondearPrecio(precio, usd: usd);
    final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
    if (stop <= 0) return 'No simulo la compra: el stop quedaría en cero.';
    final objetivo = redondearPrecio(
        entrada + Riesgo.ratioOtrasCompras * (entrada - stop),
        usd: usd);
    // La orden vale para la primera sesión que quede por delante (la de hoy, desde
    // ahora, si ya ha empezado y no está a punto de cerrar)
    final completa = velaCompletaEn(m, s.velas[i].fecha, ahora);
    final sesion =
        sesionDeLaOrden(m, completa || i == 0 ? s.velas[i].fecha : s.velas[i - 1].fecha, ahora);
    c.ordenesSombra.add(Orden(
      simbolo: simbolo,
      empresa: nombreDe(simbolo),
      fechaSenal: s.velas[i].fecha,
      validaDesde: sesion,
      creada: ahora,
      minimoVisto: s.velas[i].fecha == sesion ? s.velas[i].minimo : null,
      atr: atr,
      puntuacion: puntuar(cond, c.pesos),
      precioReferencia: precio,
      entrada: entrada,
      stop: stop,
      objetivo: objetivo,
      condiciones: cond,
      motivos: motivosCompra,
      origen: 'noticia',
    ));
    c.intradia[clave] = hechas + 1;
    return 'Orden de compra en simulación para ${nombreSesion(m, sesion, ahora)}: limitada a '
        '${fmtPrecio(entrada, moneda)} (si abre por encima y no vuelve, no se persigue), stop '
        '${fmtPrecio(stop, moneda)}, objetivo ${fmtPrecio(objetivo, moneda)}; si se compra, se '
        'vende como muy tarde al cierre de la sesión siguiente.';
  }

  // -------------------------------------------------------------------------
  // 3 bis) Oportunidades que se escaparon: repaso de cada sesión cerrada
  // -------------------------------------------------------------------------

  /// Tras el cierre de una bolsa (una vez por sesión): mira qué valores han subido con
  /// fuerza sin que los tuviera y por qué (los descarté, tenía orden y no entró, no
  /// los analizo...), y lo mismo con los que han caído, para comparar.
  void _revisarEscapadas(Mercado m, Cartera c, DateTime ahora, List<Aviso> nuevos) {
    final indice = al.leerReciente(indiceDe(m));
    if (indice == null || indice.velas.length < 3) return;
    // La última sesión cerrada: la de hoy si ya ha terminado; si no, la anterior (por si
    // no se repasó en su momento)
    var iSes = indice.velas.length - 1;
    if (!velaCompletaEn(m, indice.velas[iSes].fecha, ahora)) iSes--;
    final sesion = indice.velas[iSes].fecha;
    final previo = al.leerJson('escapadas_${m.name}');
    if ((previo?['sesion'] as num?)?.toInt() == sesion.millisecondsSinceEpoch) return;

    // Lo que tenía durante esa sesión (comprado antes o ese mismo día)
    bool dentro(DateTime entrada, DateTime? salida) =>
        !entrada.isAfter(sesion) && (salida == null || !salida.isBefore(sesion));
    final enCartera = {
      for (final p in c.posiciones)
        if (dentro(p.fechaEntrada, null)) p.simbolo,
      for (final o in c.operaciones)
        if (dentro(o.fechaEntrada, o.fechaSalida)) o.simbolo,
    };
    final fuera = {
      for (final p in c.posicionesSombra)
        if (dentro(p.fechaEntrada, null)) p.simbolo,
      for (final o in c.operacionesSombra)
        if (dentro(o.fechaEntrada, o.fechaSalida)) o.simbolo,
    };
    final compradasEseDia = {
      for (final p in [...c.posiciones, ...c.posicionesSombra])
        if (p.fechaEntrada == sesion) p.simbolo,
      for (final o in [...c.operaciones, ...c.operacionesSombra])
        if (o.fechaEntrada == sesion) o.simbolo,
    };
    Map? plan;
    for (final p in (al.leerJson('plan_${m.name}')?['planes'] as List?) ?? const []) {
      if (p is Map && p['sesion'] == sesion.millisecondsSinceEpoch) plan = p;
    }
    // El ranking que se hizo con el cierre anterior: normalmente ya está apartado como
    // «anterior»; si todavía no se ha hecho el de hoy, es el actual
    final vispera = indice.velas[iSes - 1].fecha.millisecondsSinceEpoch;
    Map<String, dynamic>? rankingDeLaVispera;
    for (final nombre in ['${archivoRanking(m)}_anterior', archivoRanking(m)]) {
      final j = al.leerJson(nombre);
      if ((j?['fecha'] as num?)?.toInt() == vispera) rankingDeLaVispera = j;
    }
    // Noticias a favor que ya estaban en el foco antes de que abriera esa sesión
    final apertura = sesion.add(Duration(hours: m == Mercado.espana ? 9 : 15));
    final noticias = <String, String>{
      for (final e in Vigilancia(al).entradas())
        if (e.signo > 0 && mercadoDeSimbolo(e.simbolo) == m && e.desde.isBefore(apertura))
          e.simbolo: e.nombre,
    };
    final r = revisarEscapadas(
      mercado: m,
      simbolos: valoresDe(m).keys,
      leer: al.leerReciente,
      indice: indice,
      sesion: sesion,
      pesos: c.pesos,
      umbral: c.umbral,
      retroceso: c.retroceso,
      liquidezMin: liquidezMinimaPara(c.importePorOperacion),
      compraAlMomento: c.compraAlMomento,
      enCartera: enCartera,
      fueraDeCartera: fuera,
      compradasEnSesion: compradasEseDia,
      ahora: ahora,
      rankingPrevio: rankingDeLaVispera,
      plan: plan == null ? null : Map<String, dynamic>.from(plan),
      radarPrevio: al.leerJson('radar_${m.name}'),
      escaneo: al.leerJson('escaneo_${m.name}'),
      noticias: noticias,
    );
    if (r['error'] != null) return;
    // Con los datos de la sesión a medias no se repasa: se vuelve a intentar después
    if ((r['conSesion'] as int) * 10 < (r['conDatos'] as int) * 7) return;

    // Las últimas 30 sesiones, para ver qué causas se repiten
    final ultimas = [
      {
        'sesion': r['sesion'],
        'total': r['total'],
        'cogidas': r['cogidas'],
        'escapadas': r['escapadas'],
        'caidas': r['caidas'],
        'cuenta': r['cuenta'],
        'cuentaCaidas': r['cuentaCaidas'],
        'motivos': r['motivos'],
        'motivosCaidas': r['motivosCaidas'],
      },
      ...((previo?['ultimas'] as List?) ?? const []).take(29),
    ];
    r['ultimas'] = ultimas;
    al.guardarJson('escapadas_${m.name}', r);

    final subidas = (r['subidas'] as List).cast<Map<String, dynamic>>();
    final escapadas = subidas.where((f) => f['causa'] != 'cogida').toList();
    if (subidas.isEmpty) return;
    final lineas = [
      for (final f in escapadas.take(4))
        '${f['empresa']} +${numero((f['var'] as num).toDouble(), 1)} %: ${f['titulo']}'
    ];
    _avisar(
        c,
        nuevos,
        'escapadas',
        escapadas.isEmpty
            ? '${nombreMercado(m)}: tenía las subidas fuertes de la sesión'
            : '${nombreMercado(m)}: ${escapadas.length == 1 ? 'se me escapó una subida' : 'se me escaparon ${escapadas.length} subidas'}',
        'Sesión del ${fmtFecha(sesion)}. ${r['resumen']}'
            '${lineas.isEmpty ? '' : '\n${lineas.join('\n')}'}'
            '${escapadas.length > 4 ? '\n... y ${escapadas.length - 4} más.' : ''}'
            '\nEl detalle de cada una, en la pestaña Foco, vista Escapadas.');

    // Al diario de aprendizaje, con lo que se repite en las últimas sesiones
    final acumulado = acumularEscapadas(ultimas);
    final sube = (acumulado['subidas'] as Map).cast<String, int>();
    final cae = (acumulado['caidas'] as Map).cast<String, int>();
    String par(String causa) => '${sube[causa] ?? 0} subieron con fuerza y ${cae[causa] ?? 0} '
        'cayeron con fuerza';
    final conclusion = conclusionDeEscapadas(acumulado);
    c.anotar(
        'escapadas',
        'Subidas que no tenía: ${nombreMercado(m)}',
        'Sesión del ${fmtFecha(sesion)}. ${r['resumen']}\n'
            '${sesionesRepasadas(acumulado['sesiones'] as int)}: de lo que descarté por '
            'puntuación, ${par('descartada')}; de lo que tenía con orden o señal sin entrar, '
            '${par('orden')}; de lo que no analizo, ${par('filtro')}. Un descarte solo es un '
            'error si deja fuera más subidas que caídas.'
            '${conclusion.isEmpty ? '' : '\n$conclusion'}');
  }

  // -------------------------------------------------------------------------
  // 3 ter) Radar de movimientos fuertes para la próxima sesión
  // -------------------------------------------------------------------------

  /// Tras el cierre de una bolsa: comprueba el radar de la víspera con lo que
  /// ha pasado y calcula el de la sesión siguiente.
  void _radar(Mercado m, Cartera c, DateTime ahora, List<Aviso> nuevos) {
    final modelo = al.leerJson('radar_modelo_${m.name}');
    if (modelo == null) return;
    final indice = al.leerReciente(indiceDe(m));
    if (indice == null || indice.velas.isEmpty) return;
    final ultima = indice.velas.last.fecha;
    if (!velaCompletaEn(m, ultima, ahora)) return; // con la sesión abierta no se toca
    final previo = al.leerJson('radar_${m.name}');
    if (previo != null && (previo['dia'] as num?)?.toInt() == diaRadar(ultima)) return;

    // 1) ¿Qué pasó con lo que avisé ayer?
    if (previo != null && previo['comprobado'] != true) {
      final marcador = al.leerJson('radar_marcador_${m.name}') ?? <String, dynamic>{};
      final filas = comprobarRadar(
          prediccion: previo,
          leer: al.leerReciente,
          velaCompleta: (f) => velaCompletaEn(m, f, ahora),
          marcador: marcador);
      if (filas != null) {
        final ultimos = ((marcador['ultimos'] as List?) ?? const []).toList();
        ultimos.insert(0, {
          'dia': previo['dia'],
          'filas': [
            for (final f in filas.take(5))
              {
                'simbolo': f['simbolo'],
                'empresa': f['empresa'],
                'pSube': f['pSube'],
                'pCae': f['pCae'],
                'resultado': f['resultado'],
              }
          ],
        });
        if (ultimos.length > 15) ultimos.removeRange(15, ultimos.length);
        marcador['ultimos'] = ultimos;
        al.guardarJson('radar_marcador_${m.name}', marcador);
        // Para no contarlo dos veces si hoy no se pudiera calcular el radar nuevo
        previo['comprobado'] = true;
        al.guardarJson('radar_${m.name}', previo);
        final top = filas.take(3).toList();
        final movidos = top.where((f) => (f['resultado'] as double).abs() >= 3).length;
        c.anotar(
            'radar',
            'Radar de movimientos fuertes: ${nombreMercado(m)}',
            'De los 3 valores que señalé, $movidos se han movido un 3 % o más: '
                '${top.map((f) => '${f['empresa']} ${pct(f['resultado'] as double)}').join(', ')}. '
                'En total llevo ${marcador['topN']} señalados: '
                '${marcador['topSube']} subieron un 3 % o más y ${marcador['topCae']} cayeron un 3 % o más.');
      }
    }

    // 2) Radar para la próxima sesión
    final r = predecirRadar(mercado: m, modelo: modelo, leer: al.leerReciente, indice: indice);
    if (r == null) return;
    if ((r['dia'] as num).toInt() != diaRadar(ultima)) return; // faltan datos de la última sesión
    al.guardarJson('radar_${m.name}', r);
    final lista = (r['lista'] as List).cast<Map<String, dynamic>>();
    if (lista.isEmpty) return;
    final foco = {
      for (final e in Vigilancia(al).entradas().where((e) => !e.cerrada && e.signo != 0))
        e.simbolo: e
    };
    final lineas = [
      for (final f in lista.take(3))
        '${f['empresa']}: subida del 3 % o más ${numero((f['pSube'] as num).toDouble(), 0)} %, '
            'caída del 3 % o más ${numero((f['pCae'] as num).toDouble(), 0)} %'
            '${f['normalSube'] == null ? '' : ' (lo normal en él: ${numero((f['normalSube'] as num).toDouble(), 0)} % y ${numero(((f['normalCae'] as num?) ?? 0).toDouble(), 0)} %)'}'
            '${foco[f['simbolo']] == null ? '' : '. En el foco: ${foco[f['simbolo']]!.nombre.toLowerCase()} (${foco[f['simbolo']]!.signo > 0 ? 'le beneficia' : 'le perjudica'})'}.'
    ];
    _avisar(
        c,
        nuevos,
        'radar',
        'Radar para ${nombreSesion(m, sesionDeLaOrden(m, ultima, ahora), ahora)}: ${nombreMercado(m)}',
        'Valores con más papeletas de moverse con fuerza:\n${lineas.join('\n')}\n'
            'El radar acierta con el tamaño del movimiento, no con la dirección: la dirección '
            'hay que buscarla en las noticias (pestaña Foco).');
  }

  /// Entrena el radar de cada bolsa si no lo tiene o tiene más de 6 días.
  Future<void> entrenarRadarSiToca({Progreso? progreso, bool forzar = false}) async {
    for (final m in Mercado.values) {
      final previo = al.leerJson('radar_modelo_${m.name}');
      final fecha = (previo?['fecha'] as num?)?.toInt();
      if (!forzar &&
          fecha != null &&
          DateTime.now().millisecondsSinceEpoch - fecha < const Duration(days: 6).inMilliseconds) {
        continue;
      }
      progreso?.call('Entrenando el radar de movimientos fuertes: ${nombreMercado(m)}...');
      try {
        final r = await ejecutarRadar({'ruta': al.ruta, 'mercado': m.name});
        if (r['error'] == null) al.guardarJson('radar_modelo_${m.name}', r);
      } catch (_) {}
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
      List<Aviso> nuevos, Map<String, dynamic> vistas, Progreso? progreso,
      {bool sinNoticias = false}) async {
    if (ref == null || ref.velas.isEmpty) return;
    var iRef = ref.velas.length - 1;
    if (!velaCompletaEn(mercado, ref.velas[iRef].fecha, ahora)) iRef--;
    if (iRef < 0) return;
    final fechaRef = ref.velas[iRef].fecha;
    if (ultimaSenalDe(c, mercado) == fechaRef) return;

    // Las órdenes valen para la primera sesión tras ese cierre. Si ya está en marcha,
    // valen desde ahora (no se dejan para mañana: la señal llegaría con más de un día
    // de retraso). Y si está a punto de cerrar, no se pone nada: en unos minutos llega
    // el análisis del cierre de hoy, que es el que vale para mañana.
    final sesion = sesionDeLaOrden(mercado, fechaRef, ahora);
    if (sesionEnMarcha(mercado, ahora) && sesion != fechaSesion(mercado, ahora)) return;
    final tardia = puestaConLaSesionEmpezada(mercado, ahora, sesion);

    final usd = mercado == Mercado.eeuu;
    final etiqueta = nombreMercado(mercado);
    final bajista = mercadoBajistaEn(ref, fechaRef);

    // Órdenes calculadas con una sesión anterior que siguen sin ejecutarse: se
    // retiran, porque ahora hay un análisis más reciente.
    bool obsoleta(Orden o) =>
        mercadoDeSimbolo(o.simbolo) == mercado && o.fechaSenal.isBefore(fechaRef);
    for (final o in c.ordenes.where(obsoleta).toList()) {
      _avisar(c, nuevos, 'info', 'Retiro la orden de compra de ${o.empresa}',
          'Se calculó con el cierre del ${fmtFecha(o.fechaSenal)} y ya hay un análisis más reciente.');
    }
    c.ordenes.removeWhere(obsoleta);
    c.ordenesSombra.removeWhere(obsoleta);

    // Análisis técnico de todos los valores, de uno en uno (poca memoria)
    final analisis = <Map<String, dynamic>>[];
    final simbolos = valoresDe(mercado).keys.toList();
    var conDatos = 0, conSesion = 0;
    for (var k = 0; k < simbolos.length; k++) {
      final simbolo = simbolos[k];
      if (k % 10 == 0) {
        progreso?.call('$etiqueta: analizando ${k + 1} de ${simbolos.length} valores...');
      }
      final s = al.leerReciente(simbolo);
      if (s == null) continue;
      conDatos++;
      final i = s.indiceDe(fechaRef);
      if (i < 1) continue;
      conSesion++;
      final ind = Indicadores.de(s);
      final cond = condicionesEn(s, ind, i,
          mercadoBajista: bajista, liquidezMin: liquidezMinimaPara(c.importePorOperacion));
      if (cond == null) continue;
      final div = infoDividendo(s, referencia: ahora);
      // Con la sesión ya en marcha: el mínimo que lleva hoy, para no contar después
      // como compra una bajada anterior a la orden
      final hoyV = i + 1 < s.velas.length ? s.velas[i + 1] : null;
      analisis.add({
        'minHoy': hoyV != null && hoyV.fecha == sesion ? hoyV.minimo : null,
        'precioHoy': hoyV != null && hoyV.fecha == sesion ? hoyV.cierre : null,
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
    // Si a muchos valores les falta todavía esa sesión (Yahoo a veces tarda en darla), no
    // se hace el plan con los datos a medias: se vuelve a intentar en el próximo análisis.
    if (conSesion * 10 < conDatos * 7) return;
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
      if (sinNoticias) break;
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

    // Ranking para la pantalla de oportunidades. El anterior se conserva: al cerrar la
    // sesión siguiente sirve para repasar por qué descarté lo que luego subió.
    final rankingViejo = al.leerJson(archivoRanking(mercado));
    if (rankingViejo != null &&
        (rankingViejo['fecha'] as num?)?.toInt() != fechaRef.millisecondsSinceEpoch) {
      al.guardarJson('${archivoRanking(mercado)}_anterior', rankingViejo);
    }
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

    // Antes de elegir: lo que ha perdido fuerza deja sitio a lo que la tiene
    _medirRotaciones(c, mercado);
    _rotar(c, mercado, analisis, ahora, nuevos, tras: fechaRef);

    // Selección de compras (los huecos son comunes a las dos bolsas)
    final enCartera = c.posiciones.map((p) => p.simbolo).toSet();
    final huecos = c.maxOperaciones - c.ocupadas;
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
      // Con la sesión en marcha: si el precio ya ha perdido el stop previsto, no hay orden
      final precioHoy = a['precioHoy'] as double?;
      if (tardia && precioHoy != null && precioHoy <= prevision.stop) continue;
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
        creada: ahora,
        minimoVisto: tardia ? a['minHoy'] as double? : null,
      );
      c.ordenes.add(o);
      final plan = o.planPrevisto;
      // Repaso de escenarios: qué hizo este valor otras veces que pasó algo gordo
      o.escenarios = repasoDe(o.simbolo, plan.riesgoPct, ahora: ahora);
      final repaso = resumenDeEscenarios(o.escenarios);
      final moneda = monedaDe(o.simbolo);
      final cambio = usd ? (c.cambioUsd > 0 ? c.cambioUsd : 1.0) : 1.0;
      final acciones = (c.importePorOperacion * cambio / plan.entrada).floor();
      final importeEur = acciones * plan.entrada / cambio;
      final divFecha = a['divFecha'] as int?;
      final divRent = a['divRent'] as double;
      final validez = tardia
          ? '(orden limitada, válida desde ahora, las ${_horaMin(ahora)}, hasta el cierre de la '
              'sesión $deSesion). El cierre del ${fmtFecha(fechaRef)} lo he analizado con la '
              'sesión ya empezada: la orden no se deja para otro día, pero solo cuenta si el '
              'precio baja hasta ahí a partir de este momento'
          : '(orden limitada, válida solo para la sesión $deSesion, que abre a las $hora hora '
              'española)';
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
              '$validez. El último cierre fue ${fmtPrecio(cierre, moneda)}: si no baja '
              'hasta mi precio (−${pct(o.retrocesoPct)}), no compro. '
              'Serían ${euros(importeEur)}'
              '${usd ? ' (unos ${numero(acciones * plan.entrada, 0)} \$)' : ''}. '
              'Stop loss ${fmtPrecio(plan.stop, moneda)} (−${pct(plan.riesgoPct)}). '
              'Objetivo ${fmtPrecio(plan.objetivo, moneda)} (+${pct(plan.beneficioPct)}). '
              'Puntuación ${o.puntuacion.toStringAsFixed(1)}.$textoDiv\n'
              '${o.motivos.join('\n')}'
              '${repaso.isEmpty ? '' : '\nRepaso de escenarios (qué hizo otras veces en 20 sesiones). $repaso'}');
    }
    if (elegidos.isEmpty && huecos > 0) {
      final mejor = analisis.first;
      _avisar(
          c,
          nuevos,
          'info',
          '$etiqueta: ${nombreSesion(mercado, sesion, ahora)} no compro nada',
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
        final precioHoy = a['precioHoy'] as double?;
        if (tardia && precioHoy != null && precioHoy <= prevision.stop) continue;
        final cond = a['cond'] as Map<String, bool>;
        c.ordenesSombra.add(Orden(
          simbolo: a['simbolo'] as String,
          empresa: a['empresa'] as String,
          fechaSenal: fechaRef,
          validaDesde: sesion,
          creada: ahora,
          minimoVisto: tardia ? a['minHoy'] as double? : null,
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

    // Apunte de lo que se ha puesto para esa sesión (para el repaso de escapadas)
    final planes = ((al.leerJson('plan_${mercado.name}')?['planes'] as List?) ?? const [])
        .where((p) => p is Map && p['sesion'] != sesion.millisecondsSinceEpoch)
        .take(3)
        .toList();
    al.guardarJson('plan_${mercado.name}', {
      'planes': [
        {
          'sesion': sesion.millisecondsSinceEpoch,
          'fechaSenal': fechaRef.millisecondsSinceEpoch,
          'huecos': math.max(0, huecos),
          'ordenes': [
            for (final o in c.ordenes)
              if (mercadoDeSimbolo(o.simbolo) == mercado && o.fechaSenal == fechaRef)
                {'simbolo': o.simbolo, 'entrada': o.entrada, 'stop': o.stop}
          ],
        },
        ...planes,
      ],
    });

    if (mercado == Mercado.espana) {
      c.ultimaSenal = fechaRef;
    } else {
      c.ultimaSenalEeuu = fechaRef;
    }
  }

  // -------------------------------------------------------------------------
  // Diario de aprendizaje
  // -------------------------------------------------------------------------
  void _anotarAprendizaje(Cartera c, Map<String, double> pesosAntes, double umbralAntes,
      double retrocesoAntes, int ejecutadasAntes, int noEjecutadasAntes) {
    final partes = <String>[];
    final n = _cerradas.length;
    if (n > 0) {
      // Las de la cartera (las que salen en Historial) y, aparte, las simulaciones extra
      void resumir(List<Operacion> ops, String una, String varias, String donde) {
        if (ops.isEmpty) return;
        final aciertos = ops.where((o) => o.acierto).length;
        final fallos = ops.length - aciertos;
        final detalle = ops
            .map((o) =>
                '${o.empresa} ${o.resultadoPct >= 0 ? '+' : ''}${numero(o.resultadoPct, 1)} %')
            .join(', ');
        partes.add('He cerrado ${ops.length} ${ops.length == 1 ? una : varias} ($detalle): '
            '$aciertos ${aciertos == 1 ? 'acierto' : 'aciertos'} y '
            '$fallos ${fallos == 1 ? 'fallo' : 'fallos'}. $donde');
      }

      resumir([
        for (final o in _cerradas)
          if (!_cerradasExtra.contains(o)) o
      ], 'operación de la cartera', 'operaciones de la cartera', 'Están en Historial.');
      resumir([
        for (final o in _cerradas)
          if (_cerradasExtra.contains(o)) o
      ], 'simulación extra', 'simulaciones extra',
          'No son de la cartera ni salen en Historial: están en Simulaciones.');
      for (final o in _cerradas.take(3)) {
        partes.add('${o.empresa}: ${o.leccion}');
      }
    }
    final cambios = Aprendizaje.cambiosDePesos(pesosAntes, c.pesos, minimo: 0.001);
    if (cambios.isNotEmpty) partes.add('${cambios.join('. ')}.');
    if ((c.umbral - umbralAntes).abs() >= 0.01) {
      partes.add('Umbral de compra: ${numero(umbralAntes, 2)} → ${numero(c.umbral, 2)} '
          '(${c.umbral > umbralAntes ? 'más exigente' : 'menos exigente'}).');
    }
    final ejecutadas = c.ordenesEjecutadas + c.sombraEjecutadas - ejecutadasAntes;
    final noEjecutadas = c.ordenesNoEjecutadas + c.sombraNoEjecutadas - noEjecutadasAntes;
    if (ejecutadas + noEjecutadas > 0) {
      final antes = (c.retroceso - retrocesoAntes).abs() >= 0.001
          ? ' (antes ${numero(retrocesoAntes, 2)})'
          : '';
      partes.add('Previsiones de precio de compra: se han cumplido $ejecutadas de '
          '${ejecutadas + noEjecutadas}. Ahora pongo las órdenes a cierre − '
          '${numero(c.retroceso, 2)} × ATR$antes.');
    }
    if (partes.isEmpty) return;
    c.anotar(
        'operaciones',
        n == 0
            ? 'Previsiones de entrada revisadas'
            : (_cerradasExtra.isEmpty
                ? 'Aprendido de $n ${n == 1 ? 'operación' : 'operaciones'}'
                : (_cerradasExtra.length == n
                    ? 'Aprendido de $n ${n == 1 ? 'simulación extra' : 'simulaciones extra'}'
                    : 'Aprendido de ${n - _cerradasExtra.length} de la cartera y '
                        '${_cerradasExtra.length} ${_cerradasExtra.length == 1 ? 'simulación extra' : 'simulaciones extra'}')),
        partes.join('\n'));
  }

  // -------------------------------------------------------------------------
  // Entrenamiento automático con el histórico (una vez al día)
  // -------------------------------------------------------------------------

  /// ¿Toca entrenar? Una vez al día tras el cierre de Nueva York, o en cuanto
  /// se abra la app si lleva más de 12 horas sin hacerlo.
  bool entrenamientoPendiente(DateTime ahora, {bool alAbrir = false}) {
    // Si el último intento falló (por ejemplo, sin datos), no se repite hasta pasadas 3 horas
    final intento = (al.leerJson('entrenamiento_intento')?['fecha'] as num?)?.toInt();
    if (intento != null &&
        ahora.millisecondsSinceEpoch - intento < const Duration(hours: 3).inMilliseconds) {
      return false;
    }
    final u = cargarCartera().ultimoEntrenamiento;
    if (u == null) return true;
    // Tras actualizar a una versión que cambia las reglas, el repaso se repite cuanto
    // antes: el anterior medía (y aprendía con) otras reglas
    final hecho = al.leerJson('entrenamiento_auto');
    if (hecho != null && (hecho['reglas'] as num?)?.toInt() != versionDeReglas) return true;
    final horas = ahora.difference(u).inHours;
    if (alAbrir) return horas >= 12;
    final madrid = horaMadrid(ahora);
    final minuto = madrid.hour * 60 + madrid.minute;
    final trasCierreNY = madrid.weekday > 5 || minuto >= 22 * 60 + 20;
    return horas >= 20 && trasCierreNY;
  }

  /// Repasa el histórico de las dos bolsas con los datos de hoy y aplica lo
  /// aprendido. Devuelve el aviso con lo aprendido (o null si no se pudo).
  Future<Aviso?> entrenarAutomatico({Progreso? progreso}) async {
    al.guardarJson('entrenamiento_intento', {'fecha': DateTime.now().millisecondsSinceEpoch});
    await entrenarRadarSiToca(progreso: progreso);
    final c0 = cargarCartera();
    final base = <String, dynamic>{
      'ruta': al.ruta,
      'anioDesde': 2005,
      'capital': c0.capitalInicial,
      'importe': c0.importePorOperacion,
      'maxOps': c0.maxOperaciones,
      'escape': c0.compraAlMomento,
    };
    final resultados = <String, Map<String, dynamic>>{};
    for (final m in ['espana', 'eeuu']) {
      progreso?.call('Aprendiendo con el histórico de '
          '${m == 'espana' ? 'la bolsa española' : 'el Nasdaq'}...');
      try {
        final r = await ejecutarEntrenamiento({...base, 'mercado': m});
        if (r['error'] == null && ((r['operaciones'] as num?) ?? 0) > 0) resultados[m] = r;
      } catch (_) {}
    }
    if (resultados.isEmpty) return null;
    // Y comprueba en el histórico cómo habrían ido las compras por subida fuerte
    final subidas = <String, Map<String, dynamic>>{};
    for (final m in ['espana', 'eeuu']) {
      progreso?.call('Comprobando en el histórico las compras por subida fuerte...');
      try {
        final r = await ejecutarPruebaSubidas({...base, 'mercado': m});
        if (r['error'] == null) subidas[m] = r;
      } catch (_) {}
    }
    // Y, señal a señal, cómo salen las compras en el precio previsto y las hechas al
    // momento cuando el valor se escapa hacia arriba
    final entradas = <String, Map<String, dynamic>>{};
    for (final m in ['espana', 'eeuu']) {
      progreso?.call('Comprobando en el histórico las compras al momento...');
      try {
        final r = await ejecutarMedicionEntradas({
          'ruta': al.ruta,
          'anioDesde': 2005,
          'importe': c0.importePorOperacion,
          'mercado': m,
          'umbral': c0.umbral,
          'retroceso': c0.retroceso,
          'pesos': c0.pesos,
        });
        if (r['error'] == null) entradas[m] = r;
      } catch (_) {}
    }
    // Y cómo salen las operaciones según se lleve el stop: fijo, subiéndolo cuando ya
    // gana lo que arriesgaba (lo que hace el simulador) o pegado desde el primer día
    final salidas = <String, Map<String, dynamic>>{};
    for (final m in ['espana', 'eeuu']) {
      progreso?.call('Comprobando en el histórico el stop que sube con el precio...');
      try {
        final r = await ejecutarMedicionSalidas({
          'ruta': al.ruta,
          'anioDesde': 2005,
          'importe': c0.importePorOperacion,
          'mercado': m,
          'umbral': c0.umbral,
          'retroceso': c0.retroceso,
          'pesos': c0.pesos,
        });
        if (r['error'] == null) salidas[m] = r;
      } catch (_) {}
    }
    // Y si mis señales ven venir las subidas fuertes: cuántas tenían señal la víspera
    final captura = <String, Map<String, dynamic>>{};
    for (final m in ['espana', 'eeuu']) {
      progreso?.call('Comprobando en el histórico cuántas subidas fuertes veía venir...');
      try {
        final r = await ejecutarMedicionCaptura({
          'ruta': al.ruta,
          'anioDesde': 2005,
          'importe': c0.importePorOperacion,
          'mercado': m,
          'umbral': c0.umbral,
          'pesos': c0.pesos,
        });
        if (r['error'] == null) captura[m] = r;
      } catch (_) {}
    }
    al.guardarJson('entrenamiento_auto', {
      'fecha': DateTime.now().millisecondsSinceEpoch,
      'resultados': resultados,
      'subidasFuertes': subidas,
      'entradas': entradas,
      'salidas': salidas,
      'captura': captura,
      'reglas': versionDeReglas,
    });

    // Se combinan las dos bolsas, cada una según su número de operaciones
    double total = 0;
    final suma = <String, double>{};
    double umbral = 0, retroceso = 0, mediaR = 0;
    num valores = 0;
    resultados.forEach((_, r) {
      final w = (r['operaciones'] as num).toDouble();
      total += w;
      valores += (r['valores'] as num?) ?? 0;
      (r['pesos'] as Map).forEach((k, v) {
        suma[k as String] = (suma[k] ?? 0) + (v as num).toDouble() * w;
      });
      umbral += (r['umbral'] as num).toDouble() * w;
      retroceso += ((r['retroceso'] as num?) ?? retrocesoInicial).toDouble() * w;
      mediaR += ((r['mediaR'] as num?) ?? 0).toDouble() * w;
    });
    if (total <= 0) return null;

    // Aplicar con el simulador parado (espera a que termine un ciclo en curso)
    var intentos = 0;
    while (!al.cogerBloqueo()) {
      if (++intentos > 60) return null;
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    try {
      final c = cargarCartera();
      final antes = Map<String, double>.of(c.pesos);
      final umbralAntes = c.umbral;
      // Lo aprendido del histórico pesa un 70 % y lo que ya sabía por sus propias
      // operaciones, un 30 %. Las condiciones que solo existen en tiempo real
      // (noticias, dividendos) no se pueden aprender del histórico: no se tocan.
      const h = 0.7;
      for (final k in condicionesTecnicas) {
        final v = suma[k];
        if (v == null) continue;
        c.pesos[k] = h * (v / total) + (1 - h) * (c.pesos[k] ?? 0);
      }
      c.umbral = (h * (umbral / total) + (1 - h) * c.umbral)
          .clamp(Aprendizaje.umbralMin, Aprendizaje.umbralMax)
          .toDouble();
      c.retroceso = (h * (retroceso / total) + (1 - h) * c.retroceso).clamp(0.0, 0.75).toDouble();
      c.mediaR = h * (mediaR / total) + (1 - h) * c.mediaR;
      c.ultimoEntrenamiento = DateTime.now();

      String linea(String m) {
        final r = resultados[m];
        if (r == null) return '';
        final anual = (r['rentabilidadAnualPct'] as num).toDouble();
        final indice = ((r['ibexAnualPct'] as num?) ?? 0).toDouble();
        return '${m == 'espana' ? 'Bolsa española' : 'Nasdaq'}: ${anual >= 0 ? '+' : ''}'
            '${numero(anual, 1)} % al año (${r['indice'] ?? 'índice'}: '
            '${indice >= 0 ? '+' : ''}${numero(indice, 1)} %), '
            '${numero((r['aciertosPct'] as num).toDouble(), 0)} % de aciertos.';
      }

      String lineaSubidas(String m) {
        final r = subidas[m];
        if (r == null || ((r['operaciones'] as num?) ?? 0) == 0) return '';
        final media = (r['mediaPct'] as num).toDouble();
        return '${m == 'espana' ? 'bolsa española' : 'Nasdaq'} ${media >= 0 ? '+' : ''}'
            '${numero(media, 2)} % de media por operación '
            '(${numero((r['aciertosPct'] as num).toDouble(), 0)} % de aciertos en '
            '${r['operaciones']} operaciones)';
      }

      String lineaEntradas(String m) {
        final lista = (entradas[m]?['variantes'] as List?) ?? const [];
        final v = lista.isEmpty ? null : lista.first as Map?;
        final momento = v?['alMomento'] as Map?;
        final precio = v?['limite'] as Map?;
        if (momento == null || precio == null || ((momento['casos'] as num?) ?? 0) == 0) return '';
        String media(Map e) {
          final x = (e['mediaPct'] as num).toDouble();
          return '${x >= 0 ? '+' : '−'}${numero(x.abs(), 2)} %';
        }

        return '${m == 'espana' ? 'Bolsa española' : 'Nasdaq'}: en el precio previsto '
            '${media(precio)} de media por operación (${precio['casos']} casos) y al momento '
            '${media(momento)} (${momento['casos']} casos)';
      }

      String lineaSalidas(String m) {
        final ahora = varianteDeStop(salidas[m], 'ahora');
        final previa = varianteDeStop(salidas[m], 'antes');
        final fijo = varianteDeStop(salidas[m], 'fijo');
        if (ahora == null || previa == null || fijo == null) return '';
        if (((ahora['casos'] as num?) ?? 0) == 0) return '';
        String una(Map e) {
          final x = (e['mediaPct'] as num).toDouble();
          return '${x >= 0 ? '+' : '−'}${numero(x.abs(), 2)} % de media por operación y '
              '${numero((e['aciertosPct'] as num).toDouble(), 0)} % de aciertos';
        }

        return '${m == 'espana' ? 'Bolsa española' : 'Nasdaq'}: como salgo ahora ${una(ahora)}; '
            'como salía antes ${una(previa)}; sin mover el stop ${una(fijo)} '
            '(${ahora['casos']} casos)';
      }

      String lineaCaptura(String m) {
        final k = captura[m];
        if (k == null || ((k['subidas'] as num?) ?? 0) == 0) return '';
        String p(String clave) => numero((k[clave] as num).toDouble(), 1);
        return '${m == 'espana' ? 'Bolsa española' : 'Nasdaq'}: de cada 100 subidas fuertes '
            '(${numero(subidaFuerte, 0)} % o más en un día), tenía señal de compra la víspera '
            'en ${p('subidasConSenalPct')}; de cada 100 caídas fuertes, en '
            '${p('caidasConSenalPct')}; doy señal ${p('senalPct')} de cada 100 días';
      }

      final lineasCaptura =
          [lineaCaptura('espana'), lineaCaptura('eeuu')].where((l) => l.isNotEmpty).toList();
      final lineasSalidas =
          [lineaSalidas('espana'), lineaSalidas('eeuu')].where((l) => l.isNotEmpty).toList();
      final lineasEntradas =
          [lineaEntradas('espana'), lineaEntradas('eeuu')].where((l) => l.isNotEmpty).toList();
      final lineasSubidas =
          [lineaSubidas('espana'), lineaSubidas('eeuu')].where((l) => l.isNotEmpty).toList();
      final cambios = Aprendizaje.cambiosDePesos(antes, c.pesos, minimo: 0.01);
      final texto = [
        'He repasado el histórico desde 2005 con los datos de hoy: $valores valores y '
            '${numero(total, 0)} operaciones simuladas.',
        if (cambios.isEmpty) 'Las reglas se quedan prácticamente igual.' else '${cambios.join('. ')}.',
        'Umbral de compra: ${numero(umbralAntes, 2)} → ${numero(c.umbral, 2)}. '
            'Precio de compra: cierre − ${numero(c.retroceso, 2)} × ATR.',
        'Resultado de estas reglas en ese periodo (orientativo: con una cartera de pocas '
            'operaciones a la vez, esta cifra cambia bastante de un repaso a otro). '
            '${linea('espana')} ${linea('eeuu')}'
            .trim(),
        if (lineasEntradas.isNotEmpty)
          'Las dos formas de entrar, señal a señal desde 2005. ${lineasEntradas.join('. ')}.',
        if (lineasSalidas.isNotEmpty)
          'Cómo salgo de las operaciones (el stop sube con el valor desde la primera subida, '
              'el objetivo sube mientras el valor mantiene el ritmo y, cumplido el plazo, sigo '
              'si va ganando), señal a señal desde 2005. ${lineasSalidas.join('. ')}.',
        if (lineasCaptura.isNotEmpty)
          '¿Veo venir las subidas fuertes? ${lineasCaptura.join('. ')}. Si mis señales las '
              'anticiparan, el primer número sería bastante mayor que los otros dos.',
        if (lineasSubidas.isNotEmpty)
          'Comprar las subidas fuertes (3 % o más con volumen) en ese periodo: '
              '${lineasSubidas.join('; ')}.',
        'Las reglas nuevas se aplican desde el próximo análisis.',
      ].join('\n');
      c.anotar('entrenamiento', 'Entrenamiento automático diario', texto);
      c.avisar('aprendizaje', 'He repasado el histórico y ajustado mis reglas', texto);
      final aviso = c.avisos.first;
      guardarCartera(c);
      return aviso;
    } finally {
      al.soltarBloqueo();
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

/// Un stop subido en una pasada: la posición, el stop que tenía y el cierre que lo sube.
/// (Una clase y no un registro `(Posicion, double, double)`: con el registro, el
/// compilador nativo de Dart 3.5.4 se cae al generar la app.)
class _StopSubido {
  final Posicion posicion;
  final double antes, cierre, objetivoAntes;
  const _StopSubido(this.posicion, this.antes, this.cierre, this.objetivoAntes);
}

/// Una de las formas de llevar el stop ('fijo', 'sube' o 'pegado') en la medición del
/// repaso diario de una bolsa, o null si no está.
Map? varianteDeStop(Map? medicion, String nombre) {
  for (final v in (medicion?['variantes'] as List?) ?? const []) {
    if (v is Map && v['nombre'] == nombre) return v;
  }
  return null;
}

/// Lo primero que dice el aviso de una entrada: lo comprado, lo invertido en el valor,
/// cómo va en ese momento y lo que hay invertido en toda la cartera (con esa compra ya
/// dentro de [c]).
String textoDeEntrada(Cartera c, Posicion p) {
  final moneda = monedaDe(p.simbolo);
  final n = c.posiciones.length;
  final res = p.resultadoEur;
  final mas = res >= 0 ? '+' : '';
  return '${p.acciones} acciones a ${fmtPrecio(p.entrada, moneda)}: ${euros(p.coste)} invertidos en '
      'este valor${p.enDolares ? ' (al cambio de ${numero(p.cambioEntrada, 4)} \$/€)' : ''}. '
      'Ahora cotiza a ${fmtPrecio(p.ultimoPrecio, moneda)}: resultado $mas${euros(res)} '
      '($mas${pct(p.resultadoPct)}), con las comisiones ya descontadas. '
      'Con esta entrada tengo ${euros(c.invertido)} invertidos en '
      '${n == 1 ? '1 valor' : '$n valores'} y ${euros(c.caja)} libres.';
}

/// La cartera en pocas líneas: lo invertido en ese momento, el resultado de lo abierto
/// y el de cada valor.
String resumenDeCartera(Cartera c) {
  if (c.posiciones.isEmpty) {
    return 'Tu cartera: nada invertido ahora mismo (${euros(c.caja)} libres).';
  }
  String conSigno(double x, String Function(double) f) => '${x >= 0 ? '+' : ''}${f(x)}';
  final n = c.posiciones.length;
  final valores = [
    for (final p in c.posiciones)
      '${p.empresa} ${conSigno(p.resultadoEur, euros)} (${conSigno(p.resultadoPct, pct)})'
  ];
  return 'Tu cartera: ${euros(c.invertido)} invertidos en ${n == 1 ? '1 valor' : '$n valores'} y '
      '${euros(c.caja)} libres. Resultado de lo abierto: ${conSigno(c.resultadoAbierto, euros)}. '
      '${valores.join('; ')}.';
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

/// Precio de una acción, con su moneda (€ o $). Por debajo de 1 lleva cuatro decimales,
/// que es como cotizan esos valores (y como se les calcula el stop).
String fmtPrecio(double x, [String moneda = '€']) =>
    '${numero(x, x.abs() < 1 ? 4 : (x.abs() < 100 ? 3 : 2))} $moneda';
String pct(double x) => '${numero(x, 2)} %';
String fmtFecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
