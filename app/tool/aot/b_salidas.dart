// Comprobación del compilador nativo: la medición de las formas de mover el stop.
// ignore_for_file: avoid_print
import 'package:simulador_ibex/simulador/backtest.dart';

void main(List<String> args) {
  if (args.isEmpty) return;
  print(medirSalidas({'ruta': args.first, 'mercado': 'espana'}));
}
