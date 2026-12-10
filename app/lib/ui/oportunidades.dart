import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

class PantallaOportunidades extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;
  const PantallaOportunidades({super.key, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final r = almacen.leerJson('ranking');
    final lista = ((r?['lista'] as List?) ?? const [])
        .map((e) => e as Map<String, dynamic>)
        .toList();
    final umbral = cartera.umbral;
    final fecha = r?['fecha'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((r!['fecha'] as num).toInt());

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Seccion(fecha == null
          ? 'Ranking del mercado'
          : 'Ranking con el cierre del ${fmtFecha(fecha)}'),
      Vacio('Compro cuando la puntuación supera ${umbral.toStringAsFixed(1)}. '
          'Toca un valor para ver su gráfico, noticias y dividendos.'),
      if (lista.isEmpty) const Vacio('Todavía no hay análisis. Pulsa actualizar en "Hoy".'),
      for (final e in lista) _Fila(e, umbral, almacen, cartera),
    ]);
  }
}

class _Fila extends StatelessWidget {
  final Map<String, dynamic> e;
  final double umbral;
  final Almacen al;
  final Cartera c;
  const _Fila(this.e, this.umbral, this.al, this.c);

  @override
  Widget build(BuildContext context) {
    final punt = (e['punt'] as num).toDouble();
    final varDia = (e['var'] as num).toDouble();
    final tono = (e['tono'] as num?)?.toDouble();
    final supera = punt >= umbral;
    final enCartera = c.posiciones.any((p) => p.simbolo == e['simbolo']);
    return ListTile(
      onTap: () => abrirDetalle(context, al, e['simbolo'] as String, cartera: c),
      leading: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (supera ? verde : gris).withOpacity(0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(punt.toStringAsFixed(1),
            style: TextStyle(
                fontWeight: FontWeight.w700, color: supera ? verde : Colors.white70)),
      ),
      title: Row(children: [
        Flexible(child: Text(e['empresa'] as String, overflow: TextOverflow.ellipsis)),
        if (enCartera)
          const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Icon(Icons.work_outline, size: 16, color: ambar),
          ),
      ]),
      subtitle: Text(
          'RSI ${numero((e['rsi'] as num).toDouble(), 0)}'
          '${tono == null ? '' : ' · noticias ${tono > 0.2 ? '+' : tono < -0.2 ? '−' : '='}'}',
          style: const TextStyle(fontSize: 12, color: gris)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(fmtPrecio((e['cierre'] as num).toDouble())),
          Text('${signo(varDia)}${pct(varDia)}',
              style: TextStyle(fontSize: 12, color: colorDe(varDia))),
        ],
      ),
    );
  }
}
