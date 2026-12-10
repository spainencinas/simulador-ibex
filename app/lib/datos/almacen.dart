/// Guardado local de series y del estado de la cartera (archivos JSON).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'serie.dart';

class Almacen {
  final String ruta;
  Almacen(this.ruta);

  static Future<Almacen> abrir() async {
    final dir = await getApplicationDocumentsDirectory();
    final ruta = '${dir.path}/simulador';
    await Directory(ruta).create(recursive: true);
    return Almacen(ruta);
  }

  String _archivoSerie(String simbolo) =>
      '$ruta/serie_${simbolo.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}.json';

  Serie? leerSerie(String simbolo) {
    final f = File(_archivoSerie(simbolo));
    if (!f.existsSync()) return null;
    try {
      return Serie.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void guardarSerie(Serie s) {
    final tmp = File('${_archivoSerie(s.simbolo)}.tmp');
    tmp.writeAsStringSync(jsonEncode(s.toJson()));
    tmp.renameSync(_archivoSerie(s.simbolo));
  }

  Map<String, dynamic>? leerJson(String nombre) {
    final f = File('$ruta/$nombre.json');
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  void guardarJson(String nombre, Map<String, dynamic> datos) {
    final tmp = File('$ruta/$nombre.json.tmp');
    tmp.writeAsStringSync(jsonEncode(datos));
    tmp.renameSync('$ruta/$nombre.json');
  }

  /// Evita que el ciclo en segundo plano y el de la pantalla se pisen.
  bool cogerBloqueo() {
    final f = File('$ruta/bloqueo');
    if (f.existsSync()) {
      final edad = DateTime.now().difference(f.lastModifiedSync());
      if (edad.inMinutes < 10) return false;
    }
    f.writeAsStringSync(DateTime.now().toIso8601String());
    return true;
  }

  void soltarBloqueo() {
    final f = File('$ruta/bloqueo');
    if (f.existsSync()) f.deleteSync();
  }
}
