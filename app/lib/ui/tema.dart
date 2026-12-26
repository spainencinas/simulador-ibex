import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'comun.dart';

/// El aspecto de la app: fondo claro, tarjetas blancas con un borde fino y verde de
/// acento. Lo usan la app (main.dart) y las capturas de pantalla de las pruebas.
ThemeData temaDeLaApp() {
  final esquema = ColorScheme.fromSeed(
    seedColor: const Color(0xFF12805A),
    brightness: Brightness.light,
  ).copyWith(
    primary: const Color(0xFF12805A),
    surface: Colors.white,
    onSurface: tinta,
    onSurfaceVariant: const Color(0xFF55635D),
    outlineVariant: linea,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    colorScheme: esquema,
    useMaterial3: true,
    scaffoldBackgroundColor: fondoApp,
    dividerTheme: const DividerThemeData(color: linea, thickness: 1),
    cardTheme: CardTheme(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: const BorderSide(color: linea)),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: fondoApp,
      foregroundColor: tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: barrasClaras,
      titleTextStyle: TextStyle(color: tinta, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Color(0xFFD9F1E6),
      elevation: 0,
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white),
    dialogTheme: const DialogTheme(backgroundColor: Colors.white),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      side: const BorderSide(color: linea),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          side: const BorderSide(color: linea),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
  );
}

/// Con fondo claro, la hora y los iconos de arriba del móvil van en oscuro.
const barrasClaras = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
);
