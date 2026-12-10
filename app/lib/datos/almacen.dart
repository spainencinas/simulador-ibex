/// Guardado local de series y del estado de la cartera (archivos JSON).
///
/// Cada valor tiene dos archivos:
/// - el histórico completo (30-40 años), que solo usa el entrenamiento;
/// - las últimas 400 sesiones, que usa el simulador en tiempo real. Así el
///   análisis en segundo plano es rápido y gasta poca batería.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'serie.dart';

const int velasRecientes = 400;

class Almacen {
  final String ruta;
  Almacen(this.ruta);

  static Future<Almacen> abrir() async {
    final dir = await getApplicationDocumentsDirectory();
    final ruta = '${dir.path}/simulador';
    await Directory(ruta).create(recursive: true);
    return Almacen(ruta);
  }

  String _limpio(String simbolo) => simbolo.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');
  String _archivoSerie(String simbolo) => '$ruta/serie_${_limpio(simbolo)}.json';
  String _archivoReciente(String simbolo) => '$ruta/rec_${_limpio(simbolo)}.json';

  Serie? _leer(String archivo) {
    final f = File(archivo);
    if (!f.existsSync()) return null;
    try {
      return Serie.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void _escribir(String archivo, Map<String, dynamic> datos) {
    final tmp = File('$archivo.tmp');
    tmp.writeAsStringSync(jsonEncode(datos));
    tmp.renameSync(archivo);
  }

  bool existeCompleta(String simbolo) => File(_archivoSerie(simbolo)).existsSync();

  /// Últimas 400 sesiones (para el simulador y las pantallas).
  Serie? leerReciente(String simbolo) => _leer(_archivoReciente(simbolo));

  /// Histórico completo actualizado con las sesiones recientes (para entrenar).
  Serie? leerSerieCompleta(String simbolo) {
    final completa = _leer(_archivoSerie(simbolo));
    final reciente = leerReciente(simbolo);
    if (completa == null) return reciente;
    if (reciente != null) completa.fusionar(reciente);
    return completa;
  }

  /// Guarda una descarga completa: histórico y recientes.
  void guardarSerie(Serie s) {
    _escribir(_archivoSerie(s.simbolo), s.toJson());
    _escribir(_archivoReciente(s.simbolo), s.recortada(velasRecientes).toJson());
  }

  /// Guarda solo las sesiones recientes (actualizaciones del día a día).
  void guardarReciente(Serie s) =>
      _escribir(_archivoReciente(s.simbolo), s.recortada(velasRecientes).toJson());

  Map<String, dynamic>? leerJson(String nombre) {
    final f = File('$ruta/$nombre.json');
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  void guardarJson(String nombre, Map<String, dynamic> datos) =>
      _escribir('$ruta/$nombre.json', datos);

  /// Evita que el ciclo en segundo plano y el de la pantalla se pisen.
  bool cogerBloqueo() {
    final f = File('$ruta/bloqueo');
    if (f.existsSync()) {
      final edad = DateTime.now().difference(f.lastModifiedSync());
      if (edad.inMinutes < 12) return false;
    }
    f.writeAsStringSync(DateTime.now().toIso8601String());
    return true;
  }

  /// Renueva el bloqueo durante descargas largas.
  void renovarBloqueo() {
    try {
      File('$ruta/bloqueo').writeAsStringSync(DateTime.now().toIso8601String());
    } catch (_) {}
  }

  void soltarBloqueo() {
    final f = File('$ruta/bloqueo');
    if (f.existsSync()) f.deleteSync();
  }

  bool get ocupado {
    final f = File('$ruta/bloqueo');
    return f.existsSync() && DateTime.now().difference(f.lastModifiedSync()).inMinutes < 12;
  }
}
