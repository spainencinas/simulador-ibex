// Dibuja la vista Podcasts de la pestaña Foco tal como se ve en el móvil y deja la
// imagen en test_pantallas/imagenes. Se lanza en GitHub con "[pantallas]" en el mensaje
// del commit.
//
// Los episodios son inventados y van a nombre de un podcast que no existe («Podcast de
// ejemplo»); la lista de podcasts y lo medido en su archivo son los de la app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/ui/foco.dart';

import 'banco.dart';

void main() {
  testWidgets('vista Podcasts', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    final ahora = DateTime.now();
    final ms = ahora.millisecondsSinceEpoch;
    DateTime hace(int horas) => ahora.subtract(Duration(hours: horas));
    final ejemplo = Podcast('apple_1', 'Podcast de ejemplo', 'Autor inventado',
        'https://ejemplo.test/canal.xml',
        idioma: 'es', diario: true, hallado: ms - const Duration(days: 9).inMilliseconds);
    final episodios = [
      Episodio('apple_1', 'Repsol presenta resultados y sube el dividendo',
          'Repasamos las cuentas del trimestre. También hablamos de Iberdrola y de Inditex.',
          'https://ejemplo.test/1', hace(3),
          duracion: 1560, enTitulo: const ['REP.MC'], enNotas: const ['IBE.MC', 'ITX.MC'], tono: 1),
      Episodio('apple_1', 'Las tecnológicas, a examen: Nvidia y Microsoft', '',
          'https://ejemplo.test/2', hace(20),
          duracion: 3120, enTitulo: const ['MSFT', 'NVDA']),
      Episodio('apple_1', 'Consultorio de bolsa del martes',
          'Preguntas de los oyentes sobre Telefónica, Repsol y ACS.', 'https://ejemplo.test/3',
          hace(27),
          duracion: 2700, enNotas: const ['ACS.MC', 'REP.MC', 'TEF.MC']),
      Episodio('apple_1', 'Qué esperar de los bancos centrales', '', 'https://ejemplo.test/4',
          hace(44),
          duracion: 1900),
    ];
    al.guardarJson('podcasts', {
      'hora': ms,
      'lectura': ms,
      'canales': {
        for (final p in podcasts.take(31)) p.id: {'ok': ms - 2 * 3600000, 'leido': ms, 'n': 40},
        'apple_1': {'ok': ms - 3600000, 'leido': ms, 'n': 12},
        podcasts[33].id: {'error': 'respondió 503', 'fallo': ms - 1800000},
      },
      'episodios': [for (final e in episodios) e.toJson()],
      'historial': {
        '_todos': HistorialPodcast(n5: 34, n20: 9, media5: -0.21, media20: 0.4, favor5: 0.47, favor20: 0.56)
            .toJson(),
        'apple_1': HistorialPodcast(n5: 6, n20: 2, media5: 0.35, media20: -0.8, favor5: 0.5, favor20: 0.5)
            .toJson(),
      },
      'hallados': [ejemplo.toJson()],
      'revision': ms - const Duration(days: 9).inMilliseconds,
      'revisionResumen': 'Revisión mensual de podcasts: he mirado 7 que no conocía en las listas '
          'de los más escuchados (España y Estados Unidos). Empiezo a seguir 1: Podcast de '
          'ejemplo. Los demás: 4 no hablan de los valores que sigo; 2 no publican desde hace un '
          'mes.',
    });

    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5)
      ..posiciones.add(Posicion(
        simbolo: 'REP.MC',
        empresa: 'Repsol',
        fechaSenal: DateTime(2026, 12, 9),
        fechaEntrada: DateTime(2026, 12, 10),
        entrada: 14.0,
        stopInicial: 13.4,
        objetivo: 16.4,
        coste: 2002,
        puntuacion: 6,
        acciones: 142,
        condiciones: const {},
        motivos: const [],
        stop: 13.4,
        ultimoPrecio: 14.2,
      ));
    tester.view.physicalSize = const Size(1080, 9600); // 360 puntos de ancho
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(PantallaFoco(almacen: al, cartera: c)));
    await tester.tap(find.text('Podcasts'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/podcasts.png'));
  });
}
