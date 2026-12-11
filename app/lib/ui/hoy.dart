import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

class PantallaHoy extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  final bool ocupado;
  final bool bateriaLibre;
  final String progreso;
  final Future<void> Function() alActualizar;
  final Future<void> Function() alPedirBateria;
  final VoidCallback alConfigurar;

  const PantallaHoy({
    super.key,
    required this.cartera,
    required this.almacen,
    required this.ocupado,
    required this.progreso,
    required this.bateriaLibre,
    required this.alActualizar,
    required this.alPedirBateria,
    required this.alConfigurar,
  });

  @override
  Widget build(BuildContext context) {
    final c = cartera;
    return RefreshIndicator(
      onRefresh: alActualizar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _cabecera(context),
          _estado(context),
          if (!bateriaLibre) _avisoBateria(context),
          const Seccion('Órdenes de compra para la próxima sesión'),
          if (c.ordenes.isEmpty)
            const Vacio('No hay órdenes de compra. Tras el cierre de cada bolsa analizo el mercado y fijo los precios de compra.'),
          for (final o in c.ordenes) _TarjetaOrden(o, c, almacen),
          Seccion('Operaciones abiertas (${c.posiciones.length}/${c.maxOperaciones})'),
          if (c.posiciones.isEmpty) const Vacio('Ninguna operación abierta.'),
          for (final p in c.posiciones) _TarjetaPosicion(p, almacen),
          const Seccion('Avisos'),
          if (c.avisos.isEmpty) const Vacio('Todavía no hay avisos.'),
          for (final a in c.avisos.take(40)) _FilaAviso(a),
        ],
      ),
    );
  }

  Widget _cabecera(BuildContext context) {
    final c = cartera;
    final mes = c.rentabilidadMesPct;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF1B3A2F), Color(0xFF12201B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Cartera simulada', style: TextStyle(color: gris, fontSize: 13)),
        const SizedBox(height: 4),
        Text(euros(c.valorTotal),
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
        Text('${signo(c.rentabilidadTotalPct)}${pct(c.rentabilidadTotalPct)} sobre ${euros(c.capitalInicial)} iniciales',
            style: TextStyle(color: colorDe(c.rentabilidadTotalPct))),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Dato('Este mes', '${signo(mes)}${pct(mes)}', color: colorDe(mes))),
          Expanded(child: Dato('Liquidez', euros(c.caja))),
          Expanded(child: Dato('Invertido', euros(c.valorPosiciones))),
        ]),
        const SizedBox(height: 12),
        Text('Objetivo del mes: +10 %', style: const TextStyle(fontSize: 11, color: gris)),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (mes / 10).clamp(0.0, 1.0).toDouble(),
            minHeight: 6,
            backgroundColor: Colors.white10,
            color: mes >= 10 ? verde : ambar,
          ),
        ),
      ]),
    );
  }

  Widget _avisoBateria(BuildContext context) => Card(
        color: const Color(0xFF3A2E12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.battery_alert, color: ambar),
              SizedBox(width: 8),
              Expanded(
                child: Text('Permite que trabaje en segundo plano',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 6),
            const Text(
                'Android puede frenar el análisis automático para ahorrar batería. '
                'Si lo permites, vigilará stops, objetivos y noticias aunque la app esté cerrada.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: alPedirBateria, child: const Text('Permitir')),
            ),
          ]),
        ),
      );

  String _hora(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _cuando(DateTime d) {
    final hoy = DateTime.now();
    if (d.year == hoy.year && d.month == hoy.month && d.day == hoy.day) return 'hoy a las ${_hora(d)}';
    return 'el ${fmtFecha(d)} a las ${_hora(d)}';
  }

  Widget _estado(BuildContext context) {
    final ult = cartera.ultimaActualizacion;
    final fondo = almacen.leerJson('fondo');
    final ultFondo = fondo?['ultima'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((fondo!['ultima'] as num).toInt());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(children: [
        if (ocupado) ...[
          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Text(progreso, style: const TextStyle(color: gris, fontSize: 12))),
        ] else
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                ult == null ? 'Sin datos todavía' : 'Actualizado ${_cuando(ult)}',
                style: const TextStyle(color: gris, fontSize: 12),
              ),
              Text(
                ultFondo == null
                    ? 'El análisis automático empezará en unos minutos'
                    : 'Análisis automático: ${_cuando(ultFondo)}',
                style: const TextStyle(color: gris, fontSize: 11),
              ),
            ]),
          ),
        IconButton(
          onPressed: ocupado ? null : alConfigurar,
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Configuración',
        ),
        IconButton(
          onPressed: ocupado ? null : alActualizar,
          icon: const Icon(Icons.refresh),
          tooltip: 'Actualizar',
        ),
      ]),
    );
  }
}

class _TarjetaOrden extends StatelessWidget {
  final Orden o;
  final Cartera c;
  final Almacen al;
  const _TarjetaOrden(this.o, this.c, this.al);

  @override
  Widget build(BuildContext context) {
    final plan = o.planPrevisto;
    final mon = monedaDe(o.simbolo);
    final usd = esEeuu(o.simbolo);
    final cambio = usd && c.cambioUsd > 0 ? c.cambioUsd : 1.0;
    final acciones = (c.importePorOperacion * cambio / plan.entrada).floor();
    final mercado = mercadoDeSimbolo(o.simbolo);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => abrirDetalle(context, al, o.simbolo, cartera: c),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.shopping_cart_outlined, color: verde, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Orden de compra: ${o.empresa}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              Text(o.puntuacion.toStringAsFixed(1),
                  style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            Text(
                '$acciones acciones · ${euros(acciones * plan.entrada / cambio)} · '
                '${nombreMercado(mercado)}, abre a las ${aperturaEnEspana(mercado, DateTime.now())}',
                style: const TextStyle(color: gris)),
            const SizedBox(height: 4),
            Text(
                'Orden limitada para ${nombreSesion(mercado, o.validaDesde, DateTime.now())}: '
                'solo compro si el precio baja a '
                '${fmtPrecio(plan.entrada, mon)} (cerró a ${fmtPrecio(o.precioReferencia, mon)}, '
                '−${pct(o.retrocesoPct)}). Si no llega, la orden caduca.',
                style: const TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Dato('Precio de compra', fmtPrecio(plan.entrada, mon))),
              Expanded(
                  child: Dato('Stop loss', '${fmtPrecio(plan.stop, mon)}\n−${pct(plan.riesgoPct)}',
                      color: rojo)),
              Expanded(
                  child: Dato('Objetivo', '${fmtPrecio(plan.objetivo, mon)}\n+${pct(plan.beneficioPct)}',
                      color: verde)),
            ]),
            const SizedBox(height: 8),
            for (final m in o.motivos)
              Text(m, style: const TextStyle(fontSize: 12, color: gris)),
          ]),
        ),
      ),
    );
  }
}

class _TarjetaPosicion extends StatelessWidget {
  final Posicion p;
  final Almacen al;
  const _TarjetaPosicion(this.p, this.al);

  @override
  Widget build(BuildContext context) {
    final mon = monedaDe(p.simbolo);
    final rango = p.objetivo - p.stop;
    final avance = rango > 0 ? ((p.ultimoPrecio - p.stop) / rango).clamp(0.0, 1.0).toDouble() : 0.0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => abrirDetalle(context, al, p.simbolo, posicion: p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(p.empresa,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              Text('${signo(p.resultadoEur)}${euros(p.resultadoEur)}',
                  style: TextStyle(color: colorDe(p.resultadoEur), fontWeight: FontWeight.w700)),
            ]),
            Text(
                '${p.acciones} acciones · desde ${fmtFecha(p.fechaEntrada)}'
                '${p.intradia ? ' (a mitad de sesión)' : ''} · sesión ${p.sesiones}/20 · '
                '${signo(p.resultadoPct)}${pct(p.resultadoPct)}',
                style: const TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Dato('Entrada', fmtPrecio(p.entrada, mon))),
              Expanded(child: Dato('Ahora', fmtPrecio(p.ultimoPrecio, mon), color: colorDe(p.ultimoPrecio - p.entrada))),
              Expanded(child: Dato('Stop', fmtPrecio(p.stop, mon), color: rojo)),
              Expanded(child: Dato('Objetivo', fmtPrecio(p.objetivo, mon), color: verde)),
            ]),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: avance,
                minHeight: 6,
                backgroundColor: rojo.withOpacity(0.25),
                color: verde,
              ),
            ),
            const SizedBox(height: 4),
            const Row(children: [
              Text('stop', style: TextStyle(fontSize: 10, color: gris)),
              Spacer(),
              Text('objetivo', style: TextStyle(fontSize: 10, color: gris)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _FilaAviso extends StatelessWidget {
  final Aviso a;
  const _FilaAviso(this.a);

  @override
  Widget build(BuildContext context) {
    final (IconData icono, Color color) = switch (a.tipo) {
      'plan' => (Icons.event_note, ambar),
      'compra' => (Icons.shopping_cart, verde),
      'venta' => (Icons.trending_up, verde),
      'stop' => (Icons.trending_down, rojo),
      _ => (Icons.info_outline, gris),
    };
    return ExpansionTile(
      leading: Icon(icono, color: color),
      title: Text(a.titulo, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
          '${fmtFecha(a.fecha)} ${a.fecha.hour.toString().padLeft(2, '0')}:${a.fecha.minute.toString().padLeft(2, '0')}',
          style: const TextStyle(fontSize: 11, color: gris)),
      childrenPadding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(a.texto, style: const TextStyle(fontSize: 13))],
    );
  }
}
