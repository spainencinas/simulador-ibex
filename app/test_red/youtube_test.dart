// Canales de YouTube: comprueba desde GitHub que la app lee de verdad el canal de
// novedades de cada canal de su lista (con sus reintentos), que el nombre que da
// YouTube es el esperado y que siguen publicando.
// Se lanza con "[investigacion] prueba=youtube".
//
// El informe sale en claro: solo lleva identificadores, nombres de canal, recuentos y
// símbolos de valores; ningún título ni texto de ningún vídeo. Los títulos van aparte,
// a la carpeta RESERVADO, que sale cifrada (sirven para revisar a mano qué valores
// encuentra la app y cuáles se le escapan o se inventa).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simulador_ibex/noticias/podcasts.dart';

String _dia(DateTime d) => d.toUtc().toIso8601String().substring(0, 10);

/// Cliente que guarda lo último que contestó cada dirección (para mirar el nombre que
/// da YouTube sin pedir el canal otra vez) y cuenta las peticiones y los fallos.
class _Grabador extends http.BaseClient {
  final http.Client dentro = http.Client();
  final cuerpos = <String, List<int>>{};
  int peticiones = 0, fallos5xx = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    peticiones++;
    final r = await dentro.send(request);
    final bytes = await r.stream.toBytes();
    if (r.statusCode >= 500) fallos5xx++;
    if (r.statusCode == 200) cuerpos['${request.url}'] = bytes;
    return http.StreamedResponse(Stream.value(bytes), r.statusCode,
        headers: r.headers, request: request, reasonPhrase: r.reasonPhrase);
  }

  @override
  void close() => dentro.close();
}

/// Nombres de usuario cuyo identificador falta por localizar.
const porLocalizar = <String>[];

void main() {
  test('canales de YouTube de la lista', () async {
    final c = _Grabador();
    final ahora = DateTime.now();
    final fuera = Directory(Platform.environment['RESERVADO'] ??
        '${Directory.systemTemp.createTempSync('videos').path}/reservado')
      ..createSync(recursive: true);
    final reservado = StringBuffer();

    // 1) Como lo hace la app: de seis en seis, cada canal con sus tres intentos. Los que
    //    fallan se vuelven a pedir en otra pasada (la app lo hace una hora después).
    final lecturas = <String, LecturaPodcast>{};
    final errores = <String, String>{};
    var faltan = canalesDeVideo.toList();
    for (var pasada = 1; pasada <= 9 && faltan.isNotEmpty; pasada++) {
      if (pasada > 1) await Future<void>.delayed(const Duration(seconds: 45));
      final t = DateTime.now();
      final antes = c.peticiones;
      var bien = 0;
      for (var a = 0; a < faltan.length; a += 6) {
        final grupo = faltan.sublist(a, a + 6 > faltan.length ? faltan.length : a + 6);
        await Future.wait([
          for (final p in grupo)
            leerPodcast(p, cliente: c).then((r) {
              lecturas[p.id] = r;
              errores.remove(p.id);
              bien++;
            }).catchError((Object e) {
              errores[p.id] = '$e';
            })
        ]);
      }
      print('pasada $pasada (${DateTime.now().toUtc().toIso8601String().substring(11, 16)} UTC): '
          'leídos $bien de ${faltan.length} · ${c.peticiones - antes} peticiones · '
          '${DateTime.now().difference(t).inSeconds} s');
      faltan = [
        for (final p in faltan)
          if (!lecturas.containsKey(p.id)) p
      ];
    }
    print('PETICIONES: ${c.peticiones} · contestadas con fallo del servidor: ${c.fallos5xx}');

    // 2) Qué ha entendido de cada canal
    var conValores = 0, parados = 0;
    final simbolos = <String, int>{};
    for (final p in canalesDeVideo) {
      final r = lecturas[p.id];
      final canal = p.url.substring(novedadesDeYouTube.length);
      if (r == null) {
        print('${p.id} · $canal · NO LEÍDO (${errores[p.id]})');
        continue;
      }
      final cuerpo = utf8.decode(c.cuerpos[p.url] ?? const [], allowMalformed: true);
      final nombre = RegExp(r'<title>([^<]*)</title>').firstMatch(cuerpo)?.group(1) ?? '—';
      final fechas = [for (final e in r.episodios) e.fecha]..sort();
      final recientes =
          r.episodios.where((e) => ahora.difference(e.fecha).inDays < Escucha.diasRecientes).length;
      final nombran = r.episodios.where((e) => e.valores.isNotEmpty).toList();
      final cortos = r.episodios.where((e) => e.enlace.contains('/shorts/')).length;
      final conNotas = r.episodios.where((e) => e.notas.isNotEmpty).length;
      final suyos = <String>{for (final e in r.episodios) ...e.valores}.toList()..sort();
      for (final s in suyos) {
        simbolos[s] = (simbolos[s] ?? 0) + 1;
      }
      if (nombran.isNotEmpty) conValores++;
      final parado = fechas.isEmpty || ahora.difference(fechas.last).inDays > 30;
      if (parado) parados++;
      final cadaCuanto = fechas.length < 2
          ? '—'
          : (fechas.last.difference(fechas.first).inHours / 24 / (fechas.length - 1))
              .toStringAsFixed(1);
      print('${p.id} · $canal · «${p.nombre}» = «$nombre» · ${r.bytes} bytes · '
          '${r.episodios.length} vídeos ($cortos cortos, $conNotas con descripción propia) · '
          '${fechas.isEmpty ? '—' : '${_dia(fechas.first)} a ${_dia(fechas.last)}'} · uno cada '
          '$cadaCuanto días${p.diario ? ' (diario)' : ''} · de los últimos '
          '${Escucha.diasRecientes} días: $recientes · nombran valores: ${nombran.length} · '
          '${suyos.join(' ')}${parado ? ' · PARADO' : ''}');
      for (final e in r.episodios) {
        reservado.writeln('${p.id}\t${e.fecha.toUtc().toIso8601String()}\t${e.titulo}\t'
            '${e.enTitulo.join(' ')}\t${e.enNotas.join(' ')}\t${e.notas}');
      }
    }
    final masNombrados = simbolos.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    print('LEÍDOS: ${lecturas.length} de ${canalesDeVideo.length} · con algún valor: $conValores · '
        'parados: $parados');
    print('VALORES (en cuántos canales): '
        '${masNombrados.take(40).map((e) => '${e.key} ${e.value}').join(', ')}');
    File('${fuera.path}/videos.tsv').writeAsStringSync(reservado.toString());

    // 3) Identificadores que faltan (de la página del canal, que anuncia sus novedades)
    final canonico =
        RegExp(r'<link rel="canonical" href="https://www\.youtube\.com/channel/(UC[\w-]{22})"');
    final rss = RegExp(r'feeds/videos\.xml\?channel_id=(UC[\w-]{22})');
    final titulo = RegExp(r'<meta property="og:title" content="([^"]*)"');
    for (final h in porLocalizar) {
      try {
        final r = await c.dentro.get(Uri.parse('https://www.youtube.com/@$h'), headers: const {
          'User-Agent': 'SimuladorIBEX/0.7 (Android; lector de podcasts)',
          'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8',
        }).timeout(const Duration(seconds: 20));
        final t = utf8.decode(r.bodyBytes, allowMalformed: true);
        print('@$h → ${r.statusCode} · id '
            '${canonico.firstMatch(t)?.group(1) ?? rss.firstMatch(t)?.group(1) ?? '—'} · '
            '«${titulo.firstMatch(t)?.group(1) ?? '—'}»');
      } catch (e) {
        print('@$h → ERROR ${e.runtimeType}');
      }
    }
    c.close();

    // Cuántos se leen depende de cómo esté el servidor de YouTube ese rato (falla a
    // menudo): aquí solo se exige que lo leído se haya entendido
    expect(lecturas, isNotEmpty);
    for (final r in lecturas.values) {
      expect(r.episodios, isNotEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 25)));
}
