// Dibuja la vista Escapadas tal como se ve en el móvil y deja la imagen en
// test_pantallas/imagenes. No forma parte de las pruebas normales: se lanza en GitHub
// con "[pantallas]" en el mensaje del commit (flutter test test_pantallas --update-goldens).
//
// Los datos son el repaso de la sesión del 14 de diciembre de 2026 que salió en la
// prueba con datos reales (con una cartera recién creada, sin posiciones) y las cifras
// de la medición del histórico de ese día.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/ui/foco.dart';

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
Widget app(Widget pantalla) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1B8A5A), brightness: Brightness.dark),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0E1412),
        cardTheme: const CardTheme(
          color: Color(0xFF17201D),
          elevation: 0,
          margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
      ),
      home: Scaffold(
          appBar: AppBar(title: const Text('Foco')), body: SafeArea(child: pantalla)),
    );

const _bajo200 = 'Con el cierre del 11/12/2026 tenía %P puntos y para comprar hacen falta 4,5. '
    'Le faltaba: Tendencia alcista (+2,0), Cruce 14/50 (+1,5), %F. Le restaba: %R.';

Map<String, dynamic> _descartada(String simbolo, String empresa, double sube, String puntos,
        {String falta = 'Sobre media 14 (+1,0)',
        String resta = 'Bajo media 200 (−3,0)',
        String? impulso}) =>
    {
      'causa': 'descartada',
      'motivo': 'bajo_mm200',
      'titulo': 'La descarté: $puntos puntos de 4,5 (le restaba estar bajo su media de 200 '
          'sesiones).',
      'explicacion':
          _bajo200.replaceAll('%P', puntos).replaceAll('%F', falta).replaceAll('%R', resta),
      'simbolo': simbolo,
      'empresa': empresa,
      'var': sube,
      if (impulso != null) 'impulso': impulso,
    };

void main() {
  testWidgets('vista Escapadas', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    final sesion = DateTime(2026, 12, 14).millisecondsSinceEpoch;

    final cuentaEs = {'descartada': 4, 'filtro': 1};
    final motivosEs = {'cruce_mm14_mm50': 1, 'bajo_mm200': 3};
    final motivosCaenEs = {'cruce_mm14_mm50': 1, 'bajo_mm200': 3, 'tendencia_alcista': 1};
    al.guardarJson('escapadas_espana', {
      'mercado': 'espana',
      'etiqueta': 'Bolsa española',
      'sesion': sesion,
      'conDatos': 116,
      'conSesion': 116,
      'subidas': [
        _descartada('EAT.MC', 'AmRest', 8.3, '0,0', falta: 'RSI sano (+1,0)'),
        {
          'causa': 'descartada',
          'motivo': 'cruce_mm14_mm50',
          'titulo': 'La descarté por poco: 4,0 puntos de 4,5 (le faltaba el cruce de la media '
              'de 14 sobre la de 50).',
          'explicacion': 'Con el cierre del 11/12/2026 tenía 4,0 puntos y para comprar hacen '
              'falta 4,5. Le faltaba: Cruce 14/50 (+1,5), MACD creciente (+1,0), Volumen alto '
              '(+1,0).',
          'simbolo': 'ADZ.MC',
          'empresa': 'Adolfo Domínguez',
          'var': 7.0,
        },
        _descartada('ORY.MC', 'Oryzon Genomics', 5.0, '−3,5',
            resta: 'Bajo media 200 (−3,0), Vela bajista (−1,5)'),
        _descartada('MCM.MC', 'Miquel y Costas', 3.5, '−3,0'),
        {
          'causa': 'filtro',
          'filtro': 'precio',
          'titulo': 'No la analizo: precio demasiado bajo.',
          'explicacion': 'No la tenía entre mis candidatas porque cotiza por debajo de 0,20 €. '
              'Por lo mismo tampoco la compro por impulso cuando la veo subir.',
          'simbolo': 'NYE.MC',
          'empresa': 'Nyesa',
          'var': 4.3,
        },
      ],
      'total': 5,
      'cogidas': 0,
      'escapadas': 5,
      'caidas': 5,
      'cuenta': cuentaEs,
      'cuentaCaidas': {'descartada': 5},
      'motivos': motivosEs,
      'motivosCaidas': motivosCaenEs,
      'resumen': '5 valores subieron un 3 % o más. No tenía ninguno. Se me escaparon 5: 4 las '
          'había descartado por puntuación; 1 no la analizo (poca liquidez, precio o historia). '
          'De lo que descarté por puntuación, 4 subieron con fuerza y 5 cayeron con fuerza.',
      'ultimas': [
        {
          'sesion': sesion,
          'cuenta': cuentaEs,
          'cuentaCaidas': {'descartada': 5},
          'motivos': motivosEs,
          'motivosCaidas': motivosCaenEs,
        },
      ],
    });
    al.guardarJson('escapadas_eeuu', {
      'mercado': 'eeuu',
      'etiqueta': 'Nasdaq',
      'sesion': sesion,
      'conDatos': 39,
      'conSesion': 39,
      'subidas': [
        _descartada('TSLA', 'Tesla', 3.8, '−4,0',
            resta: 'Bajo media 200 (−3,0), Mercado bajista (−2,0)',
            impulso: 'Tampoco la compré por impulso al verla subir: el volumen no acompaña '
                '(1,3 veces lo normal).'),
        _descartada('PEP', 'PepsiCo', 3.6, '−5,0',
            resta: 'Bajo media 200 (−3,0), Mercado bajista (−2,0)'),
      ],
      'total': 2,
      'cogidas': 0,
      'escapadas': 2,
      'caidas': 15,
      'cuenta': {'descartada': 2},
      'cuentaCaidas': {'descartada': 15},
      'motivos': {'bajo_mm200': 2},
      'motivosCaidas': {'bajo_mm200': 10, 'mercado_bajista': 5},
      'resumen': '2 valores subieron un 3 % o más. No tenía ninguno. Se me escaparon 2: 2 las '
          'había descartado por puntuación. De lo que descarté por puntuación, 2 subieron con '
          'fuerza y 15 cayeron con fuerza.',
      'ultimas': [
        {
          'sesion': sesion,
          'cuenta': {'descartada': 2},
          'cuentaCaidas': {'descartada': 15},
          'motivos': {'bajo_mm200': 2},
          'motivosCaidas': {'bajo_mm200': 10, 'mercado_bajista': 5},
        },
      ],
    });
    // Lo que midió el repaso del histórico ese día
    Map<String, dynamic> motivo(int dias, double sube, double cae) =>
        {'dias': dias, 'subePct': sube, 'caePct': cae};
    al.guardarJson('entrenamiento_auto', {
      'captura': {
        'espana': {
          'desde': 2005,
          'subidas': 27312,
          'subidasConSenalPct': 9.4134,
          'caidasConSenalPct': 8.0686,
          'senalPct': 13.8595,
          'cualquierDiaSubePct': 6.4496,
          'cualquierDiaCaePct': 6.0290,
          'motivos': {
            'bajo_mm200': motivo(180138, 8.48, 8.22),
            'cruce_mm14_mm50': motivo(89439, 4.21, 3.69),
            'tendencia_alcista': motivo(22286, 5.95, 5.03),
          },
        },
        'eeuu': {
          'desde': 2005,
          'subidas': 13663,
          'subidasConSenalPct': 14.3234,
          'caidasConSenalPct': 14.4600,
          'senalPct': 19.2225,
          'cualquierDiaSubePct': 7.7470,
          'cualquierDiaCaePct': 6.8777,
          'motivos': {
            'bajo_mm200': motivo(54227, 10.88, 9.29),
            'mercado_bajista': motivo(11325, 9.02, 8.87),
          },
        },
      },
    });

    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    tester.view.physicalSize = const Size(1080, 10800); // 360 puntos de ancho, todo de una vez
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(PantallaFoco(almacen: al, cartera: c)));
    await tester.tap(find.text('Escapadas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AmRest'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/escapadas.png'));
  });
}
