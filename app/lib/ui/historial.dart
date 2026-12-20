import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

/// El stop de una operación cerrada: el inicial, el modificado (dónde estaba al vender)
/// y, si se subió, cada subida con su fecha.
List<Widget> filasDeStop(Operacion o) {
  final mon = o.moneda == 'USD' ? r'$' : '€';
  final alVender = o.stopAlVender;
  final subido = o.stopSubido;
  final String modificado;
  if (alVender == null || subido == null) {
    modificado = 'Sin registrar';
  } else if (!subido) {
    modificado = 'No se movió';
  } else {
    modificado = fmtPrecio(alVender, mon);
  }
  final veces = o.subidasStop;
  return [
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Dato('Stop inicial', fmtPrecio(o.stopInicial, mon), color: rojo)),
      Expanded(
          child: Dato('Stop modificado', modificado, color: subido == true ? ambar : null)),
      Expanded(child: Dato('Objetivo', fmtPrecio(o.objetivo, mon), color: verde)),
    ]),
    if (subido == true && o.cambiosStop.isNotEmpty) ...[
      const SizedBox(height: 6),
      Text('El stop se subió ${veces == 1 ? 'una vez' : '$veces veces'}: ${subidasDeStop(o)}',
          style: const TextStyle(fontSize: 12, color: gris)),
    ] else if (subido == true) ...[
      const SizedBox(height: 6),
      const Text('El stop se subió al precio de compra cuando la operación ya ganaba lo que arriesgaba.',
          style: TextStyle(fontSize: 12, color: gris)),
    ] else if (subido == null) ...[
      const SizedBox(height: 6),
      const Text(
          'Esta operación es de una versión anterior, que no guardaba si el stop se movió.',
          style: TextStyle(fontSize: 12, color: gris)),
    ],
  ];
}

/// Las subidas del stop de una operación, con su fecha. Si son muchas, la primera y las
/// tres últimas.
String subidasDeStop(Operacion o) {
  final mon = o.moneda == 'USD' ? r'$' : '€';
  String una(CambioStop x) => '${fmtDiaMes(x.fecha)} a ${fmtPrecio(x.stop, mon)}';
  final c = o.cambiosStop;
  if (c.length <= 5) return c.map(una).join(' · ');
  return '${una(c.first)} · … · ${c.sublist(c.length - 3).map(una).join(' · ')}';
}

/// "15/12": día y mes, para las listas de subidas del stop.
String fmtDiaMes(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Botón de una operación cerrada que abre su ficha con la compra, el stop y la venta
/// dibujados sobre el gráfico.
Widget botonVerEnGrafico(BuildContext context, Almacen almacen, Cartera cartera, Operacion o) =>
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
            padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
        onPressed: () =>
            abrirDetalle(context, almacen, o.simbolo, cartera: cartera, operacion: o),
        icon: const Icon(Icons.show_chart, size: 18),
        label: const Text('Verla en el gráfico'),
      ),
    );

class PantallaHistorial extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  const PantallaHistorial({super.key, required this.cartera, required this.almacen});

  @override
  Widget build(BuildContext context) {
    final ops = cartera.operaciones;
    final gan = ops.where((o) => o.acierto).toList();
    final per = ops.where((o) => !o.acierto).toList();
    final sumaGan = gan.fold<double>(0, (a, o) => a + o.resultadoEur);
    final sumaPer = per.fold<double>(0, (a, o) => a + o.resultadoEur);
    double media(List<Operacion> l) =>
        l.isEmpty ? 0 : l.map((o) => o.resultadoPct).reduce((a, b) => a + b) / l.length;

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const Seccion('Fiabilidad del simulador'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Row(children: [
              Expanded(child: Dato('Operaciones', '${ops.length}')),
              Expanded(
                  child: Dato('Aciertos',
                      ops.isEmpty ? '—' : pct(gan.length / ops.length * 100))),
              Expanded(
                  child: Dato('Factor beneficio',
                      sumaPer < 0 ? numero(sumaGan / -sumaPer, 2) : '—')),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Dato('Ganancia media', '+${pct(media(gan))}', color: verde)),
              Expanded(child: Dato('Pérdida media', pct(media(per)), color: rojo)),
              Expanded(
                  child: Dato('Resultado', '${signo(sumaGan + sumaPer)}${euros(sumaGan + sumaPer)}',
                      color: colorDe(sumaGan + sumaPer))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: Dato(
                      'Previsiones de entrada cumplidas',
                      cartera.ordenesEjecutadas + cartera.ordenesNoEjecutadas == 0
                          ? '—'
                          : '${cartera.ordenesEjecutadas} de '
                              '${cartera.ordenesEjecutadas + cartera.ordenesNoEjecutadas}')),
              Expanded(
                  child: Dato('Precio de compra actual',
                      'cierre − ${numero(cartera.retroceso, 2)} × ATR')),
            ]),
            const SizedBox(height: 10),
            const Text(
              'Para saber si es fiable hacen falta al menos 50 operaciones. '
              'Un factor de beneficio por encima de 1,3 empieza a ser bueno.',
              style: TextStyle(fontSize: 12, color: gris),
            ),
          ]),
        ),
      ),
      if (cartera.operacionesReales.isNotEmpty) ...[
        const Seccion('Mis operaciones de verdad'),
        _ResumenReales(cartera.operacionesReales),
        for (final o in cartera.operacionesReales)
          Card(
            child: ListTile(
              leading: Icon(o.acierto ? Icons.check_circle : Icons.cancel,
                  color: o.acierto ? verde : rojo),
              title: Text(o.empresa),
              subtitle: Text(
                  '${fmtFecha(o.fechaEntrada)} a ${fmtFecha(o.fechaSalida)} · ${o.acciones} acciones · '
                  'compra ${fmtPrecio(o.entrada, o.moneda == 'USD' ? r'$' : '€')}, venta '
                  '${fmtPrecio(o.salida, o.moneda == 'USD' ? r'$' : '€')} · ${o.motivoSalida}',
                  style: const TextStyle(fontSize: 12, color: gris)),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${signo(o.resultadoEur)}${euros(o.resultadoEur)}',
                      style:
                          TextStyle(color: colorDe(o.resultadoEur), fontWeight: FontWeight.w600)),
                  Text('${signo(o.resultadoPct)}${pct(o.resultadoPct)}',
                      style: TextStyle(fontSize: 12, color: colorDe(o.resultadoPct))),
                ],
              ),
            ),
          ),
      ],
      const Seccion('Operaciones cerradas'),
      if (ops.isEmpty) const Vacio('Todavía no se ha cerrado ninguna operación.'),
      for (final o in ops)
        Card(
          child: ExpansionTile(
            shape: const Border(),
            leading: Icon(o.acierto ? Icons.check_circle : Icons.cancel,
                color: o.acierto ? verde : rojo),
            title: Text('${o.empresa}'
                '${o.origen == 'escape' ? ' · al momento' : (o.intradia ? ' · a mitad de sesión' : '')}'),
            subtitle: Text('${fmtFecha(o.fechaEntrada)} → ${fmtFecha(o.fechaSalida)} · ${o.motivoSalida}',
                style: const TextStyle(fontSize: 12, color: gris)),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${signo(o.resultadoEur)}${euros(o.resultadoEur)}',
                    style: TextStyle(color: colorDe(o.resultadoEur), fontWeight: FontWeight.w600)),
                Text('${signo(o.resultadoPct)}${pct(o.resultadoPct)}',
                    style: TextStyle(fontSize: 12, color: colorDe(o.resultadoPct))),
              ],
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Dato('Entrada', fmtPrecio(o.entrada, o.moneda == 'USD' ? r'$' : '€'))),
                Expanded(child: Dato('Salida', fmtPrecio(o.salida, o.moneda == 'USD' ? r'$' : '€'))),
                Expanded(child: Dato('Sesiones', '${o.sesiones}')),
              ]),
              const SizedBox(height: 10),
              ...filasDeStop(o),
              const SizedBox(height: 10),
              const Text('Lo que he aprendido', style: TextStyle(fontSize: 12, color: gris)),
              const SizedBox(height: 4),
              Text(o.leccion, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              botonVerEnGrafico(context, almacen, cartera, o),
            ],
          ),
        ),
    ]);
  }
}

/// Lo que suman las operaciones de verdad que el usuario ha apuntado como vendidas.
class _ResumenReales extends StatelessWidget {
  final List<Operacion> ops;
  const _ResumenReales(this.ops);

  @override
  Widget build(BuildContext context) {
    final total = ops.fold<double>(0, (a, o) => a + o.resultadoEur);
    final ganadas = ops.where((o) => o.acierto).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Text(
          sinPartir('${ops.length == 1 ? '1 operación cerrada' : '${ops.length} operaciones cerradas'}, '
              '$ganadas con ganancia. Resultado: ${signo(total)}${euros(total)}, sin las '
              'comisiones de tu bróker.'),
          style: TextStyle(fontSize: 13, color: colorDe(total))),
    );
  }
}
