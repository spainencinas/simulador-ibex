// Dibuja la vista Vídeos de la pestaña Foco tal como se ve en el móvil y deja la imagen
// en test_pantallas/imagenes. Se lanza en GitHub con "[pantallas]" en el mensaje del
// commit.
//
// Los vídeos son inventados y van a nombre de un canal que no existe («Canal de
// ejemplo»); la lista de canales de YouTube es la de la app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/ui/foco.dart';

import 'banco.dart';

void main() {
  testWidgets('vista Vídeos', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    final ahora = DateTime.now();
    final ms = ahora.millisecondsSinceEpoch;
    DateTime hace(int horas) => ahora.subtract(Duration(hours: horas));
    const ejemplo = Podcast('yt_ejemplo', 'Canal de ejemplo', 'Autora inventada',
        '${novedadesDeYouTube}UCejemplo000000000000000',
        idioma: 'es', diario: true, video: true);
    final videos = [
      Episodio('yt_ejemplo', 'Repsol presenta resultados: lo que nadie está mirando',
          'Repasamos las cuentas del trimestre. 04:10 Iberdrola. 09:30 Inditex.',
          'https://ejemplo.test/1', hace(3),
          enTitulo: const ['REP.MC'], enNotas: const ['IBE.MC', 'ITX.MC'], tono: 1),
      Episodio('yt_ejemplo', 'Nvidia y Microsoft, a examen', '', 'https://ejemplo.test/2',
          hace(20),
          enTitulo: const ['MSFT', 'NVDA']),
      Episodio('yt_ejemplo', 'Directo de los martes: vuestras preguntas',
          'Preguntas sobre Telefónica, Repsol y ACS.', 'https://ejemplo.test/3', hace(27),
          enNotas: const ['ACS.MC', 'REP.MC', 'TEF.MC']),
      Episodio('yt_ejemplo', 'Qué esperar de los bancos centrales', '', 'https://ejemplo.test/4',
          hace(44)),
    ];
    al.guardarJson('podcasts', {
      'hora': ms,
      'lectura': ms,
      'canales': {
        for (final p in canalesDeVideo.take(30)) p.id: {'ok': ms - 2 * 3600000, 'leido': ms, 'n': 15},
        'yt_ejemplo': {'ok': ms - 3600000, 'leido': ms, 'n': 15},
        canalesDeVideo[32].id: {'error': 'Exception: respondió 503', 'fallo': ms - 1800000},
      },
      'episodios': [for (final e in videos) e.toJson()],
      'historial': {
        '_videos': HistorialPodcast(n5: 12, n20: 0, media5: -0.34, favor5: 0.42).toJson(),
        'yt_ejemplo': HistorialPodcast(n5: 4, n20: 0, media5: 0.6, favor5: 0.5).toJson(),
      },
      'hallados': [ejemplo.toJson()],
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
    tester.view.physicalSize = const Size(1080, 15000); // 360 puntos de ancho
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(PantallaFoco(almacen: al, cartera: c)));
    await tester.tap(find.text('Vídeos'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/videos.png'));
  });
}
