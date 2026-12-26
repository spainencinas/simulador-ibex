import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

enum _Filtro { todos, senal, ibex, continuo, nasdaq, dividendo }

class PantallaOportunidades extends StatefulWidget {
  final Almacen almacen;
  final Cartera cartera;
  const PantallaOportunidades({super.key, required this.almacen, required this.cartera});

  @override
  State<PantallaOportunidades> createState() => _PantallaOportunidadesState();
}

class _PantallaOportunidadesState extends State<PantallaOportunidades> {
  _Filtro _filtro = _Filtro.todos;
  String _busqueda = '';

  @override
  Widget build(BuildContext context) {
    final rEs = widget.almacen.leerJson('ranking');
    final rUs = widget.almacen.leerJson('ranking_eeuu');
    List<Map<String, dynamic>> lista0(Map<String, dynamic>? r) =>
        ((r?['lista'] as List?) ?? const []).map((e) => e as Map<String, dynamic>).toList();
    final todos = [...lista0(rEs), ...lista0(rUs)]
      ..sort((a, b) => (b['punt'] as num).compareTo(a['punt'] as num));
    final umbral = widget.cartera.umbral;
    DateTime? fechaDe(Map<String, dynamic>? r) => r?['fecha'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((r!['fecha'] as num).toInt());
    final fEs = fechaDe(rEs), fUs = fechaDe(rUs);
    final conSenal = todos.where((e) => (e['punt'] as num) >= umbral).length;

    final q = _busqueda.trim().toLowerCase();
    final lista = todos.where((e) {
      if (q.isNotEmpty &&
          !(e['empresa'] as String).toLowerCase().contains(q) &&
          !(e['simbolo'] as String).toLowerCase().contains(q)) {
        return false;
      }
      return switch (_filtro) {
        _Filtro.todos => true,
        _Filtro.senal => (e['punt'] as num) >= umbral,
        _Filtro.ibex => e['mercado'] == 'IBEX 35',
        _Filtro.continuo => e['mercado'] == 'Continuo',
        _Filtro.nasdaq => e['mercado'] == 'Nasdaq',
        _Filtro.dividendo => ((e['divRent'] as num?) ?? 0) >= 3,
      };
    }).toList();
    if (_filtro == _Filtro.dividendo) {
      lista.sort((a, b) => ((b['divRent'] as num?) ?? 0).compareTo((a['divRent'] as num?) ?? 0));
    }

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Seccion(todos.isEmpty ? 'Ranking del mercado' : 'Ranking · ${todos.length} valores'),
      if (fEs != null || fUs != null)
        Vacio([
          if (fEs != null) 'Bolsa española: cierre del ${fmtFecha(fEs)}',
          if (fUs != null) 'Nasdaq: cierre del ${fmtFecha(fUs)}',
        ].join(' · ')),
      Vacio('Compro cuando la puntuación supera ${umbral.toStringAsFixed(1)}. '
          'Hoy lo superan $conSenal. Toca un valor para ver su gráfico, noticias y dividendos.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: TextField(
          decoration: InputDecoration(
            hintText: 'Buscar empresa',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: linea)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: linea)),
          ),
          onChanged: (v) => setState(() => _busqueda = v),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(children: [
          for (final f in _Filtro.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(switch (f) {
                  _Filtro.todos => 'Todos',
                  _Filtro.senal => 'Señal de compra',
                  _Filtro.ibex => 'IBEX 35',
                  _Filtro.continuo => 'Continuo',
                  _Filtro.nasdaq => 'Nasdaq',
                  _Filtro.dividendo => 'Dividendo ≥ 3 %',
                }),
                selected: _filtro == f,
                onSelected: (_) => setState(() => _filtro = f),
              ),
            ),
        ]),
      ),
      if (todos.isEmpty)
        const Vacio('Todavía no hay análisis. Se hace tras el cierre de cada bolsa '
            '(17:45 Madrid y 22:15 Nueva York, hora española) o al pulsar actualizar en "Hoy".'),
      if (todos.isNotEmpty && lista.isEmpty) const Vacio('Ningún valor cumple el filtro.'),
      for (final e in lista) _Fila(e, umbral, widget.almacen, widget.cartera),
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
    final div = (e['divRent'] as num?)?.toDouble() ?? 0;
    final supera = punt >= umbral;
    final enCartera = c.posiciones.any((p) => p.simbolo == e['simbolo']);
    final partes = <String>[
      (e['mercado'] as String?) ?? '',
      'RSI ${numero((e['rsi'] as num).toDouble(), 0)}',
      if (div > 0) 'div. ${numero(div, 1)} %',
      if (tono != null) 'noticias ${tono > 0.2 ? '+' : tono < -0.2 ? '−' : '='}',
    ];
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
                fontWeight: FontWeight.w700, color: supera ? verde : gris)),
      ),
      title: Row(children: [
        Flexible(child: Text(e['empresa'] as String, overflow: TextOverflow.ellipsis)),
        if (enCartera)
          const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Icon(Icons.work_outline, size: 16, color: ambar),
          ),
      ]),
      subtitle: Text(partes.where((p) => p.isNotEmpty).join(' · '),
          style: const TextStyle(fontSize: 12, color: gris)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(fmtPrecio((e['cierre'] as num).toDouble(), monedaDe(e['simbolo'] as String))),
          Text('${signo(varDia)}${pct(varDia)}',
              style: TextStyle(fontSize: 12, color: colorDe(varDia))),
        ],
      ),
    );
  }
}
