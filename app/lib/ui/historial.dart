import 'package:flutter/material.dart';

import '../simulador/modelos.dart';
import 'comun.dart';

class PantallaHistorial extends StatelessWidget {
  final Cartera cartera;
  const PantallaHistorial({super.key, required this.cartera});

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
                Expanded(child: Dato('Stop inicial', fmtPrecio(o.stopInicial, o.moneda == 'USD' ? r'$' : '€'))),
                Expanded(child: Dato('Sesiones', '${o.sesiones}')),
              ]),
              const SizedBox(height: 10),
              const Text('Lo que he aprendido', style: TextStyle(fontSize: 12, color: gris)),
              const SizedBox(height: 4),
              Text(o.leccion, style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
    ]);
  }
}
