// Lo que comparten las pruebas que dibujan pantallas: las fuentes de verdad y el tema
// de la app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:simulador_ibex/ui/tema.dart';

/// Carga las fuentes de verdad (en las pruebas, por defecto, las letras son cuadrados).
Future<void> cargarFuentes() async {
  // .../bin/cache/artifacts/engine/linux-x64/flutter_tester -> .../bin/cache/artifacts
  final artefactos = File(Platform.resolvedExecutable).parent.parent.parent.path;
  Future<ByteData> leer(String archivo) async =>
      ByteData.view((await File('$artefactos/material_fonts/$archivo').readAsBytes()).buffer);
  for (final familia in ['Roboto', 'FlutterTest', 'Ahem']) {
    final fuente = FontLoader(familia)
      ..addFont(leer('Roboto-Regular.ttf'))
      ..addFont(leer('Roboto-Medium.ttf'))
      ..addFont(leer('Roboto-Bold.ttf'));
    await fuente.load();
  }
  await (FontLoader('MaterialIcons')..addFont(leer('MaterialIcons-Regular.otf'))).load();
}

Widget app(Widget pantalla, {String titulo = 'Foco'}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: temaDeLaApp(),
      home: Scaffold(appBar: AppBar(title: Text(titulo)), body: SafeArea(child: pantalla)),
    );

/// Una pantalla completa de la app (trae su propia barra).
Widget appEntera(Widget pantalla) =>
    MaterialApp(debugShowCheckedModeBanner: false, theme: temaDeLaApp(), home: pantalla);
