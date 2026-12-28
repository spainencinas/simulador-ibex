import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analisis/dividendos.dart';
import '../analisis/estrategia.dart';
import '../analisis/indicadores.dart';
import '../analisis/noticias.dart';
import '../analisis/patrones.dart';
import '../datos/almacen.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'escenarios.dart';
import 'grafico.dart';
import 'operacion.dart';
import 'podcasts.dart';

/// Abre la ficha de un valor. Con [posicion] (una operación abierta) u [operacion] (una
/// cerrada) enseña además esa operación: sus datos y, sobre el gráfico, la compra, el
/// stop con sus subidas, el objetivo y la venta.
void abrirDetalle(BuildContext context, Almacen al, String simbolo,
    {Cartera? cartera, Posicion? posicion, Operacion? operacion}) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => PantallaDetalle(
        almacen: al,
        simbolo: simbolo,
        cartera: cartera,
        posicion: posicion,
        operacion: operacion),
  ));
}

/// Cómo se lee una operación dibujada sobre el gráfico.
String leyendaDelTrazo(TrazoOperacion t) {
  final subido = t.pasos.isNotEmpty;
  final asegura = t.stopAhora > t.entrada;
  if (t.cerrada) {
    return 'Punto blanco: la compra; el otro punto, la venta. Escalera roja: el stop'
        '${subido ? ' (la línea de puntos es donde empezó)' : ', que no llegó a moverse'}. '
        'Zona verde: lo que podía ganar; roja: lo que arriesgaba'
        '${asegura ? '; verde fuerte: lo que el stop ya aseguraba' : ''}.';
  }
  return 'Punto blanco: la compra. Escalera roja: el stop, que solo sube'
      '${subido ? ' (la línea de puntos es donde empezó)' : ''}. '
      'Zona verde: lo que puede ganar; roja: lo que arriesga'
      '${asegura ? '; verde fuerte: lo que el stop ya asegura' : ''}.';
}

class PantallaDetalle extends StatelessWidget {
  final Almacen almacen;
  final String simbolo;
  final Cartera? cartera;
  final Posicion? posicion;
  final Operacion? operacion;

  const PantallaDetalle({
    super.key,
    required this.almacen,
    required this.simbolo,
    this.cartera,
    this.posicion,
    this.operacion,
  });

  @override
  Widget build(BuildContext context) {
    final serie = almacen.leerReciente(simbolo);
    final empresa = nombreDe(simbolo);
    if (serie == null || serie.velas.length < 2) {
      return Scaffold(
          appBar: AppBar(title: Text(empresa)),
          body: const Vacio('Todavía no hay datos de este valor.'));
    }
    final mon = monedaDe(simbolo);
    final ind = Indicadores.de(serie);
    final n = serie.velas.length;
    final i = n - 1;
    final ult = serie.velas[i];
    final varDia = (ult.cierre / serie.velas[i - 1].cierre - 1) * 100;
    // Con una operación se dibuja su tramo (de antes de la compra a hoy o a la venta);
    // sin ella, el último año
    final abierta = posicion, cerradaOp = operacion;
    final tramo = abierta != null
        ? ventanaDeOperacion(serie.velas, abierta.fechaEntrada)
        : (cerradaOp != null
            ? ventanaDeOperacion(serie.velas, cerradaOp.fechaEntrada, salida: cerradaOp.fechaSalida)
            : null);
    final desde = tramo?.desde ?? (n > 250 ? n - 250 : 0);
    final hasta = tramo?.hasta ?? n;
    final velasVista = serie.velas.sublist(desde, hasta);
    final TrazoOperacion? trazo = tramo == null
        ? null
        : (abierta != null
            ? TrazoOperacion.dePosicion(velasVista, abierta)
            : TrazoOperacion.deOperacion(velasVista, cerradaOp!));
    final pesos = cartera?.pesos ?? pesosIniciales;
    final indice = almacen.leerReciente(indiceDe(mercadoDeSimbolo(simbolo)));
    final cond = condicionesEn(serie, ind, i,
        mercadoBajista: indice != null && mercadoBajistaEn(indice, ult.fecha),
        liquidezMin: liquidezMinimaPara(cartera?.importePorOperacion ?? 10000));
    final punt = cond == null ? null : puntuar(cond, pesos);
    final div = infoDividendo(serie);
    final patrones = patronesEn(serie, ind, i);
    final atr = ind.atr14[i];
    final plan = atr == null
        ? null
        : planOrden(ult.cierre, atr, cartera?.retroceso ?? retrocesoInicial, usd: esEeuu(simbolo));
    // El repaso de escenarios: el que se guardó con la orden de compra, si la hay; y a
    // qué distancia queda el stop (el de la operación, el de la orden o el de siempre)
    Orden? orden;
    for (final o in cartera?.ordenes ?? const <Orden>[]) {
      if (o.simbolo == simbolo) orden = o;
    }
    final double stopPct = abierta != null && abierta.entrada > 0
        ? (abierta.entrada - abierta.stopInicial) / abierta.entrada * 100
        : (orden?.planPrevisto.riesgoPct ?? plan?.riesgoPct ?? 5.0);

    return Scaffold(
      appBar: AppBar(title: Text(empresa)),
      body: ListView(padding: const EdgeInsets.only(bottom: 30), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(fmtPrecio(ult.cierre, mon),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            Text('${signo(varDia)}${pct(varDia)}',
                style: TextStyle(color: colorDe(varDia), fontSize: 16)),
            const SizedBox(width: 8),
            // (ocupa lo que quede: si no cabe en una línea, parte en dos)
            Expanded(
              child: Text('${mercadoDe(simbolo)} · ${fmtFecha(ult.fecha)}',
                  textAlign: TextAlign.end, style: const TextStyle(color: gris, fontSize: 12)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: GraficoPrecio(
            cierres: [for (final v in velasVista) v.cierre],
            mm14: ind.mm14.sublist(desde, hasta),
            mm200: ind.mm200.sublist(desde, hasta),
            velas: trazo == null ? null : velasVista,
            operacion: trazo,
          ),
        ),
        if (trazo != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(leyendaDelTrazo(trazo), style: const TextStyle(fontSize: 12, color: gris)),
          ),
        if (abierta != null) ...[
          const Seccion('Esta operación'),
          DatosDePosicion(abierta),
        ] else if (cerradaOp != null) ...[
          const Seccion('Esta operación (cerrada)'),
          DatosDeOperacion(cerradaOp),
          if (trazo == null)
            const Vacio('Es anterior a los precios que guardo: no puedo dibujarla en el gráfico.'),
        ],
        if (cerradaOp == null) ...[
          const Seccion('Y si pasa algo: repaso de escenarios'),
          RepasoEnFicha(
              almacen: almacen,
              simbolo: simbolo,
              stopPct: stopPct,
              guardado: abierta == null ? (orden?.escenarios ?? const []) : const []),
        ],
        const Seccion('Indicadores'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Row(children: [
                Expanded(child: Dato('Media 14', fmtPrecio(ind.mm14[i] ?? 0, mon))),
                Expanded(child: Dato('Media 50', fmtPrecio(ind.mm50[i] ?? 0, mon))),
                Expanded(child: Dato('Media 200', fmtPrecio(ind.mm200[i] ?? 0, mon))),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Dato('RSI 14', numero(ind.rsi14[i] ?? 0, 1))),
                Expanded(child: Dato('ATR 14', fmtPrecio(atr ?? 0, mon))),
                Expanded(child: Dato('Volumen relativo', numero(ind.volRel[i] ?? 0, 2))),
              ]),
            ]),
          ),
        ),
        const Seccion('Velas y patrones de la última sesión'),
        if (patrones.isEmpty) const Vacio('Ningún patrón de velas claro.'),
        for (final pt in patrones)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(
                pt.neutral
                    ? Icons.remove
                    : (pt.alcista ? Icons.arrow_upward : Icons.arrow_downward),
                size: 18,
                color: pt.neutral ? gris : (pt.alcista ? verde : rojo)),
            title: Text(pt.nombre, style: const TextStyle(fontSize: 14)),
            subtitle: Text(pt.explicacion, style: const TextStyle(fontSize: 12, color: gris)),
          ),
        if (cond != null) ...[
          Seccion('Puntuación ${punt!.toStringAsFixed(1)} · umbral ${(cartera?.umbral ?? umbralInicial).toStringAsFixed(1)}'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in cond.entries)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(e.value ? Icons.check_circle : Icons.circle_outlined,
                      size: 16,
                      color: !e.value ? gris : ((pesos[e.key] ?? 0) >= 0 ? verde : rojo)),
                  label: Text(
                      '${nombreCorto[e.key]} ${(pesos[e.key] ?? 0) >= 0 ? '+' : ''}${(pesos[e.key] ?? 0).toStringAsFixed(1)}',
                      style: TextStyle(fontSize: 12, color: e.value ? null : gris)),
                ),
            ]),
          ),
        ],
        if (plan != null && posicion == null) ...[
          const Seccion('Si pusiera hoy la orden de compra'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(child: Dato('Precio de compra', fmtPrecio(plan.entrada, mon))),
                Expanded(
                    child: Dato('Stop loss', '${fmtPrecio(plan.stop, mon)}\n−${pct(plan.riesgoPct)}',
                        color: rojo)),
                Expanded(
                    child: Dato('Objetivo', '${fmtPrecio(plan.objetivo, mon)}\n+${pct(plan.beneficioPct)}',
                        color: verde)),
              ]),
            ),
          ),
        ],
        if (posicion != null) ...[
          const Seccion('Por qué compré'),
          for (final m in posicion!.motivos) Vacio(m),
        ],
        const Seccion('Dividendos'),
        _dividendos(serie.dividendos, div, mon),
        const Seccion('En los podcasts y en YouTube'),
        PodcastsDeUnValor(almacen: almacen, simbolo: simbolo),
        const Seccion('Noticias'),
        _Noticias(nombreNoticias(simbolo), ingles: esEeuu(simbolo)),
      ]),
    );
  }

  Widget _dividendos(List<Dividendo> divs, InfoDividendo div, String mon) {
    if (divs.isEmpty) return const Vacio('No consta ningún dividendo.');
    final ultimos = divs.reversed.take(6).toList();
    String consejo;
    if (div.proximaFecha == null) {
      consejo = 'Sin pago previsto en los próximos 4 meses.';
    } else {
      final dias = div.diasHastaProximo ?? 0;
      consejo = 'Próximo pago estimado hacia el ${fmtFecha(div.proximaFecha!)} '
          '(dentro de $dias días, ~${fmtPrecio(div.proximoImporte ?? 0, mon)} por acción). ';
      if (div.atractivoProximo) {
        consejo += 'Buen momento para tenerlo en cuenta: hay que comprar antes de la fecha ex-dividendo. '
            'Ese día la cotización suele bajar lo mismo que el dividendo.';
      } else {
        consejo += 'Fecha estimada según el año pasado: confírmala en la web de la CNMV.';
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Dato('Rentabilidad 12 meses', pct(div.rentabilidadPct), color: verde)),
            Expanded(child: Dato('Pagado 12 meses', '${fmtPrecio(div.importe12m, mon)}/acción')),
          ]),
          const SizedBox(height: 10),
          Text(consejo, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          for (final d in ultimos)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Text(fmtFecha(d.fecha), style: const TextStyle(color: gris, fontSize: 12)),
                const Spacer(),
                Text(fmtPrecio(d.importe, mon), style: const TextStyle(fontSize: 12)),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _Noticias extends StatefulWidget {
  final String empresa;
  final bool ingles;
  const _Noticias(this.empresa, {this.ingles = false});

  @override
  State<_Noticias> createState() => _NoticiasState();
}

class _NoticiasState extends State<_Noticias> {
  late final Future<ResumenNoticias> _futuro =
      buscarNoticias(widget.empresa, ingles: widget.ingles);

  @override
  Widget build(BuildContext context) => FutureBuilder<ResumenNoticias>(
        future: _futuro,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
                padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
          }
          final r = snap.data;
          if (r == null || r.noticias.isEmpty) {
            return const Vacio('No he encontrado noticias recientes.');
          }
          final tono = r.tono;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Vacio('Tono de la última semana: ${tono > 0.2 ? 'positivo' : tono < -0.2 ? 'negativo' : 'neutro'} '
                '(${numero(tono, 2)})'),
            for (final n in r.noticias)
              ListTile(
                dense: true,
                leading: Icon(
                    n.tono > 0
                        ? Icons.arrow_upward
                        : n.tono < 0
                            ? Icons.arrow_downward
                            : Icons.remove,
                    color: colorDe(n.tono),
                    size: 18),
                title: Text(n.titulo, style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                    '${n.fuente}${n.fecha == null ? '' : ' · ${fmtFecha(n.fecha!)}'}',
                    style: const TextStyle(fontSize: 11, color: gris)),
                onTap: () => launchUrl(Uri.parse(n.enlace),
                    mode: LaunchMode.externalApplication),
              ),
          ]);
        },
      );
}
