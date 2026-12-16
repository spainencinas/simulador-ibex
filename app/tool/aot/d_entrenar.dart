// Comprobación del compilador nativo: el repaso del histórico y las subidas fuertes.
// ignore_for_file: avoid_print
import 'package:simulador_ibex/simulador/backtest.dart';

void main(List<String> args) {
  if (args.isEmpty) return;
  print(entrenarConHistorico({'ruta': args.first, 'mercado': 'espana'}));
  print(probarSubidasFuertes({'ruta': args.first, 'mercado': 'espana'}));
}
