/// Ejecución periódica en segundo plano, aunque la app esté cerrada.
///
/// Android lanza el ciclo del simulador cada 20 minutos (como mínimo; si el
/// móvil está en ahorro de batería puede retrasarlo). Cada ciclo descarga
/// precios, vigila stops, objetivos y noticias, y tras el cierre de cada bolsa
/// (Madrid y Nueva York) la analiza entera y prepara las compras siguientes.
library;

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../simulador/motor.dart';
import 'notificaciones.dart';

const _tareaAntigua = 'ciclo_simulador';
const _tarea = 'ciclo_simulador_v2';

@pragma('vm:entry-point')
void despachador() {
  Workmanager().executeTask((tarea, datos) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final ahora = DateTime.now();
    final madrid = horaMadrid(ahora);
    final minutos = madrid.hour * 60 + madrid.minute;
    final laborable = madrid.weekday <= 5;
    // Laborables de 8:00 a 23:30 (Madrid y luego Nueva York, que cierra a las 22:00);
    // fines de semana de 9:00 a 21:00 (solo noticias de lo que tengo).
    final dentro = laborable
        ? minutos >= 8 * 60 && minutos <= 23 * 60 + 30
        : minutos >= 9 * 60 && minutos <= 21 * 60;
    if (!dentro) return true;

    Almacen? al;
    try {
      al = await Almacen.abrir();
      final motor = Motor(al);
      final avisos = await motor.ciclo();
      final estado = al.leerJson('fondo') ?? <String, dynamic>{};
      final dia = '${madrid.year}-${madrid.month}-${madrid.day}';
      estado['hoy'] = estado['dia'] == dia ? ((estado['hoy'] as num?) ?? 0) + 1 : 1;
      estado['dia'] = dia;
      estado['ultima'] = ahora.millisecondsSinceEpoch;
      estado['duracionSeg'] = DateTime.now().difference(ahora).inSeconds;
      estado['ejecuciones'] = ((estado['ejecuciones'] as num?) ?? 0) + 1;
      estado.remove('error');
      al.guardarJson('fondo', estado);
      await notificar(avisos);

      // Una vez al día, tras el cierre de Nueva York, repasa el histórico y
      // ajusta sus reglas sin que haya que pulsar nada.
      if (motor.entrenamientoPendiente(DateTime.now())) {
        final aviso = await motor.entrenarAutomatico();
        if (aviso != null) await notificar([aviso]);
      }
      // El radar se entrena la primera vez (y luego una vez por semana)
      await motor.entrenarRadarSiToca();
    } catch (e) {
      try {
        final estado = al?.leerJson('fondo') ?? <String, dynamic>{};
        estado['error'] = '$e';
        estado['fechaError'] = ahora.millisecondsSinceEpoch;
        al?.guardarJson('fondo', estado);
      } catch (_) {}
    }
    return true;
  });
}

Future<void> programarSegundoPlano() async {
  await Workmanager().initialize(despachador, isInDebugMode: false);
  await Workmanager().cancelByUniqueName(_tareaAntigua);
  await Workmanager().registerPeriodicTask(
    _tarea,
    _tarea,
    frequency: const Duration(minutes: 20),
    initialDelay: const Duration(minutes: 1),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingWorkPolicy.keep,
    backoffPolicy: BackoffPolicy.linear,
    backoffPolicyDelay: const Duration(minutes: 5),
  );
}
