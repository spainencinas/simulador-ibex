import 'dart:isolate';

import 'package:flutter/material.dart';

import '../analisis/estrategia.dart';
import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/backtest.dart';
import '../simulador/modelos.dart';
import '../simulador/motor.dart';
import 'comun.dart';

/// Función de nivel superior: el cierre solo captura [args].
Future<Map<String, dynamic>> _lanzarEntrenamiento(Map<String, dynamic> args) =>
    Isolate.run(() => entrenarConHistorico(args));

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
      const Seccion('Entrenar con el histórico'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Recorro el pasado día a día como si fuera en tiempo real: decido, compro, pongo el stop, '
              'vendo y aprendo de cada operación. Al acabar puedes aplicar lo aprendido.',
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
          backgroundColor: Colors.white10,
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
