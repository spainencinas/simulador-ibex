// Comprobación del compilador nativo: los datos del simulador y su guardado.
// ignore_for_file: avoid_print
import 'dart:convert';

import 'package:simulador_ibex/simulador/modelos.dart';

void main(List<String> args) {
  if (args.isEmpty) return;
  final c = Cartera.fromJson(jsonDecode(args.first) as Map<String, dynamic>);
  for (final p in c.posiciones) {
    print('${p.empresa} ${p.stopSubido} ${p.resultadoPctSiVendeA(p.stop)}');
  }
  for (final o in c.operaciones) {
    print('${o.empresa} ${o.stopAlVender} ${o.stopSubido} ${o.subidasStop}');
  }
  print(jsonEncode(c.toJson()));
}
