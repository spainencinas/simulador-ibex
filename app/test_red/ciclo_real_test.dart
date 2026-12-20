// Prueba completa con datos reales de Yahoo Finance y Google Noticias.
// No forma parte de las pruebas normales: se lanza a mano en GitHub
// (Actions > Compilar APK > Run workflow) o con "[prueba]" en el commit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escapadas.dart';
import 'package:simulador_ibex/analisis/escenarios.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/analisis/noticias.dart';
import 'package:simulador_ibex/analisis/prediccion.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/horario.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/datos/yahoo.dart';
import 'package:simulador_ibex/noticias/foco.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';
import 'package:simulador_ibex/simulador/backtest.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('descargas sueltas', () async {
    for (final s in ['SAN.MC', '^IBEX', 'NVDA', '^NDX', 'EURUSD=X']) {
      final serie = await descargarSerie(s, dias: 20);
      final u = serie.ultima!;
      print('$s: ${serie.velas.length} velas, última ${u.fecha} '
          'a=${u.apertura} c=${u.cierre} v=${u.volumen} dividendos=${serie.dividendos.length}');
    }
    final es = await buscarNoticias('Iberdrola');
    print('Noticias Iberdrola: ${es.noticias.length}, tono ${es.tono}');
    for (final n in es.noticias.take(3)) {
      print('   [${n.tono}] ${n.titulo} (${n.fuente}, ${n.fecha})');
    }
    final en = await buscarNoticias('Nvidia', ingles: true);
    print('Noticias Nvidia: ${en.noticias.length}, tono ${en.tono}');
    for (final n in en.noticias.take(3)) {
      print('   [${n.tono}] ${n.titulo} (${n.fuente}, ${n.fecha})');
    }
    final ahora = DateTime.now();
    print('Hora Madrid ${horaMadrid(ahora)} · Nueva York ${horaNuevaYork(ahora)} · '
        'apertura Nasdaq en España ${aperturaEnEspana(Mercado.eeuu, ahora)}');
  });

  test('ciclo completo y entrenamiento', () async {
    final dir = Directory.systemTemp.createTempSync('simulador');
    final al = Almacen(dir.path);
    final motor = Motor(al);
    final c0 = motor.cargarCartera();
    expect(c0.configurar(capital: 10000, importe: 2000, maxOps: 5), isNull);
    motor.guardarCartera(c0);

    var t = DateTime.now();
    var ultimo = '';
    final avisos = await motor.ciclo(manual: true, progreso: (m) => ultimo = m);
    print('PRIMER CICLO: ${DateTime.now().difference(t).inSeconds} s (último paso: $ultimo)');
    final c = motor.cargarCartera();
    print('AVISOS (${avisos.length}):');
    for (final a in avisos) {
      print('  - ${a.titulo}: ${a.texto.split('\n').first}');
    }
    final errores = (al.leerJson('estado')?['errores'] as List?) ?? [];
    print('SIN DATOS (${errores.length}): ${errores.map((s) => '$s ${nombreDe(s as String)}').join(', ')}');
    for (final r in ['ranking', 'ranking_eeuu']) {
      final j = al.leerJson(r);
      final f = j?['fecha'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j!['fecha'] as int);
      print('$r: ${j?['analizados']} analizados, sesión $f');
      for (final e in ((j?['lista'] as List?) ?? []).take(8)) {
        print('   ${e['empresa']}: ${(e['punt'] as num).toStringAsFixed(1)} '
            'cierre ${e['cierre']} rsi ${(e['rsi'] as num).toStringAsFixed(0)} tono ${e['tono']}');
      }
    }
    print('ÓRDENES (${c.ordenes.length}):');
    for (final o in c.ordenes) {
      print('   ${o.empresa}: señal ${o.fechaSenal} · vale desde ${o.validaDesde} · puesta ${o.creada} '
          '· mínimo visto ${o.minimoVisto} · cierre ${o.precioReferencia} compra ${o.entrada} '
          'stop ${o.stop} objetivo ${o.objetivo}');
      // El repaso de escenarios que se hizo al poner la orden
      print('      REPASO (${o.escenarios.length} escenarios): ${resumenDeEscenarios(o.escenarios)}');
      for (final e in o.escenarios) {
        print('         ${fraseDeEscenario(e, nombreDe(indiceDe(mercadoDeSimbolo(o.simbolo))))}');
      }
      expect(o.escenarios, hasLength(5));
      expect(o.escenarios.where((e) => e.casos > 0), isNotEmpty);
    }
    for (final s in [simboloPetroleo, simboloTipos]) {
      final serie = al.leerSerieCompleta(s);
      print('${nombreDe(s)}: ${serie?.velas.length} sesiones, hasta ${serie?.velas.last.fecha}');
      expect(serie, isNotNull);
    }
    print('POSICIONES: ${c.posiciones.map((p) => '${p.empresa}${p.origen.isEmpty ? '' : ' [${p.origen}]'} entrada ${p.entrada} (${p.fechaEntrada}) mínimo al entrar ${p.minimoEntrada}').toList()}');
    print('Cambio \$/€: ${c.cambioUsd} · caja ${c.caja} · capital ${c.capitalInicial}');
    print('Señal España ${c.ultimaSenal} · Señal EE. UU. ${c.ultimaSenalEeuu}');
    print('FUERA DE CARTERA: órdenes ${c.ordenesSombra.map((o) => '${o.empresa} ${o.entrada} (desde ${o.validaDesde}, mínimo visto ${o.minimoVisto})').toList()}');
    print('  posiciones ${c.posicionesSombra.map((p) => '${p.empresa}${p.origen == 'escape' ? ' (al momento)' : (p.intradia ? ' (intradía)' : '')}').toList()}');
    print('  intradía ${c.intradia} · franja España ${Motor.franjaIntradia(Mercado.espana, DateTime.now())} '
        '· franja EE. UU. ${Motor.franjaIntradia(Mercado.eeuu, DateTime.now())}');
    print('  vigilados España ${motor.vigiladosIntradia(Mercado.espana, c)}');

    for (final m in Mercado.values) {
      final e = al.leerJson('escaneo_${m.name}');
      print('ESCÁNER ${m.name}: ${e?['conclusion']}');
      for (final f in ((e?['fuertes'] as List?) ?? []).take(8)) {
        print('   * ${f['empresa']} +${(f['var'] as num).toStringAsFixed(1)} % · señal ${f['senal']} '
            '${f['senal'] == true ? '' : '(${(f['motivos'] as List).join('; ')})'}');
        print('       ${f['analisis']}');
        print('       => ${f['conclusion']}');
      }
      print('   patrones alcistas ${((e?['patronesAlcistas'] as List?) ?? []).length} · '
          'bajistas ${((e?['patronesBajistas'] as List?) ?? []).length} · caídas fuertes '
          '${((e?['caidas'] as List?) ?? []).map((x) => '${x['empresa']} ${(x['var'] as num).toStringAsFixed(1)}').toList()}');
    }
    print('DIARIO: ${c.diario.map((d) => '${d['t']}: ${d['x']}').toList()}');
    print('ERROR DEL ESCÁNER: ${al.leerJson('estado')?['errorEscaner']}');

    // Podcasts: lo que ha leído cada ciclo (doce canales por pasada)
    void podcastsLeidos(String cuando) {
      final j = al.leerJson('podcasts');
      if (j == null) {
        print('PODCASTS ($cuando): sin estado · error ${al.leerJson('estado')?['errorPodcasts']}');
        return;
      }
      final eps = Escucha.episodiosDe(j);
      final canales = (j['canales'] as Map?) ?? const {};
      final fallos = [
        for (final e in canales.entries)
          if ((e.value as Map)['error'] != null) '${e.key}: ${(e.value as Map)['error']}'
      ];
      print('PODCASTS ($cuando): ${canales.values.where((x) => (x as Map)['ok'] != null).length} '
          'canales leídos de ${Escucha.podcastsDe(j).length} · ${eps.length} episodios guardados · '
          '${eps.where((e) => e.valores.isNotEmpty).length} nombran valores · '
          '${(j['sucesos'] as List).length} menciones apuntadas · error '
          '${al.leerJson('estado')?['errorPodcasts']} · fallos $fallos');
      for (final e in eps.where((e) => e.valores.isNotEmpty).take(10)) {
        print('   ${e.fecha} [${e.podcast}] ${e.titulo} → título ${e.enTitulo} · notas ${e.enNotas}');
      }
    }

    podcastsLeidos('primer ciclo');

    t = DateTime.now();
    final avisos2 = await motor.ciclo();
    print('SEGUNDO CICLO (como en segundo plano): ${DateTime.now().difference(t).inSeconds} s, '
        '${avisos2.length} avisos');
    for (final a in avisos2) {
      print('  - ${a.titulo}: ${a.texto.split('\n').first}');
    }
    podcastsLeidos('segundo ciclo');
    final c2 = motor.cargarCartera();
    print('  posiciones ${c2.posiciones.map((p) => '${p.empresa}${p.intradia ? ' (intradía)' : ''}').toList()} '
        '· fuera ${c2.posicionesSombra.length} · intradía ${c2.intradia}');

    // Vigilante de noticias: qué ha leído y qué ha puesto en el foco
    final foco = Vigilancia(al).leerTodo();
    final fu = ((foco['fuentes'] as Map?) ?? const {}).cast<String, dynamic>();
    print('NOTICIAS: ${foco['resumen']} · fuentes con respuesta '
        '${fu.values.where((f) => (f as Map)['ok'] != null).length} de ${fu.length} · '
        'error: ${al.leerJson('estado')?['errorNoticias']}');
    print('  fuentes que fallan: ${fu.entries.where((e) => (e.value as Map)['ok'] == null).map((e) => '${e.key} (${(e.value as Map)['error']})').join('; ')}');
    final enFoco = Vigilancia(al).entradas();
    print('FOCO: ${enFoco.length} entradas (${enFoco.where((e) => e.directa).length} directas)');
    String ficha(EntradaFoco e) =>
        '${e.empresa} [${e.signo > 0 ? '+' : e.signo < 0 ? '−' : '?'} ${e.tipo}${e.ya ? ', ya movido' : ''}'
        '${e.posible ? ', SIN CONFIRMAR' : ''}, ${e.via}, fuerza ${e.fuerza.toStringAsFixed(2)}, '
        '${e.medios.length} medios] «${e.titulares.isEmpty ? '' : e.titulares.first['t']}»';
    for (final e in enFoco.where((e) => e.via != 'macro').take(14)) {
      print('  * ${ficha(e)}');
      print('      ${e.conclusion}');
      if (e.simulacion.isNotEmpty) print('      SIMULADOR: ${e.simulacion}');
    }
    // Para revisar a mano lo que más se ha afinado: recomendaciones, lo no confirmado,
    // lo que ha decidido el simulador y los factores generales con su titular
    print('  recomendaciones, hechos sin confirmar y decisiones del simulador:');
    for (final e in enFoco.where((e) =>
        e.via == 'empresa' &&
        (e.tipo.startsWith('recomendacion') || e.posible || e.simulacion.isNotEmpty))) {
      print('    - ${ficha(e)}${e.simulacion.isEmpty ? '' : '\n        SIMULADOR: ${e.simulacion}'}');
    }
    final macros = <String, EntradaFoco>{};
    for (final e in enFoco.where((e) => e.via == 'macro')) {
      macros.putIfAbsent(e.tipo, () => e);
    }
    print('  factores generales: ${macros.keys.toSet()}');
    for (final e in macros.values) {
      print('    - ${e.tipo}: «${e.titulares.isEmpty ? '' : e.titulares.first['t']}»');
    }
    print('  compras por noticia: posiciones ${c2.posicionesSombra.where((p) => p.origen == 'noticia').map((p) => p.empresa).toList()} '
        '· órdenes ${c2.ordenesSombra.where((o) => o.origen == 'noticia').map((o) => '${o.empresa} ${o.entrada}').toList()}');

    // Radar de movimientos fuertes: entrenamiento, comprobación y avisos
    t = DateTime.now();
    await motor.entrenarRadarSiToca(forzar: true);
    print('RADAR entrenado en ${DateTime.now().difference(t).inSeconds} s');
    for (final m in Mercado.values) {
      final mod = al.leerJson('radar_modelo_${m.name}');
      print('RADAR ${m.name}: filas ${mod?['filas']} valores ${mod?['valores']} base sube ${(mod?['baseSube'] as num?)?.toStringAsFixed(2)} % '
          'cae ${(mod?['baseCae'] as num?)?.toStringAsFixed(2)} % · error ${mod?['error']}');
      print('   validación: ${(mod?['validacion'] as Map?)?.map((k, v) => MapEntry(k, v is double ? v.toStringAsFixed(3) : v))}');
      for (final p in ((mod?['patrones'] as List?) ?? const []).take(8)) {
        print('   patrón [${p['clase']}] ${p['texto']}: ×${(p['lift'] as num).toStringAsFixed(2)} sube, '
            '×${(p['liftCae'] as num).toStringAsFixed(2)} cae, ${p['aFavor']}/${p['anios']} años, n ${p['n']}');
      }
      if (mod == null) continue;
      final pr = predecirRadar(
          mercado: m, modelo: mod, leer: al.leerReciente, indice: al.leerReciente(indiceDe(m)));
      print('   predicción para después del día ${pr?['dia']}: ${pr?['analizados']} valores');
      for (final f in ((pr?['lista'] as List?) ?? const []).take(5)) {
        print('     ${f['empresa']}: sube ${(f['pSube'] as num).toStringAsFixed(1)} % cae ${(f['pCae'] as num).toStringAsFixed(1)} % '
            '(normal ${(f['normalSube'] as num?)?.toStringAsFixed(1)} / ${(f['normalCae'] as num?)?.toStringAsFixed(1)}) ${f['motivos']}');
      }
    }
    print('ERROR DEL RADAR: ${al.leerJson('estado')?['errorRadar']}');

    // Entrenamiento automático (como lo hace la app cada día)
    print('¿Entrenamiento pendiente? ${motor.entrenamientoPendiente(DateTime.now(), alAbrir: true)}');
    t = DateTime.now();
    final aviso = await motor.entrenarAutomatico();
    print('ENTRENAMIENTO AUTOMÁTICO (${DateTime.now().difference(t).inSeconds} s): ${aviso?.titulo}');
    print(aviso?.texto);
    final c3 = motor.cargarCartera();
    print('  umbral ${c3.umbral} · retroceso ${c3.retroceso} · diario ${c3.diario.length} apuntes · '
        'pendiente ahora: ${motor.entrenamientoPendiente(DateTime.now(), alAbrir: true)}');
    print('  pesos: ${c3.pesos.map((k, v) => MapEntry(k, v.toStringAsFixed(2)))}');

    // Subidas fuertes que no tenía: el repaso de la última sesión cerrada de cada bolsa
    print('ERROR DE ESCAPADAS: ${al.leerJson('estado')?['errorEscapadas']}');
    final captura = al.leerJson('entrenamiento_auto')?['captura'] as Map?;
    for (final m in Mercado.values) {
      final e = al.leerJson('escapadas_${m.name}');
      if (e == null) {
        print('ESCAPADAS ${m.name}: sin repaso');
        continue;
      }
      print('ESCAPADAS ${m.name} · sesión '
          '${DateTime.fromMillisecondsSinceEpoch((e['sesion'] as num).toInt())} · con datos '
          '${e['conSesion']} de ${e['conDatos']} · ranking de la víspera ${e['conRanking']} · '
          'plan ${e['conPlan']} · escáner ${e['conEscaner']}: ${e['resumen']}');
      print('   motivos de descarte: suben ${e['motivos']} · caen ${e['motivosCaidas']}');
      for (final f in ((e['subidas'] as List?) ?? const []).take(8)) {
        final historico = historicoDelMotivo(captura?[m.name] as Map?, f['motivo'] as String?);
        print('   ${f['empresa']} +${(f['var'] as num).toStringAsFixed(1)} % [${f['causa']}] '
            '${f['titulo']} ${f['explicacion']}'
            '${historico.isEmpty ? '' : ' // $historico'}'
            '${f['impulso'] == null ? '' : ' // ${f['impulso']}'}'
            '${f['radarPuesto'] == null ? '' : ' (radar: puesto ${f['radarPuesto']} de ${f['radarDe']})'}'
            '${f['noticia'] == null ? '' : ' (foco: ${f['noticia']})'}');
      }
      expect(e['resumen'], isNotEmpty);
    }
    for (final m in ['espana', 'eeuu']) {
      final k = captura?[m] as Map?;
      final sinMotivos = Map<dynamic, dynamic>.of(k ?? const {})..remove('motivos');
      print('CAPTURA $m: $sinMotivos');
      final motivos = ((k?['motivos'] as Map?) ?? const {}).entries.toList()
        ..sort((a, b) => ((b.value as Map)['dias'] as num).compareTo((a.value as Map)['dias'] as num));
      for (final e in motivos) {
        final v = e.value as Map;
        print('   descartado por ${e.key}: ${v['dias']} días · sube fuerte '
            '${(v['subePct'] as num).toStringAsFixed(2)} % · cae fuerte '
            '${(v['caePct'] as num).toStringAsFixed(2)} % · media del día siguiente '
            '${(v['mediaPct'] as num).toStringAsFixed(3)} %');
      }
    }

    // El stop que sube, medido en el histórico por el repaso diario
    final salidas = al.leerJson('entrenamiento_auto')?['salidas'] as Map?;
    var bolsasConStop = 0;
    for (final m in ['espana', 'eeuu']) {
      final r = salidas?[m] as Map?;
      print('STOP QUE SUBE $m: ${r?['operaciones']} operaciones desde ${r?['desde']}');
      for (final v in (r?['variantes'] as List?) ?? const []) {
        print('   ${(v['nombre'] as String).padRight(7)} media ${(v['mediaPct'] as num).toStringAsFixed(2)} % '
            '(± ${(v['errorPct'] as num).toStringAsFixed(2)}; frente a la de ahora '
            '${(v['difPct'] as num).toStringAsFixed(2)} ± ${(v['difErrorPct'] as num).toStringAsFixed(2)}) · aciertos '
            '${(v['aciertosPct'] as num).toStringAsFixed(1)} % · '
            '${(v['sesiones'] as num).toStringAsFixed(1)} sesiones · por stop '
            '${(v['porStopPct'] as num).toStringAsFixed(0)} % · por objetivo '
            '${(v['porObjetivoPct'] as num).toStringAsFixed(0)} %');
      }
      // Lo mismo (la forma de salir de ahora), según cómo estaba la bolsa al dar la señal
      for (final e in (r?['entornos'] as List?) ?? const []) {
        final mit = e['mitades'] as List;
        print('   ENTORNO ${(e['nombre'] as String).padRight(26)} ${e['casos']} casos · media '
            '${(e['mediaPct'] as num).toStringAsFixed(2)} % (± '
            '${(e['errorPct'] as num).toStringAsFixed(2)}) · aciertos '
            '${(e['aciertosPct'] as num).toStringAsFixed(1)} % · mitades '
            '${(mit[0]['mediaPct'] as num).toStringAsFixed(2)} (${mit[0]['casos']}) y '
            '${(mit[1]['mediaPct'] as num).toStringAsFixed(2)} (${mit[1]['casos']})');
      }
      if (varianteDeStop(r, 'ahora') != null) bolsasConStop++;
    }
    if (aviso != null) expect(bolsasConStop, greaterThan(0));

    // Y con velas reales: operaciones de prueba compradas hace 12 sesiones al cierre, en los
    // valores españoles que más han subido desde entonces, para ver cómo se mueve el stop
    final candidatos = <(double, Posicion)>[];
    for (final s in valoresDe(Mercado.espana).keys) {
      final serie = al.leerReciente(s);
      if (serie == null || serie.velas.length < 60) continue;
      final i = serie.velas.length - 12;
      final v = serie.velas[i];
      final atr = Indicadores.de(serie).atr14[i];
      if (atr == null || atr <= 0) continue;
      final entrada = v.cierre;
      final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr);
      if (stop <= 0) continue;
      candidatos.add((
        serie.velas.last.cierre / entrada,
        Posicion(
          simbolo: s,
          empresa: nombreDe(s),
          fechaSenal: v.fecha,
          fechaEntrada: v.fecha,
          entrada: entrada,
          stopInicial: stop,
          objetivo: redondearPrecio(entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop)),
          coste: 100 * entrada * (1 + Riesgo.comision),
          puntuacion: 0,
          acciones: 100,
          condiciones: const {},
          motivos: const [],
          stop: stop,
          ultimoPrecio: entrada,
          minimoEntrada: v.minimo,
          maxSesiones: Riesgo.sesionesMaximas,
          objetivoMovil: true,
        )
      ));
    }
    candidatos.sort((a, b) => b.$1.compareTo(a.$1));
    final cStop = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    cStop.posiciones.addAll([for (final x in candidatos.take(6)) x.$2]);
    // Las tres primeras, además, como compradas de verdad (mismas reglas, solo alarmas)
    cStop.reales.addAll([
      for (final x in candidatos.take(3))
        Posicion.fromJson({...x.$2.toJson(), 'real': true, 'precioReal': x.$2.entrada})
    ]);
    final avisosStop = await motor.probarOrdenes(cStop, DateTime.now());
    print('STOP CON VELAS REALES (${cStop.posiciones.length} abiertas, '
        '${cStop.operaciones.length} cerradas):');
    for (final p in cStop.posiciones) {
      print('   ABIERTA ${p.empresa}: entrada ${p.entrada} (${p.fechaEntrada}) · ahora '
          '${p.ultimoPrecio} · stop inicial ${p.stopInicial} → ahora ${p.stop} · objetivo '
          '${p.objetivoInicial} → ${p.objetivo} · subidas del stop '
          '${[for (final x in p.cambiosStop) '${x.fecha.day}/${x.fecha.month} ${x.stop}']} · '
          'del objetivo ${[for (final x in p.cambiosObjetivo) '${x.fecha.day}/${x.fecha.month} ${x.stop}']}');
      var anterior = p.stopInicial;
      for (final x in p.cambiosStop) {
        expect(x.stop, greaterThan(anterior));
        anterior = x.stop;
      }
      expect(p.stop, anterior);
      // El objetivo solo sube, y cada subida queda apuntada
      var objetivoAnterior = p.objetivoInicial;
      for (final x in p.cambiosObjetivo) {
        expect(x.stop, greaterThan(objetivoAnterior));
        objetivoAnterior = x.stop;
      }
      expect(p.objetivo, objetivoAnterior);
    }
    // Las compradas de verdad no se cierran solas: o siguen como su gemela del simulador
    // o quedan pendientes de vender con su alarma
    expect(cStop.reales, hasLength(candidatos.length < 3 ? candidatos.length : 3));
    final alarmas = avisosStop.where((a) => a.tipo == 'alarma').toList();
    print('COMPRADAS DE VERDAD: ${cStop.reales.length} · alarmas ${alarmas.length}');
    for (final a in alarmas) {
      print('   ${a.titulo}\n      ${a.texto}');
    }
    for (final p in cStop.reales) {
      print('   ${p.empresa}: stop ${p.stop} · objetivo ${p.objetivo} · '
          '${p.tocaVender ? 'TOCA VENDER (${p.ventaMotivo}, ${p.ventaPrecio})' : 'sigue'}');
      Posicion? gemela;
      for (final x in cStop.posiciones) {
        if (x.simbolo == p.simbolo) gemela = x;
      }
      if (gemela != null) {
        expect(p.tocaVender, isFalse);
        expect(p.stop, gemela.stop);
        expect(p.objetivo, gemela.objetivo);
      } else {
        expect(p.tocaVender, isTrue);
        expect(alarmas.any((a) => a.titulo.startsWith('VENDE ${p.empresa}')), isTrue);
      }
    }
    for (final o in cStop.operaciones) {
      print('   CERRADA ${o.empresa}: ${o.motivoSalida} el ${o.fechaSalida} · entrada ${o.entrada} '
          '· salida ${o.salida.toStringAsFixed(3)} · ${o.resultadoPct.toStringAsFixed(2)} % · stop '
          'inicial ${o.stopInicial} → al vender ${o.stopFinal} · subidas '
          '${[for (final x in o.cambiosStop) '${x.fecha.day}/${x.fecha.month} ${x.stop}']}');
      expect(o.stopFinal, isNotNull);
      expect(o.stopFinal!, greaterThanOrEqualTo(o.stopInicial));
    }
    for (final a in avisosStop) {
      print('   AVISO [${a.tipo}] ${a.titulo}: ${a.texto}');
    }

    // Prueba histórica de las compras por subida fuerte
    for (final m in ['espana', 'eeuu']) {
      for (final desde in [2005, 2015]) {
        final r = probarSubidasFuertes({
          'ruta': dir.path,
          'anioDesde': desde,
          'mercado': m,
          'capital': 10000.0,
          'importe': 2000.0,
          'maxOps': 5,
        });
        if (r['error'] != null) {
          print('SUBIDAS FUERTES $m desde $desde: ERROR ${r['error']}');
          continue;
        }
        String n(String k) => (r[k] as num?)?.toStringAsFixed(2) ?? '-';
        print('SUBIDAS FUERTES $m desde $desde: ${r['operaciones']} ops · aciertos ${n('aciertosPct')} % · '
            'media ${n('mediaPct')} % · factor ${n('factorBeneficio')} · anual ${n('rentabilidadAnualPct')} % '
            '(índice ${n('indiceAnualPct')} %) · caída máx ${n('caidaMaxPct')} % · '
            'sobre media 200: ${r['sobreMedia200']} · bajo media 200: ${r['bajoMedia200']} · '
            'errores de datos ${r['erroresDatos']}');
      }
    }

    for (final m in ['espana', 'eeuu']) {
      for (final desde in [2005]) {
        t = DateTime.now();
        final r = entrenarConHistorico({
          'ruta': dir.path,
          'anioDesde': desde,
          'mercado': m,
          'capital': 10000.0,
          'importe': 2000.0,
          'maxOps': 5,
        });
        final seg = DateTime.now().difference(t).inSeconds;
        if (r['error'] != null) {
          print('ENTRENAMIENTO $m desde $desde: ERROR ${r['error']}');
          continue;
        }
        String n(String k) => (r[k] as num?)?.toStringAsFixed(2) ?? '-';
        print('ENTRENAMIENTO $m desde $desde ($seg s, ${r['valores']} valores): '
            'anual ${n('rentabilidadAnualPct')} % · índice ${n('ibexAnualPct')} % · '
            'caída máx ${n('caidaMaxPct')} % · ${r['operaciones']} ops · '
            'aciertos ${n('aciertosPct')} % · factor ${n('factorBeneficio')} · '
            'mensual media ${n('mensualMediaPct')} % · meses>=10%: ${r['mesesSobre10']} de ${r['meses']} · '
            'umbral final ${n('umbral')} · órdenes ejecutadas ${r['ordenesEjecutadas']} de '
            '${(r['ordenesEjecutadas'] as num) + (r['ordenesNoEjecutadas'] as num)} · '
            'precio de compra: cierre − ${n('retroceso')} × ATR');
        print('   pesos: ${(r['pesos'] as Map).map((k, v) => MapEntry(k, (v as num).toStringAsFixed(2)))}');
        print('   por año: ${(r['porAnio'] as List).map((a) => '${a['anio']}:${(a['pct'] as num).toStringAsFixed(1)}').join(' ')}');
        print('   condiciones: ${(r['porCondicion'] as Map).map((k, v) => MapEntry(k, '${v['veces']}x ${(v['aciertosPct'] as num).toStringAsFixed(0)}% ${(v['mediaR'] as num).toStringAsFixed(2)}R'))}');
      }
    }
    // (Yahoo retira unas horas, de madrugada, la última sesión de los valores
    // españoles: a esas horas una instalación nueva solo puede analizar el Nasdaq.)
    expect(c.ultimaSenal != null || c.ultimaSenalEeuu != null, isTrue);
    expect(al.leerJson('estado')?['errorNoticias'], isNull);
    expect(al.leerJson('estado')?['errorPodcasts'], isNull);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
