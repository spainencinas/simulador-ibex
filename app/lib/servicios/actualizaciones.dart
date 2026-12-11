/// Actualizaciones de la app: comprueba en GitHub si hay una versión nueva,
/// la descarga y abre el instalador de Android.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../version.dart';

const repositorio = 'spainencinas/simulador-ibex';
const paginaDescarga = 'https://github.com/$repositorio/releases/tag/ultima';
const _canal = MethodChannel('simulador/sistema');

class Actualizacion {
  final String version;
  final int compilacion;
  final String novedades;
  final String url;
  Actualizacion(this.version, this.compilacion, this.novedades, this.url);
}

/// Resultado de la comprobación: null si no se ha podido comprobar.
class Comprobacion {
  final bool comprobado;
  final Actualizacion? nueva;
  Comprobacion(this.comprobado, this.nueva);
}

Future<Comprobacion> buscarActualizacion() async {
  try {
    final r = await http.get(
      Uri.parse('https://api.github.com/repos/$repositorio/releases/tags/ultima'),
      headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'simulador-ibex'},
    ).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return Comprobacion(false, null);
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final nombre = (j['name'] as String?) ?? '';
    final m = RegExp(r'\((\d+)\)').firstMatch(nombre);
    if (m == null) return Comprobacion(true, null);
    final compilacion = int.parse(m.group(1)!);
    if (compilacion <= compilacionApp) return Comprobacion(true, null);
    String? url;
    for (final a in (j['assets'] as List? ?? const [])) {
      final asset = a as Map<String, dynamic>;
      if (asset['name'] == 'simulador-ibex.apk') url = asset['browser_download_url'] as String?;
    }
    if (url == null) return Comprobacion(true, null);
    final version = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(nombre)?.group(1) ?? '';
    return Comprobacion(
        true, Actualizacion(version, compilacion, (j['body'] as String?)?.trim() ?? '', url));
  } catch (_) {
    return Comprobacion(false, null);
  }
}

/// Descarga el instalador. [progreso] recibe de 0 a 1.
Future<String> descargarActualizacion(Actualizacion a, void Function(double) progreso) async {
  final dir = await getTemporaryDirectory();
  final archivo = File('${dir.path}/simulador-ibex.apk');
  final cliente = http.Client();
  try {
    final peticion = http.Request('GET', Uri.parse(a.url))
      ..headers['User-Agent'] = 'simulador-ibex';
    final respuesta = await cliente.send(peticion).timeout(const Duration(seconds: 30));
    if (respuesta.statusCode != 200) {
      throw Exception('GitHub respondió ${respuesta.statusCode}');
    }
    final total = respuesta.contentLength ?? 0;
    final salida = archivo.openWrite();
    var recibido = 0;
    await for (final trozo in respuesta.stream) {
      salida.add(trozo);
      recibido += trozo.length;
      if (total > 0) progreso(recibido / total);
    }
    await salida.close();
    return archivo.path;
  } finally {
    cliente.close();
  }
}

/// Abre el instalador de Android con el archivo descargado.
Future<void> instalarActualizacion(String ruta) async {
  await _canal.invokeMethod<bool>('instalarApk', {'ruta': ruta});
}
