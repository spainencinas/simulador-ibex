// Lo que comparten las pruebas que dibujan pantallas: las fuentes de verdad y el tema
// de la app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// El mismo tema que la app (main.dart).
ThemeData temaDeLaApp() => ThemeData(
      colorScheme:
          ColorScheme.fromSeed(seedColor: const Color(0xFF1B8A5A), brightness: Brightness.dark),
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFF0E1412),
      cardTheme: const CardTheme(
        color: Color(0xFF17201D),
        elevation: 0,
        margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
    );

/// Una pestaña de la app (con su barra de título).
Widget app(Widget pantalla, {String titulo = 'Foco'}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: temaDeLaApp(),
      home: Scaffold(appBar: AppBar(title: Text(titulo)), body: SafeArea(child: pantalla)),
    );

/// Una pantalla completa de la app (trae su propia barra).
Widget appEntera(Widget pantalla) =>
    MaterialApp(debugShowCheckedModeBanner: false, theme: temaDeLaApp(), home: pantalla);
