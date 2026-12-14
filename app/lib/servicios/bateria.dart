/// Permiso para que Android no detenga el análisis en segundo plano.
library;

import 'package:flutter/services.dart';

const _canal = MethodChannel('simulador/bateria');

/// true si la app ya puede trabajar sin restricciones de batería.
Future<bool> sinRestriccionesBateria() async {
  try {
    return await _canal.invokeMethod<bool>('sinRestricciones') ?? true;
  } catch (_) {
    return true;
  }
}

/// Abre el aviso del sistema para quitar las restricciones de batería.
Future<void> pedirSinRestriccionesBateria() async {
  try {
    await _canal.invokeMethod<bool>('pedirSinRestricciones');
  } catch (_) {}
}

const _sistema = MethodChannel('simulador/sistema');

/// Abre la pantalla de ajustes de Android de esta app (para quitarle los
/// límites de batería a mano).
Future<void> abrirAjustesApp() async {
  try {
    await _sistema.invokeMethod<bool>('abrirAjustes');
  } catch (_) {}
}
