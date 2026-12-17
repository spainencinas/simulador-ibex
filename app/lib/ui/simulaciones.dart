import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';
import 'historial.dart' show botonVerEnGrafico, filasDeStop;

/// Simulaciones fuera de la cartera: mismas reglas, sin usar el capital.
class PantallaSimulaciones extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  const PantallaSimulaciones({super.key, required this.cartera, required this.almacen});

  @override
  Widget build(BuildContext context) {
    final c = cartera;
    final cerradas = c.operacionesSombra;
    final propias = c.operaciones;

    String aciertos(List<Operacion> l) =>
        l.isEmpty ? '—' : pct(l.where((o) => o.acierto).length / l.length * 100);
    double media(List<Operacion> l) =>
        l.isEmpty ? 0 : l.map((o) => o.resultadoPct).reduce((a, b) => a + b) / l.length;
    final previstas = c.sombraEjecutadas + c.sombraNoEjecutadas;

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const Seccion('Simulaciones fuera de la cartera'),
      const Vacio(
          'Además de la cartera, simulo con las mismas reglas otras operaciones: valores que se '
          'quedan cerca del umbral o que no caben, y compras a mitad de sesión cuando la cartera '
          'está llena. No usan tu capital y no te envían avisos; sirven para que aprenda antes y '
          'para comparar.'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Row(children: const [
              Expanded(child: Text('')),
              Expanded(child: Text('Fuera', style: TextStyle(color: gris, fontSize: 12))),
              Expanded(child: Text('Cartera', style: TextStyle(color: gris, fontSize: 12))),
            ]),
            const SizedBox(height: 6),
            _fila('Operaciones cerradas', '${cerradas.length}', '${propias.length}'),
            _fila('Aciertos', aciertos(cerradas), aciertos(propias)),
            _fila(
                'Resultado medio',
                cerradas.isEmpty ? '—' : '${signo(media(cerradas))}${pct(media(cerradas))}',
                propias.isEmpty ? '—' : '${signo(media(propias))}${pct(media(propias))}'),
            _fila(
                'Previsiones de entrada',
                previstas == 0 ? '—' : '${c.sombraEjecutadas} de $previstas',
                c.ordenesEjecutadas + c.ordenesNoEjecutadas == 0
                    ? '—'
                    : '${c.ordenesEjecutadas} de ${c.ordenesEjecutadas + c.ordenesNoEjecutadas}'),
          ]),
        ),
      ),
      Seccion('Órdenes pendientes (${c.ordenesSombra.length})'),
      if (c.ordenesSombra.isEmpty) const Vacio('Ninguna ahora mismo. Se crean tras el cierre.'),
      for (final o in c.ordenesSombra)
        ListTile(
          dense: true,
          onTap: () => abrirDetalle(context, almacen, o.simbolo, cartera: c),
          title: Text(o.empresa),
          subtitle: Text(
              'Compra a ${fmtPrecio(o.entrada, monedaDe(o.simbolo))} · stop '
              '${fmtPrecio(o.stop, monedaDe(o.simbolo))} · objetivo '
              '${fmtPrecio(o.objetivo, monedaDe(o.simbolo))}',
              style: const TextStyle(fontSize: 12, color: gris)),
          trailing: Text(
              nombreSesion(
                  mercadoDeSimbolo(o.simbolo),
                  sesionVigente(mercadoDeSimbolo(o.simbolo), o.validaDesde, DateTime.now()),
                  DateTime.now()),
              style: const TextStyle(fontSize: 12, color: gris)),
        ),
      Seccion('Abiertas (${c.posicionesSombra.length})'),
      if (c.posicionesSombra.isEmpty) const Vacio('Ninguna abierta.'),
      for (final p in c.posicionesSombra)
        ListTile(
          dense: true,
          onTap: () => abrirDetalle(context, almacen, p.simbolo, posicion: p),
          title: Text('${p.empresa}'
              '${p.ruptura ? ' · subida fuerte' : (p.origen == 'escape' ? ' · al momento' : (p.intradia ? ' · a mitad de sesión' : ''))}'),
          subtitle: Text(
              'Desde ${fmtFecha(p.fechaEntrada)} · entrada ${fmtPrecio(p.entrada, monedaDe(p.simbolo))}'
              ' · ahora ${fmtPrecio(p.ultimoPrecio, monedaDe(p.simbolo))}'
              ' · stop ${fmtPrecio(p.stop, monedaDe(p.simbolo))}'
              '${p.stopSubido ? ' (subido; el inicial era ${fmtPrecio(p.stopInicial, monedaDe(p.simbolo))})' : ''}',
              style: const TextStyle(fontSize: 12, color: gris)),
          trailing: Text('${signo(p.resultadoPct)}${pct(p.resultadoPct)}',
              style: TextStyle(color: colorDe(p.resultadoPct), fontWeight: FontWeight.w600)),
        ),
      const Seccion('Cerradas'),
      if (cerradas.isEmpty) const Vacio('Todavía no se ha cerrado ninguna.'),
      for (final o in cerradas.take(100))
        ExpansionTile(
          shape: const Border(),
          leading: Icon(o.acierto ? Icons.check_circle : Icons.cancel,
              color: o.acierto ? verde : rojo, size: 20),
          title: Text(
              '${o.empresa}'
              '${o.ruptura ? ' · subida fuerte' : (o.origen == 'escape' ? ' · al momento' : (o.intradia ? ' · a mitad de sesión' : ''))}',
              style: const TextStyle(fontSize: 14)),
          subtitle: Text(
              '${fmtFecha(o.fechaEntrada)} → ${fmtFecha(o.fechaSalida)} · ${o.motivoSalida}',
              style: const TextStyle(fontSize: 11, color: gris)),
          trailing: Text('${signo(o.resultadoPct)}${pct(o.resultadoPct)}',
              style: TextStyle(color: colorDe(o.resultadoPct), fontWeight: FontWeight.w600)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...filasDeStop(o),
            const SizedBox(height: 10),
            Text(o.leccion, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 4),
            botonVerEnGrafico(context, almacen, c, o),
          ],
        ),
    ]);
  }

  Widget _fila(String etiqueta, String fuera, String cartera) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(etiqueta, style: const TextStyle(fontSize: 13))),
          Expanded(
              child: Text(fuera,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
          Expanded(
              child: Text(cartera,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
        ]),
      );
}
