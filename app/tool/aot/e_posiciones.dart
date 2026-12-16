// Comprobación del compilador nativo: órdenes, posiciones (con el stop que sube) y ventas.
// ignore_for_file: avoid_print
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/simulador/motor.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) return;
  final motor = Motor(Almacen(args.first));
  final c = motor.cargarCartera();
  final avisos = await motor.probarOrdenes(c, DateTime.now());
  print(avisos.length);
  motor.guardarCartera(c);
}
