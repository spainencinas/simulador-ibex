import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../simulador/motor.dart';
import '../version.dart';
import 'actualizar.dart';
import 'comun.dart';

/// Capital de la cartera simulada y reparto entre operaciones.
class PantallaConfiguracion extends StatefulWidget {
  final Motor motor;
  const PantallaConfiguracion({super.key, required this.motor});

  @override
  State<PantallaConfiguracion> createState() => _PantallaConfiguracionState();
}

class _PantallaConfiguracionState extends State<PantallaConfiguracion> {
  late final TextEditingController _capital;
  late final TextEditingController _importe;
  late int _maxOps;
  late bool _alMomento;
  late String _rotacion;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = widget.motor.cargarCartera();
    _capital = TextEditingController(text: c.capitalInicial.toStringAsFixed(0));
    _importe = TextEditingController(text: c.importePorOperacion.toStringAsFixed(0));
    _maxOps = c.maxOperaciones;
    _alMomento = c.compraAlMomento;
    _rotacion = c.rotacion;
  }

  @override
  void dispose() {
    _capital.dispose();
    _importe.dispose();
    super.dispose();
  }

  double? _num(TextEditingController t) => double.tryParse(t.text.trim());

  void _repartir() {
    final capital = _num(_capital);
    if (capital == null) return;
    setState(() => _importe.text = (capital / _maxOps).floor().toString());
  }

  void _guardar() {
    final capital = _num(_capital);
    final importe = _num(_importe);
    if (capital == null || importe == null) {
      setState(() => _error = 'Escribe las cantidades en euros, sin decimales.');
      return;
    }
    final al = widget.motor.al;
    if (!al.cogerBloqueo()) {
      setState(() => _error = 'El simulador está analizando ahora mismo. Prueba en un minuto.');
      return;
    }
    try {
      final c = widget.motor.cargarCartera();
      final antes = c.capitalInicial;
      final error = c.configurar(capital: capital, importe: importe, maxOps: _maxOps);
      if (error != null) {
        setState(() => _error = error);
        return;
      }
      c.compraAlMomento = _alMomento;
      c.rotacion = _rotacion;
      c.avisar(
          'info',
          'Configuración cambiada',
          'Capital: ${euros(capital)}${antes != capital ? ' (antes ${euros(antes)})' : ''}. '
              'Hasta $_maxOps operaciones a la vez, de ${euros(importe)} cada una. '
              'Compra al momento si un valor con orden se escapa hacia arriba: '
              '${_alMomento ? 'sí' : 'no'}.');
      widget.motor.guardarCartera(c);
    } finally {
      al.soltarBloqueo();
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final capital = _num(_capital) ?? 0;
    final importe = _num(_importe) ?? 0;
    final usado = importe * _maxOps;
    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Cartera simulada', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text(
          'Es dinero ficticio: pon lo que invertirías de verdad para que las simulaciones se parezcan a tu caso.',
          style: TextStyle(color: gris, fontSize: 13),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _capital,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Capital de la cartera',
            suffixText: '€',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        Text('Operaciones abiertas a la vez: $_maxOps'),
        Slider(
          value: _maxOps.toDouble(),
          min: 1,
          max: 10,
          divisions: 9,
          label: '$_maxOps',
          onChanged: (v) => setState(() => _maxOps = v.round()),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _importe,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Importe por operación',
            suffixText: '€',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _repartir,
            icon: const Icon(Icons.pie_chart_outline),
            label: Text('Repartir el capital en $_maxOps partes iguales'),
          ),
        ),
        if (capital > 0 && importe > 0)
          Text(
            usado > capital
                ? 'Con $_maxOps operaciones de ${euros(importe)} necesitarías ${euros(usado)}: '
                    'cuando no quede liquidez, no abrirá más.'
                : 'Si abre $_maxOps operaciones usará ${euros(usado)} '
                    '(${numero(usado / capital * 100, 0)} % del capital).',
            style: const TextStyle(color: gris, fontSize: 13),
          ),
        const SizedBox(height: 12),
        const Text(
          'Si cambias el capital con operaciones abiertas, se mantienen: solo cambia la liquidez disponible.',
          style: TextStyle(color: gris, fontSize: 12),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _alMomento,
          onChanged: (v) => setState(() => _alMomento = v),
          title: const Text('Comprar al momento si se escapa'),
          subtitle: const Text(
              'Si un valor con orden de compra no baja a mi precio y se va hacia arriba, lo compro '
              'al precio que haya en ese momento en vez de dejarlo pasar. Sale más caro que la '
              'orden prevista; en Aprendizaje verás cómo van unas compras y otras.',
              style: TextStyle(fontSize: 12)),
        ),
        const SizedBox(height: 12),
        const Text('Si un valor pierde fuerza y hay otro mejor',
            style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text(
            'Con la cartera llena: si un valor que llevo ya no tiene los puntos con los que lo '
            'compré y hay otro con más esperando sitio, puedo venderlo para comprar el otro. En '
            'el repaso de 20 años cambiar así no ha dado más que esperar; mido cada cambio y lo '
            'verás en Aprender.',
            style: TextStyle(fontSize: 12, color: gris)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'vender', label: Text('Venderlo')),
            ButtonSegment(value: 'avisar', label: Text('Proponerlo')),
            ButtonSegment(value: 'no', label: Text('Nada')),
          ],
          selected: {_rotacion},
          onSelectionChanged: (v) => setState(() => _rotacion = v.first),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: rojo)),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _guardar,
          icon: const Icon(Icons.check),
          label: const Text('Guardar'),
        ),
        const SizedBox(height: 28),
        const Divider(),
        Row(children: [
          Expanded(
            child: Text('Versión de la app: $versionApp',
                style: const TextStyle(color: gris, fontSize: 13)),
          ),
          TextButton.icon(
            onPressed: () => comprobarAhora(context),
            icon: const Icon(Icons.system_update),
            label: const Text('Buscar actualizaciones'),
          ),
        ]),
      ]),
    );
  }
}
