/// El repaso de escenarios de un valor, en pantalla.
library;

import 'package:flutter/material.dart';

import '../analisis/escenarios.dart';
import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/motor.dart';
import 'comun.dart';

/// La letra pequeña del repaso.
String notaDelRepaso(double stopPct) =>
    'Qué hizo este valor en las $sesionesDeEscenario sesiones de cada caso y en cuántos habría '
    'saltado un stop a −${numero(stopPct, 1)} % de la compra (el de esta operación). Es lo que '
    'pasó otras veces, no lo que va a pasar; con pocos casos, el dato vale poco.';

/// Un escenario: título, cuántos casos, qué hizo el valor y qué habría pasado con el stop.
class FilaEscenario extends StatelessWidget {
  final ResultadoEscenario r;
  final String nombreIndice;
  const FilaEscenario(this.r, this.nombreIndice, {super.key});

  /// Un porcentaje con su signo y un decimal («+2,5 %»); lo que redondea a cero, sin signo.
  static String _p(double x) {
    final cero = double.parse(x.abs().toStringAsFixed(1)) == 0;
    return '${cero ? '' : (x > 0 ? '+' : '−')}${numero(x.abs(), 1)} %';
  }

  @override
  Widget build(BuildContext context) {
    final casos = r.casos == 1 ? '1 caso' : '${r.casos} casos';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(r.titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (r.enMarcha)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                  color: ambar.withOpacity(0.18), borderRadius: BorderRadius.circular(10)),
              child: const Text('Se está dando ahora',
                  style: TextStyle(color: ambar, fontSize: 11, fontWeight: FontWeight.w600)),
            ),
        ]),
        if (r.enMarcha && r.cual.isNotEmpty)
          Text(r.cual[0].toUpperCase() + r.cual.substring(1),
              style: const TextStyle(fontSize: 12, color: ambar)),
        const SizedBox(height: 2),
        if (r.casos == 0)
          const Text('Sin casos desde que cotiza.', style: TextStyle(fontSize: 13, color: gris))
        else ...[
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$casos${r.pocosCasos ? ' (pocos)' : ''} · '),
              TextSpan(
                  text: _p(r.mediaPct),
                  style: TextStyle(color: colorDe(r.mediaPct), fontWeight: FontWeight.w600)),
              TextSpan(text: ' de media (el $nombreIndice ${_p(r.indicePct)})'),
            ]),
            style: const TextStyle(fontSize: 13),
          ),
          Text(
              'Subió en ${r.subio} de ${r.casos} · peor ${_p(r.peorPct)} · '
              'el stop habría saltado en ${r.tocoStop} de ${r.casos}',
              style: const TextStyle(fontSize: 12, color: gris)),
        ],
        Text(r.comoSeMide, style: const TextStyle(fontSize: 11, color: gris)),
      ]),
    );
  }
}

/// La tarjeta con todos los escenarios de un valor.
class TarjetaEscenarios extends StatelessWidget {
  final List<ResultadoEscenario> lista;
  final String simbolo;
  final double stopPct;
  const TarjetaEscenarios(
      {super.key, required this.lista, required this.simbolo, required this.stopPct});

  @override
  Widget build(BuildContext context) {
    final nombreIndice = nombreDe(indiceDe(mercadoDeSimbolo(simbolo)));
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final r in lista) FilaEscenario(r, nombreIndice),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(notaDelRepaso(stopPct), style: const TextStyle(fontSize: 12, color: gris)),
          ),
        ]),
      ),
    );
  }
}

/// Abre el repaso de escenarios en una hoja desde abajo.
void mostrarEscenarios(BuildContext context,
    {required String empresa,
    required String simbolo,
    required List<ResultadoEscenario> lista,
    required double stopPct}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (ctx, desplazar) => ListView(controller: desplazar, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('Repaso de escenarios: $empresa',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        ),
        TarjetaEscenarios(lista: lista, simbolo: simbolo, stopPct: stopPct),
      ]),
    ),
  );
}

/// En la ficha de un valor: el repaso que se guardó con la orden o, si no lo hay, un
/// botón para hacerlo en el momento (hay que leer todo el histórico: tarda un poco).
class RepasoEnFicha extends StatefulWidget {
  final Almacen almacen;
  final String simbolo;
  final double stopPct;
  final List<ResultadoEscenario> guardado;
  const RepasoEnFicha(
      {super.key,
      required this.almacen,
      required this.simbolo,
      required this.stopPct,
      this.guardado = const []});

  @override
  State<RepasoEnFicha> createState() => _RepasoEnFichaState();
}

class _RepasoEnFichaState extends State<RepasoEnFicha> {
  List<ResultadoEscenario>? _lista;

  @override
  Widget build(BuildContext context) {
    final lista = _lista ?? (widget.guardado.isEmpty ? null : widget.guardado);
    if (lista != null) {
      if (lista.isEmpty) {
        return const Vacio('No tengo histórico suficiente de este valor para el repaso.');
      }
      return TarjetaEscenarios(lista: lista, simbolo: widget.simbolo, stopPct: widget.stopPct);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
            onPressed: () => setState(() => _lista =
                Motor(widget.almacen).repasoDe(widget.simbolo, widget.stopPct)),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Repasar escenarios (guerra, petróleo…)')),
      ),
    );
  }
}
