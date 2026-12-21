// Canales de YouTube: lectura de su canal de novedades (título y descripción de cada
// vídeo), reintentos cuando el servidor falla, medición aparte de la de los podcasts,
// avisos y la vista Vídeos de la pestaña Foco.
//
// Los vídeos de estas pruebas son inventados; ningún título es de un vídeo real.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/foco.dart' show PantallaFoco;
import 'package:simulador_ibex/ui/podcasts.dart';

class Vid {
  final String id, titulo, descripcion;
  final DateTime fecha;
  final bool corto;
  const Vid(this.id, this.titulo, this.fecha, {this.descripcion = '', this.corto = false});
}

/// Un canal de novedades como los de YouTube (Atom, con la descripción de cada vídeo
/// dentro de <media:group>).
String novedades(List<Vid> vids, {String canal = 'Canal de prueba'}) =>
    '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
 <link rel="self" href="http://www.youtube.com/feeds/videos.xml?channel_id=UCprueba"/>
 <id>yt:channel:prueba</id>
 <yt:channelId>prueba</yt:channelId>
 <title>$canal</title>
 <link rel="alternate" href="https://www.youtube.com/channel/UCprueba"/>
 <author><name>$canal</name><uri>https://www.youtube.com/channel/UCprueba</uri></author>
 <published>2015-03-01T10:00:00+00:00</published>
${vids.map((v) => ''' <entry>
  <id>yt:video:${v.id}</id>
  <yt:videoId>${v.id}</yt:videoId>
  <yt:channelId>UCprueba</yt:channelId>
  <title>${v.titulo}</title>
  <link rel="alternate" href="https://www.youtube.com/${v.corto ? 'shorts/' : 'watch?v='}${v.id}"/>
  <author><name>$canal</name><uri>https://www.youtube.com/channel/UCprueba</uri></author>
  <published>${v.fecha.toUtc().toIso8601String()}</published>
  <updated>${v.fecha.toUtc().add(const Duration(hours: 3)).toIso8601String()}</updated>
  <media:group>
   <media:title>${v.titulo}</media:title>
   <media:content url="https://www.youtube.com/v/${v.id}?version=3" type="application/x-shockwave-flash" width="640" height="390"/>
   <media:thumbnail url="https://i1.ytimg.com/vi/${v.id}/hqdefault.jpg" width="480" height="360"/>
   <media:description>${v.descripcion}</media:description>
   <media:community><media:starRating count="12" average="5.00" min="1" max="5"/><media:statistics views="345"/></media:community>
  </media:group>
 </entry>''').join('\n')}
</feed>''';

/// Canal de RSS de un podcast, para mezclarlo con los vídeos.
String canalDePodcast(String titulo, DateTime fecha) {
  const dias = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const meses = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final u = fecha.toUtc();
  String dos(int n) => n.toString().padLeft(2, '0');
  final cuando = '${dias[u.weekday - 1]}, ${dos(u.day)} ${meses[u.month - 1]} ${u.year} '
      '${dos(u.hour)}:${dos(u.minute)}:00 GMT';
  return '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>Podcast</title>'
      '<item><title>$titulo</title><pubDate>$cuando</pubDate>'
      '<link>https://ejemplo.test/${fecha.millisecondsSinceEpoch}</link></item></channel></rss>';
}

const canalDePrueba = Podcast('yt_prueba', 'Canal de prueba', 'Autora inventada',
    '${novedadesDeYouTube}UCprueba0000000000000000',
    idioma: 'es', video: true);

const podcastDePrueba = Podcast(
    'prueba', 'Podcast de prueba', 'Autor', 'https://ejemplo.test/canal.xml',
    idioma: 'es');

/// Sesiones de lunes a viernes hasta [fin], con el cierre que diga [cierre].
Serie serie(String simbolo, DateTime fin, int n, double Function(DateTime dia) cierre) {
  final fechas = <DateTime>[];
  var d = DateTime(fin.year, fin.month, fin.day);
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final velas = [
    for (final f in fechas.reversed)
      Vela(f, cierre(f), cierre(f) * 1.002, cierre(f) * 0.998, cierre(f), 500000)
  ];
  return Serie(simbolo, velas, const []);
}

double _potencia(double base, int n) {
  var r = 1.0;
  for (var k = 0; k < n; k++) {
    r *= base;
  }
  return r;
}

Posicion repsol({bool real = false}) => Posicion(
      simbolo: 'REP.MC',
      empresa: 'Repsol',
      fechaSenal: DateTime(2026, 10, 29),
      fechaEntrada: DateTime(2026, 10, 30),
      entrada: 14.0,
      stopInicial: 13.4,
      objetivo: 16.4,
      coste: 1401,
      puntuacion: 6,
      acciones: 100,
      condiciones: const {},
      motivos: const [],
      stop: 13.4,
      ultimoPrecio: 14.0,
      real: real,
    );

void main() {
  final lunes = DateTime.utc(2026, 11, 2, 9); // 10:00 en Madrid, con la bolsa abierta
  const pie = 'Suscríbete al canal de YouTube y síguenos en Instagram.\n'
      'Mi libro, en Amazon: https://amzn.to/inventado\n'
      'Patrocina este vídeo Banco Santander.\n'
      'Esto no es una recomendación de inversión.';
  final vids = [
    Vid('aaa111', 'Nvidia presenta resultados: qué esperar', lunes,
        descripcion: 'Hoy analizamos los resultados de Nvidia y de AMD.\n\n$pie'),
    Vid('bbb222', 'El mercado, en dos minutos', lunes.subtract(const Duration(days: 1)),
        descripcion: pie, corto: true),
    Vid('ccc333', 'Repsol y el petróleo', lunes.subtract(const Duration(days: 2)),
        descripcion: '00:00 Introducción\n02:10 Repsol\n08:45 Iberdrola y Endesa\n\n$pie'),
    Vid('ddd444', 'Directo de los martes', lunes.subtract(const Duration(days: 3)),
        descripcion: pie),
    Vid('eee555', 'Preguntas y respuestas', lunes.subtract(const Duration(days: 4))),
  ];

  group('lectura de las novedades de un canal', () {
    test('saca los valores del título y de la descripción de cada vídeo', () {
      final r = interpretarPodcast(novedades(vids), canalDePrueba);
      expect(r, hasLength(5));
      expect(r[0].podcast, 'yt_prueba');
      expect(r[0].titulo, 'Nvidia presenta resultados: qué esperar');
      expect(r[0].enTitulo, ['NVDA']);
      expect(r[0].enNotas, ['AMD']);
      expect(r[0].notas, 'Hoy analizamos los resultados de Nvidia y de AMD.');
      expect(r[0].enlace, 'https://www.youtube.com/watch?v=aaa111');
      // La fecha es la de publicación, no la de la última modificación
      expect(r[0].fecha.toUtc(), lunes);
      expect(r[0].duracion, 0);
      // Lo que se repite en todas las descripciones (redes, libro, patrocinador) no
      // cuenta: ni YouTube es Alphabet, ni el libro es hablar de Amazon
      expect(r[1].valores, isEmpty);
      expect(r[1].notas, isEmpty);
      expect(r[1].enlace, 'https://www.youtube.com/shorts/bbb222');
      // Los capítulos de la descripción («02:10 Repsol») también se leen
      expect(r[2].enTitulo, ['REP.MC']);
      expect(r[2].enNotas, ['ELE.MC', 'IBE.MC']);
      // Sin descripción solo queda el título
      expect(r[4].titulo, 'Preguntas y respuestas');
      expect(r[4].notas, isEmpty);
    });

    test('si el servidor de YouTube falla se vuelve a pedir, hasta tres veces', () async {
      final cuerpo = utf8.encode(novedades(vids));
      var pedidas = 0;
      final aLaTercera = MockClient((peticion) async {
        pedidas++;
        expect(peticion.url.toString(), canalDePrueba.url);
        return pedidas < 3
            ? http.Response('<html>Error 503</html>', 503)
            : http.Response.bytes(cuerpo, 200,
                headers: {'content-type': 'text/xml; charset=UTF-8'});
      });
      final r = await leerPodcast(canalDePrueba, cliente: aLaTercera, pausa: Duration.zero);
      expect(pedidas, 3);
      expect(r.episodios, hasLength(5));
      expect(r.episodios.first.enTitulo, ['NVDA']);

      // Si falla las tres veces, se da por fallido (y se vuelve a intentar otro rato)
      pedidas = 0;
      final siempreMal = MockClient((_) async {
        pedidas++;
        return http.Response('no', 503);
      });
      await expectLater(
          leerPodcast(canalDePrueba, cliente: siempreMal, pausa: Duration.zero),
          throwsA(predicate((e) => '$e'.contains('503'))));
      expect(pedidas, intentosDeVideo);

      // Con un podcast no se insiste, y un «no existe» tampoco se repite
      pedidas = 0;
      await expectLater(
          leerPodcast(podcastDePrueba, cliente: siempreMal, pausa: Duration.zero), throwsException);
      expect(pedidas, 1);
      pedidas = 0;
      final noExiste = MockClient((_) async {
        pedidas++;
        return http.Response('no', 404);
      });
      await expectLater(
          leerPodcast(canalDePrueba, cliente: noExiste, pausa: Duration.zero), throwsException);
      expect(pedidas, 1);
    });

    test('en el ciclo, un canal que falla se apunta y se reintenta al cuarto de hora', () async {
      final al = Almacen(Directory.systemTemp.createTempSync('videos').path);
      final escucha = Escucha(al);
      final cuerpo = utf8.encode(novedades(vids));
      var funciona = false, pedidas = 0;
      final cliente = MockClient((peticion) async {
        // (la revisión mensual de podcasts pregunta a Apple: aquí no hay nada nuevo)
        if (peticion.url.host.contains('apple.com')) {
          return http.Response('{"feed":{"entry":[]}}', 200);
        }
        pedidas++;
        return funciona ? http.Response.bytes(cuerpo, 200) : http.Response('no', 503);
      });
      final ahora = DateTime.utc(2026, 11, 2, 12);
      final r1 = await escucha.ciclo(
          ahora: ahora, lista: const [canalDePrueba], cliente: cliente, pausa: Duration.zero);
      expect(r1.fallados, 1);
      expect(r1.leidos, 0);
      expect(pedidas, intentosDeVideo);
      var estado = (al.leerJson('podcasts')!['canales'] as Map)['yt_prueba'] as Map;
      expect(estado['error'], contains('503'));
      expect(estado['ok'], isNull);

      // A los diez minutos todavía no toca; al cuarto de hora, sí (un podcast espera una hora)
      expect(Escucha.reintentoDeVideo, lessThan(Escucha.reintento));
      funciona = true;
      pedidas = 0;
      final r2 = await escucha.ciclo(
          ahora: ahora.add(const Duration(minutes: 10)),
          lista: const [canalDePrueba],
          cliente: cliente,
          pausa: Duration.zero);
      expect(r2.leidos, 0);
      expect(pedidas, 0);
      final r3 = await escucha.ciclo(
          ahora: ahora.add(const Duration(minutes: 16)),
          lista: const [canalDePrueba],
          cliente: cliente,
          pausa: Duration.zero);
      expect(r3.leidos, 1);
      expect(pedidas, 1);
      expect(r3.nuevos.map((e) => e.titulo), contains('Nvidia presenta resultados: qué esperar'));
      estado = (al.leerJson('podcasts')!['canales'] as Map)['yt_prueba'] as Map;
      expect(estado['ok'], isNotNull);
      expect(estado['error'], isNull);
    });
  });

  test('en cada ciclo, los canales de YouTube y los podcasts llevan su cupo aparte', () async {
    final al = Almacen(Directory.systemTemp.createTempSync('videos').path);
    final escucha = Escucha(al);
    final lista = [
      for (var k = 0; k < 14; k++)
        Podcast('yt_inventado_$k', 'Canal inventado $k', 'Nadie',
            '${novedadesDeYouTube}UCinventado${k.toString().padLeft(13, '0')}',
            idioma: 'es', video: true),
      for (var k = 0; k < 14; k++)
        Podcast('inventado_$k', 'Podcast inventado $k', 'Nadie', 'https://ejemplo.test/$k.xml',
            idioma: 'es'),
    ];
    final ahora = DateTime.utc(2026, 11, 2, 12);
    final deVideo = utf8.encode(novedades([Vid('v1', 'Mercados hoy', lunes)]));
    final dePodcast = utf8.encode(canalDePodcast('Mercados hoy', lunes));
    final pedidas = <String>[];
    final cliente = MockClient((peticion) async {
      if (peticion.url.host.contains('apple.com')) {
        return http.Response('{"feed":{"entry":[]}}', 200);
      }
      pedidas.add('${peticion.url}');
      return http.Response.bytes(
          peticion.url.host.contains('youtube.com') ? deVideo : dePodcast, 200);
    });
    final r1 = await escucha.ciclo(ahora: ahora, lista: lista, cliente: cliente, pausa: Duration.zero);
    expect(Escucha.porCiclo, 12);
    expect(Escucha.videosPorCiclo, 12);
    expect(r1.leidos, 24);
    expect(pedidas.where((u) => u.contains('youtube.com')), hasLength(12));
    expect(pedidas.where((u) => u.contains('ejemplo.test')), hasLength(12));
    // Los que quedaron, en el ciclo siguiente
    pedidas.clear();
    final r2 = await escucha.ciclo(
        ahora: ahora.add(const Duration(minutes: 20)),
        lista: lista,
        cliente: cliente,
        pausa: Duration.zero);
    expect(r2.leidos, 4);
    expect(pedidas.where((u) => u.contains('youtube.com')), hasLength(2));
    expect(pedidas.where((u) => u.contains('ejemplo.test')), hasLength(2));
  });

  test('la lista de canales de YouTube está bien formada', () {
    final ids = <String>{}, canales = <String>{};
    for (final p in canalesDeVideo) {
      expect(p.video, isTrue, reason: p.id);
      expect(esVideo(p.id), isTrue, reason: p.id);
      expect(ids.add(p.id), isTrue, reason: 'id repetido: ${p.id}');
      expect(p.nombre, isNotEmpty);
      expect(p.autor, isNotEmpty);
      expect(['es', 'en'], contains(p.idioma));
      expect(p.url, startsWith(novedadesDeYouTube));
      final canal = p.url.substring(novedadesDeYouTube.length);
      expect(RegExp(r'^UC[\w-]{22}$').hasMatch(canal), isTrue, reason: '${p.id}: $canal');
      expect(canales.add(canal), isTrue, reason: 'canal repetido: $canal');
      expect(paginaDelCanal(p), 'https://www.youtube.com/channel/$canal');
      // De los vídeos no hay archivo medido
      expect(p.casos, 0);
      expect(p.hallado, 0);
    }
    // Los dos que pidió el usuario van los primeros
    expect(canalesDeVideo.take(2).map((p) => p.nombre), ['Nico Cabrera', 'Fran De Olza']);
    expect(canalesDeVideo.where((p) => p.idioma == 'es').length, greaterThanOrEqualTo(15));
    expect(canalesDeVideo.where((p) => p.idioma == 'en').length, greaterThanOrEqualTo(10));
    // Ningún podcast se confunde con un canal de vídeo
    for (final p in podcasts) {
      expect(p.video, isFalse, reason: p.id);
      expect(esVideo(p.id), isFalse, reason: p.id);
      expect(paginaDelCanal(p), isEmpty);
    }
    expect(fuentesDeEscucha, hasLength(podcasts.length + canalesDeVideo.length));
    // Al guardarse y leerse sigue siendo un canal de vídeo
    final copia = Podcast.fromJson(canalesDeVideo.first.toJson());
    expect(copia.video, isTrue);
    expect(copia.url, canalesDeVideo.first.url);
    expect(Podcast.fromJson(podcasts.first.toJson()).video, isFalse);
  });

  test('lo que pasa después de un vídeo se mide aparte de los podcasts', () async {
    final al = Almacen(Directory.systemTemp.createTempSync('videos').path);
    final fin = DateTime(2026, 12, 11);
    final referencia = DateTime(2026, 11, 2);
    al.guardarSerie(serie('^IBEX', fin, 320, (_) => 100.0));
    // Repsol: plana, y un 1 % diario en las cinco sesiones siguientes a la mención
    al.guardarSerie(serie('REP.MC', fin, 320, (d) {
      var sesiones = 0;
      for (var x = referencia; x.isBefore(d); x = DateTime(x.year, x.month, x.day + 1)) {
        if (x.weekday <= 5) sesiones++;
      }
      return 10 * _potencia(1.01, sesiones > 5 ? 5 : sesiones);
    }));
    final escucha = Escucha(al);
    final contenido = {
      'yt_prueba': novedades([
        Vid('v1', 'Repsol, a examen', lunes),
        Vid('v2', 'Repsol en un minuto', lunes.add(const Duration(hours: 2)), corto: true),
        Vid('v3', 'Mercados hoy', lunes.subtract(const Duration(days: 1))),
      ])
    };

    // El día de la mención: se apunta una vez, aunque salga en dos vídeos
    final r1 = await escucha.ciclo(
        ahora: DateTime.utc(2026, 11, 2, 19),
        lista: const [canalDePrueba],
        canalesDePrueba: contenido);
    expect(r1.nuevos.map((e) => e.titulo),
        ['Repsol en un minuto', 'Repsol, a examen', 'Mercados hoy']);
    expect(r1.nombres, {'yt_prueba': 'Canal de prueba'});
    var j = al.leerJson('podcasts')!;
    expect(j['sucesos'], hasLength(1));
    expect((j['sucesos'] as List).single['p'], 'yt_prueba');

    // Seis sesiones después: medido a 5, en la cuenta de los vídeos
    await escucha.ciclo(ahora: DateTime.utc(2026, 11, 10, 19), soloSeguir: true);
    var h = Escucha.historialDe(al.leerJson('podcasts')!);
    expect(h['yt_prueba']!.n5, 1);
    expect(h['yt_prueba']!.media5, closeTo(5.1, 0.02));
    expect(h['_videos']!.n5, 1);
    expect(h['_videos_espana']!.favor5, 1);
    expect(h['_todos'], isNull); // la cuenta de los podcasts no se toca
    expect(h['_espana'], isNull);
    expect(
        Escucha.fraseDeLoMedido(h['_videos'], de: 'los vídeos'),
        'Desde que sigo los vídeos: 1 mención medida a 5 sesiones, con +5,1 % de media frente al '
        'índice y a lo normal del valor (a favor el 100 % de las veces). A 20 sesiones todavía no '
        'hay ningún caso medido.');

    // Pasadas 20 sesiones: lección para el diario, en la lista de los vídeos
    final r4 = await escucha.ciclo(ahora: DateTime.utc(2026, 12, 11, 19), soloSeguir: true);
    expect(r4.lecciones, isEmpty);
    expect(r4.leccionesDeVideo.single,
        'Repsol: «yt_prueba» lo nombró el 2/11; 20 sesiones después ha hecho +5,1 % frente a su '
        'índice y a lo que venía haciendo.');
    j = al.leerJson('podcasts')!;
    h = Escucha.historialDe(j);
    expect(h['_videos']!.n20, 1);
    expect(j['sucesos'], isEmpty);
  });

  group('en el simulador', () {
    late Almacen al;
    late Motor motor;
    setUp(() {
      al = Almacen(Directory.systemTemp.createTempSync('videos').path);
      motor = Motor(al);
    });

    Cartera cartera() => Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    // Todo inventado: el canal, el podcast y lo que publican
    const canal = canalDePrueba;
    const inventados = [canalDePrueba, podcastDePrueba];
    final ahora = DateTime.utc(2026, 11, 2, 12);

    /// Deja al canal y al podcast inventados entre los que la app sigue, para que las
    /// vistas sepan cómo se llaman.
    void seguirLosInventados() => al.guardarJson('podcasts', {
          ...al.leerJson('podcasts')!,
          'hallados': [for (final p in inventados) p.toJson()],
        });

    test('avisa cuando un vídeo habla de un valor de la cartera', () async {
      final c = cartera()..posiciones.add(repsol());
      final avisos = await motor.probarPodcasts(
          c,
          ahora,
          {
            canal.id: novedades([
              Vid('v1', 'Repsol presenta resultados', lunes),
              Vid('v2', '¿Qué hacemos con Nvidia?', lunes.subtract(const Duration(hours: 3))),
            ])
          },
          lista: inventados);
      expect(avisos.single.tipo, 'podcasts');
      expect(avisos.single.titulo, 'Vídeos: hablan de Repsol');
      expect(avisos.single.texto,
          startsWith('Repsol: «Repsol presenta resultados» (Canal de prueba, en YouTube).'));
      expect(avisos.single.texto, contains('no lo veo ni oigo lo que se dice'));
      expect(avisos.single.texto, contains('vista Vídeos'));
      expect(avisos.single.texto, isNot(contains('vista Podcasts')));
      // El mismo día no vuelve a avisar del mismo valor
      final masTarde = await motor.probarPodcasts(
          c,
          ahora.add(const Duration(hours: 2)),
          {
            canal.id: novedades([Vid('v3', 'Repsol: lo que dicen los analistas', lunes)])
          },
          lista: inventados);
      expect(masTarde, isEmpty);
      expect(Escucha(al).episodios(), hasLength(3));
    });

    test('si lo nombran un podcast y un vídeo, el aviso lo dice', () async {
      final c = cartera()..posiciones.add(repsol());
      final avisos = await motor.probarPodcasts(
          c,
          ahora,
          {
            canal.id: novedades([Vid('v1', 'Repsol presenta resultados', lunes)]),
            podcastDePrueba.id: canalDePodcast(
                'Repsol y el precio del crudo', lunes.subtract(const Duration(hours: 1))),
          },
          lista: inventados);
      expect(avisos.single.titulo, 'Podcasts y vídeos: hablan de Repsol');
      expect(avisos.single.texto, contains('(Canal de prueba, en YouTube).'));
      expect(avisos.single.texto, contains('(Podcast de prueba).'));
      expect(avisos.single.texto, contains('vistas Podcasts y Vídeos'));
    });

    test('también avisa de lo que el usuario ha comprado de verdad', () async {
      final c = cartera()..reales.add(repsol(real: true));
      final avisos = await motor.probarPodcasts(
          c,
          ahora,
          {
            canal.id: novedades([Vid('v1', 'Repsol presenta resultados', lunes)])
          },
          lista: inventados);
      expect(avisos.single.titulo, 'Vídeos: hablan de Repsol');
      // Sin nada en la cartera no avisa, pero lo guarda
      final vacia = cartera();
      final nada = await motor.probarPodcasts(
          vacia,
          ahora.add(const Duration(days: 1)),
          {
            canal.id: novedades([Vid('v9', 'Repsol sube', lunes.add(const Duration(hours: 20)))])
          },
          lista: inventados);
      expect(nada, isEmpty);
      expect(Escucha(al).episodios(), hasLength(2));
    });

    testWidgets('la vista Vídeos enseña los vídeos y los canales; la de Podcasts, no',
        (tester) async {
      final c = cartera()..posiciones.add(repsol());
      final ahora = DateTime.now();
      await tester.runAsync(() => motor.probarPodcasts(
          c,
          ahora,
          {
            canal.id: novedades([
              Vid('v1', 'Repsol presenta resultados', ahora.subtract(const Duration(hours: 2)),
                  descripcion: 'También hablamos de Iberdrola.'),
              Vid('v2', 'Semana de bancos centrales', ahora.subtract(const Duration(hours: 5))),
            ]),
            podcastDePrueba.id:
                canalDePodcast('Inditex, a examen', ahora.subtract(const Duration(hours: 3))),
          },
          lista: inventados));
      seguirLosInventados();
      final nCanales = canalesDeVideo.length + 1, nPodcasts = podcasts.length + 1;
      tester.view.physicalSize = const Size(1080, 90000); // todo de una vez
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: VistaPodcasts(almacen: al, cartera: c, videos: true))));
      expect(find.textContaining('Cada día leo las novedades de $nCanales canales de YouTube'),
          findsOneWidget);
      expect(find.textContaining('No veo el vídeo ni oigo lo que se dice en él'), findsOneWidget);
      expect(find.text('Lo que he aprendido de los vídeos'), findsOneWidget);
      expect(find.textContaining('Todavía no hay ninguna mención medida'), findsOneWidget);
      expect(find.text('HABLAN DE LO QUE TIENES O VAS A COMPRAR'), findsOneWidget);
      expect(find.text('Repsol presenta resultados'), findsNWidgets(2));
      expect(find.text('Repsol · 1'), findsOneWidget);
      expect(find.text('VÍDEOS DE LOS ÚLTIMOS 3 DÍAS QUE NOMBRAN VALORES (1)'), findsOneWidget);
      expect(find.textContaining('Y 1 vídeo más de estos 3 días'), findsOneWidget);
      expect(find.text('CANALES DE YOUTUBE QUE LEO (1 DE $nCanales LEÍDOS)'), findsOneWidget);
      // Los canales de la lista, con los dos que pidió el usuario, y el inventado
      expect(find.text('Nico Cabrera'), findsOneWidget);
      expect(find.text('Fran De Olza'), findsOneWidget);
      expect(find.text(canalesDeVideo.last.nombre), findsOneWidget);
      expect(find.text('Canal de prueba'), findsOneWidget);
      expect(find.text('Autora inventada · canal de YouTube · en español'), findsOneWidget);
      // El episodio del podcast no sale aquí, ni la lista de podcasts
      expect(find.text('Inditex, a examen'), findsNothing);
      expect(find.text(podcasts.last.nombre), findsNothing);
      expect(find.text('Podcast de prueba'), findsNothing);
      expect(tester.takeException(), isNull);

      // Y en la de Podcasts no salen los vídeos ni los canales
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: VistaPodcasts(almacen: al, cartera: c))));
      await tester.pump();
      expect(find.text('Inditex, a examen'), findsOneWidget);
      expect(find.text('Repsol presenta resultados'), findsNothing);
      expect(find.text('Fran De Olza'), findsNothing);
      expect(find.text('Canal de prueba'), findsNothing);
      expect(find.text('Podcast de prueba'), findsOneWidget);
      expect(find.text('PODCASTS QUE LEO (1 DE $nPodcasts LEÍDOS)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la ficha de un valor junta los podcasts y los vídeos que lo nombran',
        (tester) async {
      final c = cartera();
      final ahora = DateTime.now();
      await tester.runAsync(() => motor.probarPodcasts(
          c,
          ahora,
          {
            canal.id: novedades(
                [Vid('v1', 'Repsol presenta resultados', ahora.subtract(const Duration(hours: 2)))]),
            podcastDePrueba.id:
                canalDePodcast('Repsol y el crudo', ahora.subtract(const Duration(hours: 3))),
          },
          lista: inventados));
      seguirLosInventados();
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: PodcastsDeUnValor(almacen: al, simbolo: 'REP.MC')))));
      expect(
          find.textContaining('Lo nombran 1 episodio de podcast y 1 vídeo de YouTube de las dos '
              'últimas semanas'),
          findsOneWidget);
      expect(find.textContaining('YouTube · Canal de prueba · '), findsOneWidget);
      expect(find.textContaining('Podcast de prueba · '), findsOneWidget);
      // De un valor que nadie nombra
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: PodcastsDeUnValor(almacen: al, simbolo: 'ITX.MC'))));
      expect(find.textContaining('Ningún podcast ni canal de YouTube de los que leo'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('las siete vistas de Foco caben en un móvil estrecho y Vídeos se abre',
        (tester) async {
      final c = cartera()..posiciones.add(repsol());
      tester.view.physicalSize = const Size(640, 2400); // 320 puntos de ancho
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PantallaFoco(almacen: al, cartera: c))));
      for (final vista in [
        'Noticias', 'Podcasts', 'Vídeos', 'Radar', 'Escáner', 'Escapadas', 'Ranking'
      ]) {
        expect(find.text(vista), findsOneWidget);
      }
      await tester.tap(find.text('Vídeos'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que he aprendido de los vídeos'), findsOneWidget);
      expect(find.textContaining('Todavía no he leído ningún canal'), findsOneWidget);
      await tester.tap(find.text('Podcasts'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que he aprendido de los podcasts'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
