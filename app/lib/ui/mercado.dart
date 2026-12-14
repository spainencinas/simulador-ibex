import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';
import 'oportunidades.dart';

/// Pestaña Mercado: el escáner (análisis y conclusiones de cada bolsa) y el
/// ranking de todos los valores.
class PantallaMercado extends StatefulWidget {
  final Almacen almacen;
  final Cartera cartera;
  const PantallaMercado({super.key, required this.almacen, required this.cartera});

  @override
  State<PantallaMercado> createState() => _PantallaMercadoState();
}

class _PantallaMercadoState extends State<PantallaMercado> {
  int _vista = 0;

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Escáner'), icon: Icon(Icons.radar)),
                ButtonSegment(value: 1, label: Text('Ranking'), icon: Icon(Icons.leaderboard)),
              ],
              selected: {_vista},
              onSelectionChanged: (s) => setState(() => _vista = s.first),
            ),
          ),
        ),
        Expanded(
          child: _vista == 0
              ? _Escaner(almacen: widget.almacen, cartera: widget.cartera)
              : PantallaOportunidades(almacen: widget.almacen, cartera: widget.cartera),
        ),
      ]);
}

class _Escaner extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;
  const _Escaner({required this.almacen, required this.cartera});

  String _cuando(DateTime d) {
    final hoy = DateTime.now();
    final hora = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == hoy.year && d.month == hoy.month && d.day == hoy.day) return 'hoy a las $hora';
    return 'el ${fmtFecha(d)} a las $hora';
  }

  @override
  Widget build(BuildContext context) {
    final escaneos = [
      for (final m in Mercado.values) almacen.leerJson('escaneo_${m.name}'),
    ].whereType<Map<String, dynamic>>().toList();

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const Vacio(
          'Con la bolsa abierta reviso todos los valores en cada análisis: cuánto se mueven, el '
          'volumen, las velas y los patrones. De los que suben con fuerza escribo un análisis, '
          'una conclusión y si los compraría.'),
      if (escaneos.isEmpty)
        const Vacio('Todavía no hay ningún escaneo. Pulsa actualizar en "Hoy".'),
      for (final e in escaneos) ..._bolsa(context, e),
    ]);
  }

  List<Widget> _bolsa(BuildContext context, Map<String, dynamic> e) {
    final hora = DateTime.fromMillisecondsSinceEpoch((e['hora'] as num).toInt());
    final sesion = DateTime.fromMillisecondsSinceEpoch((e['sesion'] as num).toInt());
    final usd = e['mercado'] == 'eeuu';
    final moneda = usd ? r'$' : '€';
    List<Map<String, dynamic>> lista(String k) =>
        ((e[k] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    final fuertes = lista('fuertes');
    final caidas = lista('caidas');
    final alcistas = lista('patronesAlcistas');
    final bajistas = lista('patronesBajistas');
    final varIndice = (e['indiceVar'] as num?)?.toDouble();

    return [
      Seccion('${e['etiqueta']} · sesión del ${fmtFecha(sesion)}'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Dato('Suben', '${e['suben']}', color: verde)),
              Expanded(child: Dato('Bajan', '${e['bajan']}', color: rojo)),
              Expanded(
                  child: Dato('Índice',
                      varIndice == null ? '—' : '${signo(varIndice)}${pct(varIndice)}',
                      color: varIndice == null ? null : colorDe(varIndice))),
            ]),
            const SizedBox(height: 10),
            const Text('Conclusión', style: TextStyle(fontSize: 11, color: gris)),
            const SizedBox(height: 2),
            Text(e['conclusion'] as String, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Text(
                '${e['enCurso'] == true ? 'Sesión en curso' : 'Sesión cerrada'} · '
                '${e['analizados']} valores escaneados ${_cuando(hora)}',
                style: const TextStyle(fontSize: 11, color: gris)),
          ]),
        ),
      ),
      if (fuertes.isNotEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Text('Suben con fuerza', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      for (final f in fuertes)
        Card(
          child: ExpansionTile(
            shape: const Border(),
            leading: Icon(f['senal'] == true ? Icons.bolt : Icons.trending_up,
                color: f['senal'] == true ? ambar : verde),
            title: Row(children: [
              Expanded(child: Text(f['empresa'] as String, overflow: TextOverflow.ellipsis)),
              Text('+${numero((f['var'] as num).toDouble(), 1)} %',
                  style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
            ]),
            subtitle: Text(f['conclusion'] as String, style: const TextStyle(fontSize: 12)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Análisis', style: TextStyle(fontSize: 11, color: gris)),
              const SizedBox(height: 2),
              Text(f['analisis'] as String, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              Text('Decisión: ${f['decision'] ?? 'pendiente'}',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: f['senal'] == true ? ambar : null)),
              if (f['historico'] != null) ...[
                const SizedBox(height: 6),
                Text('${f['historico']}', style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 4),
              Text(
                  'Precio ${fmtPrecio((f['cierre'] as num).toDouble(), moneda)} · '
                  'volumen ${numero((f['volRel'] as num).toDouble(), 1)} veces lo normal · '
                  'RSI ${numero((f['rsi'] as num).toDouble(), 0)}',
                  style: const TextStyle(fontSize: 11, color: gris)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      abrirDetalle(context, almacen, f['simbolo'] as String, cartera: cartera),
                  child: const Text('Ver gráfico y noticias'),
                ),
              ),
            ],
          ),
        ),
      if (caidas.isNotEmpty)
        _resumen(context, 'Caen con fuerza', rojo,
            [for (final c in caidas) (c['simbolo'] as String, '${c['empresa']} ${numero((c['var'] as num).toDouble(), 1)} %')]),
      if (alcistas.isNotEmpty)
        _resumen(context, 'Velas y patrones alcistas', verde, [
          for (final a in alcistas)
            (a['simbolo'] as String, '${a['empresa']}: ${(a['patrones'] as List).join(', ')}')
        ]),
      if (bajistas.isNotEmpty)
        _resumen(context, 'Velas y patrones bajistas', rojo, [
          for (final b in bajistas)
            (b['simbolo'] as String, '${b['empresa']}: ${(b['patrones'] as List).join(', ')}')
        ]),
    ];
  }

  Widget _resumen(BuildContext context, String titulo, Color color, List<(String, String)> filas) =>
      Card(
        child: ExpansionTile(
          shape: const Border(),
          leading: Icon(Icons.circle, size: 12, color: color),
          title: Text('$titulo (${filas.length})', style: const TextStyle(fontSize: 14)),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          children: [
            for (final f in filas.take(40))
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(f.$2, style: const TextStyle(fontSize: 13)),
                onTap: () => abrirDetalle(context, almacen, f.$1, cartera: cartera),
              ),
          ],
        ),
      );
}
