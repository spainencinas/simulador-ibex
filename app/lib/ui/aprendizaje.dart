import 'dart:isolate';

import 'package:flutter/material.dart';

import '../analisis/estrategia.dart';
import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/backtest.dart';
import '../simulador/modelos.dart';
import '../simulador/motor.dart';
import 'comun.dart';
import 'foco.dart';

/// Función de nivel superior: el cierre solo captura [args].
Future<Map<String, dynamic>> _lanzarEntrenamiento(Map<String, dynamic> args) =>
    Isolate.run(() => entrenarConHistorico(args));

/// Lo que cambia con la forma de salir de ahora frente a [otra] (por ejemplo, «como lo
/// hacía antes»), con las cifras del último repaso del histórico: resultado medio por
/// operación y operaciones que acaban en ganancia.
String frenteA(String otra, Map laOtra, Map ahora) {
  final media = ((ahora['mediaPct'] as num) - (laOtra['mediaPct'] as num)).toDouble();
  final aciertos =
      ((ahora['aciertosPct'] as num) - (laOtra['aciertosPct'] as num)).toDouble().round();
  final resultado = media.abs() < 0.005
      ? 'el mismo resultado medio por operación'
      : '${numero(media.abs(), 2)} puntos ${media > 0 ? 'más' : 'menos'} de resultado medio '
          'por operación';
  final enGanancia = aciertos == 0
      ? 'las mismas operaciones en ganancia'
      : '${aciertos.abs()} ${aciertos > 0 ? 'más' : 'menos'} en ganancia de cada 100';
  return 'Frente a $otra: $resultado y $enGanancia.';
}

class PantallaAprendizaje extends StatefulWidget {
  final Almacen almacen;
  final Motor motor;
  final Cartera cartera;
  final VoidCallback alCambiar;

  const PantallaAprendizaje({
    super.key,
    required this.almacen,
    required this.motor,
    required this.cartera,
    required this.alCambiar,
  });

  @override
  State<PantallaAprendizaje> createState() => _PantallaAprendizajeState();
}

class _PantallaAprendizajeState extends State<PantallaAprendizaje> {
  bool _entrenando = false;
  Map<String, dynamic>? _resultado;
  int _anioDesde = 1995;
  String _mercado = 'espana';

  @override
  void initState() {
    super.initState();
    _resultado = widget.almacen.leerJson('entrenamiento');
  }

  Future<void> _entrenar() async {
    setState(() => _entrenando = true);
    final args = <String, dynamic>{
      'ruta': widget.almacen.ruta,
      'anioDesde': _anioDesde,
      'mercado': _mercado,
      'capital': widget.cartera.capitalInicial,
      'importe': widget.cartera.importePorOperacion,
      'maxOps': widget.cartera.maxOperaciones,
    };
    try {
      final r = await _lanzarEntrenamiento(args);
      if (r['error'] == null) widget.almacen.guardarJson('entrenamiento', r);
      if (mounted) setState(() => _resultado = r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error al entrenar: $e')));
      }
    } finally {
      if (mounted) setState(() => _entrenando = false);
    }
  }

  void _aplicar() {
    final r = _resultado;
    if (r == null) return;
    if (!widget.almacen.cogerBloqueo()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El simulador está analizando ahora mismo. Prueba en un minuto.')));
      return;
    }
    try {
      final c = widget.motor.cargarCartera();
      (r['pesos'] as Map).forEach((k, v) => c.pesos[k as String] = (v as num).toDouble());
      c.umbral = (r['umbral'] as num).toDouble();
      c.mediaR = (r['mediaR'] as num).toDouble();
      if (r['retroceso'] != null) c.retroceso = (r['retroceso'] as num).toDouble();
      c.ultimaSenal = null; // vuelve a analizar con los nuevos pesos
      c.avisar('aprendizaje', 'Aplicado lo aprendido del histórico',
          'Nuevos pesos y umbral ${c.umbral.toStringAsFixed(1)} tras ${r['operaciones']} operaciones simuladas.');
      widget.motor.guardarCartera(c);
    } finally {
      widget.almacen.soltarBloqueo();
    }
    widget.alCambiar();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Aplicado. Pulsa actualizar en "Hoy" para recalcular las señales.')));
  }

  Future<void> _reiniciar() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reiniciar la cartera'),
        content: Text(
            'Se borran las operaciones simuladas y la cartera vuelve a '
            '${euros(widget.cartera.capitalInicial)}. Lo aprendido (los pesos) se conserva.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reiniciar')),
        ],
      ),
    );
    if (ok != true) return;
    if (!widget.almacen.cogerBloqueo()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('El simulador está analizando ahora mismo. Prueba en un minuto.')));
      }
      return;
    }
    try {
      final vieja = widget.motor.cargarCartera();
      final nueva = Cartera(
        capitalInicial: vieja.capitalInicial,
        importePorOperacion: vieja.importePorOperacion,
        maxOperaciones: vieja.maxOperaciones,
        pesos: vieja.pesos,
        umbral: vieja.umbral,
        mediaR: vieja.mediaR,
      );
      widget.motor.guardarCartera(nueva);
    } finally {
      widget.almacen.soltarBloqueo();
    }
    widget.alCambiar();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cartera;
    final r = _resultado;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      ..._diario(c),
      ...seccionPatronesRadar(widget.almacen),
      ..._comprasAlMomento(c),
      ..._stopQueSube(c),
      ..._subidasFuertes(c),
      const Seccion('Cómo decido ahora'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Dato('Umbral de compra', c.umbral.toStringAsFixed(2))),
              Expanded(child: Dato('Resultado medio', '${numero(c.mediaR, 2)} R', color: colorDe(c.mediaR))),
              Expanded(child: Dato('Operaciones reales', '${c.operaciones.length}')),
            ]),
            const SizedBox(height: 10),
            const Text(
              'Cada condición suma o resta puntos. Después de cada operación, las condiciones '
              'que acompañaron a un buen resultado ganan peso y las que acompañaron a un mal '
              'resultado lo pierden. También aprende de las simulaciones fuera de la cartera. '
              '"R" es el resultado medido en veces el riesgo asumido.',
              style: TextStyle(fontSize: 12, color: gris),
            ),
          ]),
        ),
      ),
      for (final k in pesosIniciales.keys) _FilaPeso(k, pesosIniciales[k]!, c.pesos[k] ?? 0),
      const Seccion('Entrenar a mano (opcional)'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'No hace falta pulsar nada: el entrenamiento se hace solo cada día. Aquí puedes '
              'repetirlo a mano con otra bolsa o desde otro año para ver los resultados con detalle. '
              'Recorro el pasado día a día como si fuera en tiempo real: decido, pongo la orden, '
              'el stop, vendo y aprendo de cada operación.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            Row(children: [
              const Text('Bolsa: '),
              DropdownButton<String>(
                value: _mercado,
                items: const [
                  DropdownMenuItem(value: 'espana', child: Text('Española')),
                  DropdownMenuItem(value: 'eeuu', child: Text('Nasdaq')),
                ],
                onChanged: _entrenando ? null : (v) => setState(() => _mercado = v ?? 'espana'),
              ),
            ]),
            Row(children: [
              const Text('Desde el año '),
              DropdownButton<int>(
                value: _anioDesde,
                items: [for (final a in [1992, 1995, 2000, 2005, 2010, 2015, 2020])
                  DropdownMenuItem(value: a, child: Text('$a'))],
                onChanged: _entrenando ? null : (v) => setState(() => _anioDesde = v ?? 1995),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _entrenando ? null : _entrenar,
                icon: _entrenando
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.school),
                label: Text(_entrenando ? 'Entrenando...' : 'Entrenar'),
              ),
            ]),
          ]),
        ),
      ),
      if (r != null && r['error'] != null) Vacio(r['error'] as String),
      if (r != null && r['error'] == null) ..._resultadoEntrenamiento(r),
      ..._funcionamiento(),
      ...seccionFuentes(widget.almacen),
      const Seccion('Cartera'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: OutlinedButton.icon(
          onPressed: _reiniciar,
          icon: const Icon(Icons.restart_alt),
          label: Text('Reiniciar cartera a ${euros(c.capitalInicial)}'),
        ),
      ),
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Simulador con dinero ficticio. No es asesoramiento financiero. '
          'Los resultados pasados no garantizan resultados futuros.',
          style: TextStyle(fontSize: 11, color: gris),
        ),
      ),
    ]);
  }

  String _fechaHora(num? ms) {
    if (ms == null) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
    return '${fmtFecha(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  /// Diario de aprendizaje: qué ha aprendido y cuándo.
  List<Widget> _diario(Cartera c) {
    final entreno = c.ultimoEntrenamiento;
    return [
      const Seccion('Diario de aprendizaje'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.autorenew, size: 18, color: verde),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    entreno == null
                        ? 'Aprendizaje automático activado. El primer repaso del histórico se '
                            'hará en cuanto termine de descargar los datos.'
                        : 'Aprendizaje automático activado. Último repaso del histórico: '
                            '${_fechaHora(entreno.millisecondsSinceEpoch)}.',
                    style: const TextStyle(fontSize: 13)),
              ),
            ]),
            const SizedBox(height: 8),
            const Text(
              'Aprendo solo, de cinco formas: de cada operación que se cierra (de la cartera y '
              'de las simulaciones); de si se cumplen mis previsiones de precio de compra; de lo '
              'que hace el precio después de cada noticia (cada tipo de noticia tiene su '
              'historial, y lo reciente pesa más); comprobando cada día los avisos del radar; y '
              'cada noche, tras el cierre de Nueva York, repasando todo el histórico desde 2005 '
              'con los datos nuevos.',
              style: TextStyle(fontSize: 12, color: gris),
            ),
          ]),
        ),
      ),
      if (c.diario.isEmpty)
        const Vacio('Todavía no hay nada apuntado. Aparecerá tras el primer análisis.'),
      for (final e in c.diario.take(25))
        Card(
          child: ExpansionTile(
            shape: const Border(),
            initiallyExpanded: identical(e, c.diario.first),
            leading: Icon(
                switch (e['tipo']) {
                  'entrenamiento' => Icons.school,
                  'noticias' => Icons.newspaper,
                  'radar' => Icons.radar,
                  'escapadas' => Icons.call_missed_outgoing,
                  'podcasts' => Icons.podcasts,
                  _ => Icons.lightbulb_outline,
                },
                color: e['tipo'] == 'entrenamiento' ? ambar : verde),
            title: Text('${e['t']}', style: const TextStyle(fontSize: 14)),
            subtitle: Text(_fechaHora(e['f'] as num?),
                style: const TextStyle(fontSize: 11, color: gris)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [Text('${e['x']}', style: const TextStyle(fontSize: 13))],
          ),
        ),
    ];
  }

  /// Compras al momento (cuando un valor con orden se escapa hacia arriba) frente a
  /// las hechas en el precio previsto: lo que dice el histórico y lo que va saliendo.
  List<Widget> _comprasAlMomento(Cartera c) {
    final historico = widget.almacen.leerJson('entrenamiento_auto')?['entradas'] as Map?;

    Widget bolsa(String clave, String nombre, bool eeuu) {
      final lista = ((historico?[clave] as Map?)?['variantes'] as List?) ?? const [];
      final v = lista.isEmpty ? null : lista.first as Map?;
      final hMomento = v?['alMomento'] as Map?;
      final hPrecio = v?['limite'] as Map?;
      final ops = c.operacionesAlMomentoEn(eeuu);
      final abiertas = [...c.posiciones, ...c.posicionesSombra]
          .where((p) => p.origen == 'escape' && p.enDolares == eeuu)
          .length;
      final media =
          ops.isEmpty ? 0.0 : ops.map((o) => o.resultadoPct).reduce((a, b) => a + b) / ops.length;
      String hist(Map? e) {
        if (e == null || ((e['casos'] as num?) ?? 0) == 0) return '—';
        final x = (e['mediaPct'] as num).toDouble();
        return '${signo(x)}${pct(x)} por op.\n${e['casos']} casos';
      }

      Color? color(Map? e) => e == null || ((e['casos'] as num?) ?? 0) == 0
          ? null
          : colorDe((e['mediaPct'] as num).toDouble());

      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(nombre, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
                child: Dato('Histórico: en el precio previsto', hist(hPrecio),
                    color: color(hPrecio))),
            Expanded(
                child: Dato('Histórico: al momento', hist(hMomento), color: color(hMomento))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: Dato('Al momento, ahora', '${ops.length} cerradas · $abiertas abiertas')),
            Expanded(
                child: Dato('Resultado medio', ops.isEmpty ? '—' : '${signo(media)}${pct(media)}',
                    color: ops.isEmpty ? null : colorDe(media))),
          ]),
        ]),
      );
    }

    return [
      const Seccion('Compras al momento'),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                c.compraAlMomento
                    ? 'Si un valor con orden de compra no baja a mi precio y se va hacia arriba '
                        '(sube más de media jornada normal sobre el último cierre), lo compro al '
                        'precio del momento. Si cuando lo veo ya ha subido demasiado, no lo '
                        'persigo. Aquí comparo estas compras con las hechas en el precio previsto.'
                    : 'Desactivadas en Configuración: solo compro en el precio previsto. Aquí '
                        'sigue la comparación del histórico.',
                style: const TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 12),
            bolsa('espana', 'Bolsa española', false),
            bolsa('eeuu', 'Nasdaq', true),
            if (historico == null)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('El histórico se calcula en el próximo repaso diario.',
                    style: TextStyle(fontSize: 12, color: gris)),
              ),
          ]),
        ),
      ),
    ];
  }

  /// El stop que sube con el precio: lo que dice el histórico (frente a dejarlo fijo o
  /// a llevarlo pegado desde el primer día) y lo que va saliendo en las operaciones.
  List<Widget> _stopQueSube(Cartera c) {
    final historico = widget.almacen.leerJson('entrenamiento_auto')?['salidas'] as Map?;
    // El repaso de una versión anterior medía otras formas de salir: no vale para esta tabla
    final hayHistorico = varianteDeStop(historico?['espana'] as Map?, 'ahora') != null ||
        varianteDeStop(historico?['eeuu'] as Map?, 'ahora') != null;

    // Una forma de salir: resultado medio por operación y porcentaje de aciertos
    Widget forma(String etiqueta, Map? e) {
      if (e == null || ((e['casos'] as num?) ?? 0) == 0) return Dato(etiqueta, '—');
      final x = (e['mediaPct'] as num).toDouble();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Dato(etiqueta, '${signo(x)}${pct(x)}', color: colorDe(x)),
        Text('${numero((e['aciertosPct'] as num).toDouble(), 0)} % de aciertos',
            style: const TextStyle(fontSize: 11, color: gris)),
      ]);
    }

    Widget bolsa(String clave, String nombre) {
      final m = historico?[clave] as Map?;
      final ahora = varianteDeStop(m, 'ahora');
      final antes = varianteDeStop(m, 'antes');
      final fijo = varianteDeStop(m, 'fijo');
      final pegado = varianteDeStop(m, 'pegado');
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              '$nombre${ahora == null ? '' : ' · histórico desde 2005, ${ahora['casos']} operaciones'}',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: forma('Como lo hago ahora', ahora)),
            Expanded(child: forma('Como lo hacía antes', antes)),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: forma('Sin mover el stop', fijo)),
            Expanded(child: forma('Subiendo más el stop', pegado)),
          ]),
          if (ahora != null && antes != null) ...[
            const SizedBox(height: 6),
            Text(frenteA('como lo hacía antes', antes, ahora),
                style: const TextStyle(fontSize: 12, color: gris)),
          ],
          if (ahora != null && fijo != null)
            Text(frenteA('no mover el stop', fijo, ahora),
                style: const TextStyle(fontSize: 12, color: gris)),
          if (ahora != null && pegado != null)
            Text(frenteA('subir más el stop', pegado, ahora),
                style: const TextStyle(fontSize: 12, color: gris)),
        ]),
      );
    }

    // Lo que va saliendo: operaciones (de la cartera y de fuera) en las que se subió el stop
    final cerradas =
        [...c.operaciones, ...c.operacionesSombra].where((o) => o.stopSubido == true).toList();
    final abiertas = [...c.posiciones, ...c.posicionesSombra].where((p) => p.stopSubido).length;
    final ganadas = cerradas.where((o) => o.acierto).length;
    final media = cerradas.isEmpty
        ? 0.0
        : cerradas.map((o) => o.resultadoPct).reduce((a, b) => a + b) / cerradas.length;
    final veces = numero(Riesgo.ratioBeneficioRiesgo, 0);

    return [
      const Seccion('Stop que sube con el valor'),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                'Cada operación empieza con su stop inicial. Desde el primer cierre por encima '
                'de la compra, el stop sube la mitad de lo que sube el valor. Cuando la '
                'operación ya gana lo que arriesgaba, el stop pasa al precio de compra (ya no '
                'pierde, salvo que abra de golpe por debajo) y sigue subiendo la mitad de lo '
                'que suba el valor; desde que gana ${numero(Riesgo.stopDesde2, 0)} veces lo '
                'arriesgado, tres cuartos. Nunca lo bajo.\n\n'
                'El precio de venta tampoco es fijo: empieza en $veces veces lo arriesgado y, '
                'mientras el valor sigue con buen ritmo (cierra por encima de su media de 14 '
                'sesiones y esa media sube), lo voy subiendo para que quede a '
                '${numero(Riesgo.objetivoMargen, 0)} veces lo arriesgado del último cierre. Y al '
                'cumplir las ${Riesgo.sesionesMaximas} sesiones de plazo no vendo si la operación '
                'va ganando: la mantengo mientras cierre por encima del precio de compra (como '
                'mucho ${Riesgo.sesionesTope} sesiones). Las compras por subida fuerte y por '
                'noticia conservan su objetivo y su plazo fijos.\n\n'
                'Aquí comparo cada día, con el histórico, cuatro formas de salir: la de ahora; la '
                'de antes (mismo stop, con el objetivo y el plazo fijos); y, con el objetivo y '
                'el plazo de ahora, no mover el stop o subirlo más (tres cuartos de lo que sube '
                'el valor desde que gana lo arriesgado). Es el resultado medio por operación, ya '
                'con comisiones.',
                style: const TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 12),
            bolsa('espana', 'Bolsa española'),
            bolsa('eeuu', 'Nasdaq'),
            Row(children: [
              Expanded(
                  child: Dato('Con el stop subido, ahora',
                      '${cerradas.length} cerradas · $abiertas abiertas')),
              Expanded(
                  child: Dato(
                      'En ganancia · resultado medio',
                      cerradas.isEmpty
                          ? '—'
                          : '$ganadas de ${cerradas.length} · ${signo(media)}${pct(media)}',
                      color: cerradas.isEmpty ? null : colorDe(media))),
            ]),
            const SizedBox(height: 12),
            if (!hayHistorico)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('El histórico se calcula en el próximo repaso (al abrir la app).',
                    style: TextStyle(fontSize: 12, color: gris)),
              ),
          ]),
        ),
      ),
    ];
  }

  /// Compras por subida fuerte: en prueba hasta que demuestren que funcionan.
  List<Widget> _subidasFuertes(Cartera c) {
    final historico =
        widget.almacen.leerJson('entrenamiento_auto')?['subidasFuertes'] as Map?;

    Widget bolsa(String clave, String nombre, bool eeuu) {
      final h = historico?[clave] as Map?;
      final ops = c.operacionesRupturaEn(eeuu);
      final abiertas = [...c.posiciones, ...c.posicionesSombra]
          .where((p) => p.ruptura && p.enDolares == eeuu)
          .length;
      final media =
          ops.isEmpty ? 0.0 : ops.map((o) => o.resultadoPct).reduce((a, b) => a + b) / ops.length;
      final mediaHist = (h?['mediaPct'] as num?)?.toDouble();
      final String estado;
      if (mediaHist == null) {
        estado = 'En prueba (falta el repaso del histórico).';
      } else if (mediaHist <= 0) {
        estado = 'Solo en simulación: en el histórico esta regla pierde dinero en esta bolsa.';
      } else if (c.rupturasProbadasEn(eeuu)) {
        estado = 'Activadas en la cartera: funcionan en el histórico y en simulación.';
      } else {
        estado = 'En prueba: pasarán a la cartera con 20 simulaciones cerradas y resultado positivo.';
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(nombre, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
                child: Dato(
                    'Histórico desde 2005',
                    mediaHist == null ? '—' : '${signo(mediaHist)}${pct(mediaHist)} por op.',
                    color: mediaHist == null ? null : colorDe(mediaHist))),
            Expanded(
                child: Dato(
                    'Aciertos en el histórico',
                    h == null
                        ? '—'
                        : '${numero((h['aciertosPct'] as num).toDouble(), 0)} % de ${h['operaciones']}')),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: Dato('En simulación ahora', '${ops.length} cerradas · $abiertas abiertas')),
            Expanded(
                child: Dato('Resultado medio', ops.isEmpty ? '—' : '${signo(media)}${pct(media)}',
                    color: ops.isEmpty ? null : colorDe(media))),
          ]),
          const SizedBox(height: 6),
          Text(estado, style: const TextStyle(fontSize: 12, color: gris)),
        ]),
      );
    }

    return [
      const Seccion('Compras por subida fuerte'),
      Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
                'Cuando un valor sube un 3 % o más rompiendo el máximo de la víspera con volumen, '
                'lo compro en simulación (sin usar tu capital) y mido el resultado. Solo pasan a la '
                'cartera si la regla funciona en el histórico y en la simulación.',
                style: TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 12),
            bolsa('espana', 'Bolsa española', false),
            bolsa('eeuu', 'Nasdaq', true),
          ]),
        ),
      ),
    ];
  }

  List<Widget> _funcionamiento() {
    final al = widget.almacen;
    final fondo = al.leerJson('fondo');
    final estado = al.leerJson('estado');
    final ranking = al.leerJson('ranking');
    final errores = ((estado?['errores'] as List?) ?? const []).cast<String>().toList()
      ..remove(simboloIndice);
    String fechaHora(num? ms) {
      if (ms == null) return 'todavía no';
      final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
      return '${fmtFecha(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }

    final total = valoresOperables.length;
    final analizados = (ranking?['analizados'] as num?)?.toInt();
    return [
      const Seccion('Funcionamiento'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Dato('Valores vigilados', '$total')),
              Expanded(child: Dato('Analizados al cierre', analizados == null ? '—' : '$analizados')),
              Expanded(child: Dato('Sin datos', '${errores.length}', color: errores.isEmpty ? null : ambar)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Dato('Último análisis automático', fechaHora(fondo?['ultima'] as num?))),
              Expanded(child: Dato('Ejecuciones automáticas', '${(fondo?['ejecuciones'] as num?)?.toInt() ?? 0}')),
            ]),
            if (fondo?['error'] != null) ...[
              const SizedBox(height: 10),
              Text('Último error en segundo plano (${fechaHora(fondo?['fechaError'] as num?)}): ${fondo?['error']}',
                  style: const TextStyle(fontSize: 12, color: rojo)),
            ],
            if (errores.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Yahoo no ha dado datos de: ${errores.map(nombreDe).join(', ')}. '
                  'Pueden haber dejado de cotizar o tener otro símbolo; los reintento cada día.',
                  style: const TextStyle(fontSize: 12, color: gris)),
            ],
            const SizedBox(height: 10),
            const Text(
              'Con la app cerrada, Android lanza el análisis cada 20 minutos aproximadamente '
              '(de 8:00 a 23:30 los laborables): vigila stops, objetivos y noticias, y tras el '
              'cierre de cada bolsa (17:35 Madrid, 22:00 Nueva York) la analiza entera y prepara '
              'las compras de la sesión siguiente.',
              style: TextStyle(fontSize: 12, color: gris),
            ),
          ]),
        ),
      ),
    ];
  }

  List<Widget> _resultadoEntrenamiento(Map<String, dynamic> r) {
    double d(String k) => (r[k] as num?)?.toDouble() ?? 0;
    final desde = r['desde'] == null
        ? ''
        : fmtFecha(DateTime.fromMillisecondsSinceEpoch((r['desde'] as num).toInt()));
    final hasta = r['hasta'] == null
        ? ''
        : fmtFecha(DateTime.fromMillisecondsSinceEpoch((r['hasta'] as num).toInt()));
    final porAnio = ((r['porAnio'] as List?) ?? const []).cast<Map>();
    final porCond = (r['porCondicion'] as Map?) ?? const {};
    return [
      Seccion('${r['mercado'] == 'eeuu' ? 'Nasdaq' : 'Bolsa española'}: $desde - $hasta'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Row(children: [
              Expanded(child: Dato('Rentab. anual', pct(d('rentabilidadAnualPct')), color: colorDe(d('rentabilidadAnualPct')))),
              Expanded(child: Dato('${r['indice'] ?? 'IBEX 35'} anual', r['ibexAnualPct'] == null ? '—' : pct(d('ibexAnualPct')))),
              Expanded(child: Dato('Caída máxima', pct(d('caidaMaxPct')), color: rojo)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Dato('Operaciones', '${r['operaciones']}')),
              Expanded(child: Dato('Aciertos', pct(d('aciertosPct')))),
              Expanded(child: Dato('Factor beneficio', r['factorBeneficio'] == null ? '—' : numero(d('factorBeneficio'), 2))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Dato('Media mensual', pct(d('mensualMediaPct')), color: colorDe(d('mensualMediaPct')))),
              Expanded(child: Dato('Meses ≥ 10 %', '${r['mesesSobre10']} de ${r['meses']}')),
              Expanded(child: Dato('Capital final', euros(d('capitalFinal')))),
            ]),
            if (r['ordenesEjecutadas'] != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: Dato(
                        'Órdenes ejecutadas',
                        '${r['ordenesEjecutadas']} de '
                            '${(r['ordenesEjecutadas'] as num) + (r['ordenesNoEjecutadas'] as num)}')),
                Expanded(
                    child: Dato('Precio de compra aprendido',
                        'cierre − ${numero(d('retroceso'), 2)} × ATR')),
              ]),
            ],
            if (((r['erroresDatos'] as num?) ?? 0) > 0) ...[
              const SizedBox(height: 10),
              Text(
                  'He descartado ${r['erroresDatos']} operaciones por saltos de precio imposibles '
                  '(errores en los datos de Yahoo): no cuentan para aprender.',
                  style: const TextStyle(fontSize: 12, color: gris)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _aplicar,
                icon: const Icon(Icons.check),
                label: const Text('Aplicar lo aprendido al simulador'),
              ),
            ),
          ]),
        ),
      ),
      const Seccion('Qué condiciones han funcionado'),
      for (final e in porCond.entries)
        ListTile(
          dense: true,
          title: Text(descripcion[e.key] ?? '${e.key}', style: const TextStyle(fontSize: 13)),
          subtitle: Text(
              '${(e.value as Map)['veces']} veces · ${pct(((e.value as Map)['aciertosPct'] as num).toDouble())} aciertos',
              style: const TextStyle(fontSize: 11, color: gris)),
          trailing: Text('${numero(((e.value as Map)['mediaR'] as num).toDouble(), 2)} R',
              style: TextStyle(color: colorDe(((e.value as Map)['mediaR'] as num)))),
        ),
      if (r['mejoresValores'] != null) ...[
        const Seccion('Valores que mejor y peor le han ido'),
        for (final v in [...(r['mejoresValores'] as List), ...(r['peoresValores'] as List)])
          ListTile(
            dense: true,
            title: Text('${(v as Map)['empresa']}', style: const TextStyle(fontSize: 13)),
            subtitle: Text('${v['ops']} operaciones', style: const TextStyle(fontSize: 11, color: gris)),
            trailing: Text('${signo(v['resultado'] as num)}${euros((v['resultado'] as num).toDouble())}',
                style: TextStyle(color: colorDe(v['resultado'] as num))),
          ),
      ],
      const Seccion('Año a año'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final a in porAnio)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorDe((a['pct'] as num)).withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('${a['anio']}: ${signo(a['pct'] as num)}${numero((a['pct'] as num).toDouble(), 1)} %',
                  style: TextStyle(fontSize: 12, color: colorDe(a['pct'] as num))),
            ),
        ]),
      ),
    ];
  }
}

class _FilaPeso extends StatelessWidget {
  final String clave;
  final double inicial, actual;
  const _FilaPeso(this.clave, this.inicial, this.actual);

  @override
  Widget build(BuildContext context) {
    final cambio = actual - inicial;
    return ListTile(
      dense: true,
      title: Text(descripcion[clave] ?? clave, style: const TextStyle(fontSize: 13)),
      subtitle: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: (actual.abs() / 5).clamp(0.0, 1.0).toDouble(),
          minHeight: 4,
          backgroundColor: const Color(0x1A16211D),
          color: actual >= 0 ? verde : rojo,
        ),
      ),
      trailing: SizedBox(
        width: 74,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${actual >= 0 ? '+' : ''}${numero(actual, 2)}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (cambio.abs() >= 0.01)
              Text('${cambio > 0 ? '▲' : '▼'} ${numero(cambio.abs(), 2)}',
                  style: TextStyle(fontSize: 11, color: colorDe(cambio))),
          ],
        ),
      ),
    );
  }
}
