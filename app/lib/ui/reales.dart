/// «Compradas por mí»: lo que el usuario ha comprado de verdad siguiendo a la app.
///
/// La app las lleva con las mismas reglas que las del simulador, pero no vende por él:
/// avisa con alarma cuando toca vender o mover el stop o el precio de venta, y él
/// apunta aquí sus compras y sus ventas.
library;

import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import '../simulador/motor.dart';
import 'comun.dart';
import 'detalle.dart';

/// Lo que hay que saber antes de fiarse de las alarmas.
const notaDeLasAlarmas =
    'Las alarmas siguen las reglas del simulador: no son una recomendación de inversión y '
    'la decisión es tuya. Analizo cada 20 minutos (Android puede retrasarlo), así que una '
    'alarma puede llegar tarde: un stop de verdad, mejor puesto también en tu bróker.';

/// Un número escrito a la española («13,45», «1.250,5») o con punto decimal.
double? leerNumero(String texto) {
  var t = texto.trim().replaceAll(' ', '').replaceAll('€', '').replaceAll(r'$', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  }
  return double.tryParse(t);
}

String _paraEditar(double x) => fmtPrecio(x, '').trim().replaceAll('.', '');

/// Pregunta a qué precio y cuántas acciones ha comprado y lo apunta. Devuelve true si
/// queda apuntada.
Future<bool> apuntarCompra(BuildContext context, Motor motor,
    {required String simbolo,
    required String empresa,
    required double precioSugerido,
    required int accionesSugeridas}) async {
  final precio = TextEditingController(text: _paraEditar(precioSugerido));
  final acciones = TextEditingController(text: '$accionesSugeridas');
  final mon = monedaDe(simbolo);
  String? error;
  final hecho = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, poner) => AlertDialog(
        title: Text('He comprado $empresa'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Precio al que la has comprado ($mon)'),
            ),
            TextField(
              controller: acciones,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Número de acciones'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: rojo, fontSize: 13)),
              ),
            const SizedBox(height: 12),
            const Text(notaDeLasAlarmas, style: TextStyle(fontSize: 12, color: gris)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                final p = leerNumero(precio.text);
                final n = int.tryParse(acciones.text.trim());
                if (p == null || p <= 0 || n == null || n <= 0) {
                  poner(() => error = 'Pon el precio y el número de acciones.');
                  return;
                }
                final e = motor.marcarComprada(simbolo, precio: p, acciones: n);
                if (e != null) {
                  poner(() => error = e);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Apuntar')),
        ],
      ),
    ),
  );
  return hecho == true;
}

/// Pregunta a qué precio ha vendido y lo apunta. Devuelve true si queda apuntada.
Future<bool> apuntarVenta(BuildContext context, Motor motor, Posicion p) async {
  final precio = TextEditingController(text: _paraEditar(p.ventaPrecio ?? p.ultimoPrecio));
  final mon = monedaDe(p.simbolo);
  String? error;
  final hecho = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, poner) => AlertDialog(
        title: Text('He vendido ${p.empresa}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Precio al que la has vendido ($mon)'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: rojo, fontSize: 13)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                final x = leerNumero(precio.text);
                if (x == null || x <= 0) {
                  poner(() => error = 'Pon el precio al que has vendido.');
                  return;
                }
                final e = motor.marcarVendida(p.simbolo, precio: x);
                if (e != null) {
                  poner(() => error = e);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Apuntar')),
        ],
      ),
    ),
  );
  return hecho == true;
}

void _decir(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}

/// La frase de la cabecera de «Compradas por mí»: lo invertido y cómo va.
String fraseDeLasReales(Cartera c) {
  final n = c.reales.length;
  final res = c.resultadoRealAbierto;
  final inv = c.invertidoReal;
  final p = inv > 0 ? res / inv * 100 : 0.0;
  return '${euros(inv)} en ${n == 1 ? '1 valor, sin vender. Si lo vendieras' : '$n valores, sin vender. Si los vendieras'} ahora: '
      '${signo(res)}${euros(res)} (${signo(p)}${pct(p)}), sin las comisiones de tu bróker.';
}

/// La sección «Compradas por mí» de la pantalla Hoy.
class SeccionReales extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  final Motor? motor;
  final VoidCallback? alCambiar;
  const SeccionReales(
      {super.key, required this.cartera, required this.almacen, this.motor, this.alCambiar});

  @override
  Widget build(BuildContext context) {
    final c = cartera;
    if (c.reales.isEmpty) return const SizedBox.shrink();
    final pendientes = c.reales.where((p) => p.tocaVender).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Seccion('Compradas por mí (${c.reales.length})'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(sinPartir(fraseDeLasReales(c)),
              style: TextStyle(fontSize: 13, color: colorDe(c.resultadoRealAbierto))),
          if (pendientes > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  pendientes == 1
                      ? 'Hay 1 que, según las reglas, toca vender.'
                      : 'Hay $pendientes que, según las reglas, toca vender.',
                  style: const TextStyle(fontSize: 13, color: rojo, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 4),
          const Text(notaDeLasAlarmas, style: TextStyle(fontSize: 12, color: gris)),
        ]),
      ),
      for (final p in c.reales)
        TarjetaReal(p: p, almacen: almacen, motor: motor, alCambiar: alCambiar),
    ]);
  }
}

/// Una comprada de verdad: lo que pagó, cómo va, el stop y el precio de venta que
/// marcan las reglas, y los botones para apuntar la venta.
class TarjetaReal extends StatelessWidget {
  final Posicion p;
  final Almacen almacen;
  final Motor? motor;
  final VoidCallback? alCambiar;
  const TarjetaReal(
      {super.key, required this.p, required this.almacen, this.motor, this.alCambiar});

  @override
  Widget build(BuildContext context) {
    final mon = monedaDe(p.simbolo);
    final m = motor;
    final vender = p.tocaVender;
    return Card(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: vender ? rojo : Colors.transparent, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => abrirDetalle(context, almacen, p.simbolo, posicion: p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(p.empresa,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                    color: ambar.withOpacity(0.18), borderRadius: BorderRadius.circular(10)),
                child: const Text('Comprada por ti',
                    style: TextStyle(color: ambar, fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ]),
            if (vender) ...[
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.notifications_active, color: rojo, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      'Toca vender: ${Motor.motivoEnClaro(p.ventaMotivo ?? '')}'
                      '${p.ventaPrecio == null ? '' : ' (${fmtPrecio(p.ventaPrecio!, mon)}'
                          '${p.ventaFecha == null ? '' : ', el ${fmtFecha(p.ventaFecha!)}'})'}.',
                      style: const TextStyle(color: rojo, fontWeight: FontWeight.w600)),
                ),
              ]),
            ],
            const SizedBox(height: 4),
            Text(
                '${p.acciones} acciones a ${fmtPrecio(p.precioCompra, mon)} · sesión '
                '${p.sesiones}${p.pasadaDePlazo ? ' (plazo de ${p.plazo} cumplido)' : '/${p.plazo}'}',
                style: const TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Dato('Invertido', euros(p.coste))),
              Expanded(child: Dato('Vale ahora', euros(p.valorActual))),
              Expanded(
                  child: Dato('Resultado',
                      '${signo(p.resultadoEur)}${euros(p.resultadoEur)}\n${signo(p.resultadoPct)}${pct(p.resultadoPct)}',
                      color: colorDe(p.resultadoEur))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: Dato('Ahora', fmtPrecio(p.ultimoPrecio, mon),
                      color: colorDe(p.ultimoPrecio - p.precioCompra))),
              Expanded(
                  child: Dato(p.stopSubido ? 'Stop subido' : 'Stop', fmtPrecio(p.stop, mon),
                      color: p.stopSubido ? ambar : rojo)),
              Expanded(
                  child: Dato(p.objetivoSubido ? 'Venta subida' : 'Precio de venta',
                      fmtPrecio(p.objetivo, mon),
                      color: verde)),
            ]),
            if (m != null) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                vender
                    ? FilledButton.icon(
                        onPressed: () => _vender(context, m),
                        icon: const Icon(Icons.sell, size: 18),
                        label: const Text('La he vendido'))
                    : OutlinedButton.icon(
                        onPressed: () => _vender(context, m),
                        icon: const Icon(Icons.sell_outlined, size: 18),
                        label: const Text('La he vendido')),
                TextButton(
                    onPressed: () => _dejar(context, m), child: const Text('Dejar de seguirla')),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _vender(BuildContext context, Motor m) async {
    if (await apuntarVenta(context, m, p)) alCambiar?.call();
  }

  Future<void> _dejar(BuildContext context, Motor m) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Dejar de seguir ${p.empresa}?'),
        content: const Text(
            'La quito de «Compradas por mí» sin apuntar ninguna venta y dejo de avisarte de '
            'ella.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitarla')),
        ],
      ),
    );
    if (si != true || !context.mounted) return;
    final e = m.dejarDeSeguir(p.simbolo);
    if (e != null) {
      _decir(context, e);
    } else {
      alCambiar?.call();
    }
  }
}

/// Botones de una orden de compra pendiente: pedir la alarma de compra o decir que ya
/// la ha comprado.
class BotonesDeOrden extends StatelessWidget {
  final Orden o;
  final Cartera cartera;
  final Motor motor;
  final int acciones;
  final VoidCallback? alCambiar;
  const BotonesDeOrden(
      {super.key,
      required this.o,
      required this.cartera,
      required this.motor,
      required this.acciones,
      this.alCambiar});

  @override
  Widget build(BuildContext context) {
    final puesta = cartera.vigiladas.contains(o.simbolo);
    final comprada = cartera.realDe(o.simbolo) != null;
    void alarma() {
      final e = motor.vigilarCompra(o.simbolo, !puesta);
      if (e != null) {
        _decir(context, e);
      } else {
        if (!puesta) {
          _decir(context,
              'Hecho: si el simulador entra en ${o.empresa}, sonará la alarma de compra.');
        }
        alCambiar?.call();
      }
    }

    return Wrap(spacing: 8, children: [
      if (!comprada)
        puesta
            ? FilledButton.tonalIcon(
                onPressed: alarma,
                icon: const Icon(Icons.notifications_active, size: 18),
                label: const Text('Alarma de compra puesta'))
            : OutlinedButton.icon(
                onPressed: alarma,
                icon: const Icon(Icons.notifications_none, size: 18),
                label: const Text('Avísame para comprarla')),
      if (!comprada)
        TextButton(
            onPressed: () async {
              final ok = await apuntarCompra(context, motor,
                  simbolo: o.simbolo,
                  empresa: o.empresa,
                  precioSugerido: o.entrada,
                  accionesSugeridas: acciones);
              if (ok) alCambiar?.call();
            },
            child: const Text('Ya la he comprado'))
      else
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('Ya la tienes en «Compradas por mí».',
              style: TextStyle(fontSize: 12, color: ambar)),
        ),
    ]);
  }
}

/// Botón de una operación abierta del simulador: «La he comprado» (o el aviso de que
/// ya está entre las compradas de verdad).
class BotonLaHeComprado extends StatelessWidget {
  final Posicion p;
  final Cartera cartera;
  final Motor motor;
  final VoidCallback? alCambiar;
  const BotonLaHeComprado(
      {super.key, required this.p, required this.cartera, required this.motor, this.alCambiar});

  @override
  Widget build(BuildContext context) {
    if (cartera.realDe(p.simbolo) != null) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('Ya la tienes en «Compradas por mí».',
            style: TextStyle(fontSize: 12, color: ambar)),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
          onPressed: () async {
            final ok = await apuntarCompra(context, motor,
                simbolo: p.simbolo,
                empresa: p.empresa,
                precioSugerido: p.ultimoPrecio,
                accionesSugeridas: p.acciones);
            if (ok) alCambiar?.call();
          },
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: const Text('La he comprado')),
    );
  }
}
