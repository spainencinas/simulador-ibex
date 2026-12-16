// Comprobación del compilador nativo: el motor entero (ciclo y repaso diario).
// ignore_for_file: avoid_print
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/simulador/motor.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) return;
  final motor = Motor(Almacen(args.first));
  final avisos = await motor.ciclo(manual: true);
  print(avisos.length);
  final aviso = await motor.entrenarAutomatico();
  print(aviso?.texto);
}
