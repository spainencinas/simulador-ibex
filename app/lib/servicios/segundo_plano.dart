/// Ejecución periódica en segundo plano (aunque la app esté cerrada).
library;

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../datos/almacen.dart';
import '../simulador/motor.dart';
import 'notificaciones.dart';

const _tarea = 'ciclo_simulador';

@pragma('vm:entry-point')
void despachador() {
  Workmanager().executeTask((tarea, datos) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final ahora = DateTime.now();
    // Solo en días laborables, de 8:30 a 19:30
    final minutos = ahora.hour * 60 + ahora.minute;
    if (ahora.weekday > 5 || minutos < 8 * 60 + 30 || minutos > 19 * 60 + 30) {
      return true;
    }
    try {
      final al = await Almacen.abrir();
      final avisos = await Motor(al).ciclo();
      await notificar(avisos);
    } catch (_) {}
    return true;
  });
}

Future<void> programarSegundoPlano() async {
  await Workmanager().initialize(despachador, isInDebugMode: false);
  await Workmanager().registerPeriodicTask(
    _tarea,
    _tarea,
    frequency: const Duration(minutes: 30),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingWorkPolicy.keep,
  );
}
