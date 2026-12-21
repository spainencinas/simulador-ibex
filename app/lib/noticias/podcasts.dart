/// Podcasts de bolsa: cada día se leen los canales (RSS públicos) de los podcasts de
/// bolsa e inversión más escuchados en España y en Estados Unidos y, del título y de
/// las notas de cada episodio nuevo, se saca de qué valores hablan. No se escucha el
/// audio: eso pediría transcribirlo con inteligencia artificial.
///
/// Cada vez que un podcast nombra un valor se apunta, y a las 5 y a las 20 sesiones se
/// mide qué hizo ese valor frente a su índice y frente a lo que venía haciendo. Así
/// cada podcast va teniendo su historial. De partida la app trae lo medido en el
/// archivo de esos podcasts (investigacion/LEEME.md, «Podcasts»).
///
/// Una vez al mes la app mira las listas de los podcasts de inversión y de noticias de
/// negocios más escuchados en España y en Estados Unidos (Apple Podcasts); a los que
/// no conocía les lee los últimos episodios y, si están activos y hablan de los valores
/// que sigue, empieza a leerlos también.
///
/// Igual se leen los canales de YouTube de gente de bolsa y de economía
/// (videos_lista.dart): de cada vídeo nuevo, el título y la descripción, por el canal
/// público de novedades de cada canal. No se ve el vídeo ni se oye lo que se dice en él.
/// De los vídeos no hay archivo que medir: su historial empieza el día que se leen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import 'fuentes.dart' show descodificar, fechaCanal, limpiarTexto;
import 'podcasts_lista.dart';
import 'videos_lista.dart';
import 'vigilante.dart';

export 'podcasts_lista.dart';
export 'videos_lista.dart';

/// Un podcast que se lee, con lo medido en su archivo: menciones de valores seguidos
/// ([casos], desde el año [desde]), lo que hicieron de media a 20 sesiones frente a lo
/// normal en ese valor ([media20], en %) y cuántas veces fue a favor ([favor20], en %).
class Podcast {
  final String id, nombre, autor, url, idioma;

  /// Publica casi todos los días: se lee más a menudo.
  final bool diario;
  final int casos, desde, favor20;
  final double media20;

  /// Lo ha encontrado la app en una revisión mensual (cuándo, en milisegundos); 0 si
  /// venía en la lista de la app.
  final int hallado;

  /// Es un canal de YouTube: de cada vídeo se leen el título y la descripción.
  final bool video;
  const Podcast(this.id, this.nombre, this.autor, this.url,
      {required this.idioma,
      this.diario = false,
      this.casos = 0,
      this.desde = 0,
      this.media20 = 0,
      this.favor20 = 0,
      this.hallado = 0,
      this.video = false});

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': nombre,
        'a': autor,
        'u': url,
        'i': idioma,
        'd': diario,
        'h': hallado,
        if (video) 'v': true,
      };

  static Podcast fromJson(Map<String, dynamic> j) => Podcast(
        j['id'] as String? ?? '',
        j['n'] as String? ?? '',
        j['a'] as String? ?? '',
        j['u'] as String? ?? '',
        idioma: j['i'] as String? ?? 'es',
        diario: j['d'] == true,
        hallado: ((j['h'] as num?) ?? 0).toInt(),
        video: j['v'] == true,
      );
}

/// Todo lo que lee la app: los podcasts de su lista y los canales de YouTube.
const fuentesDeEscucha = <Podcast>[...podcasts, ...canalesDeVideo];

/// Lo medido en el archivo de los podcasts: qué hizo un valor después de que un
/// podcast lo nombrara, frente a su índice y a lo normal en ese valor (en %).
class MedicionArchivo {
  final String bolsa, idioma;
  final int casos, favor20;
  final double antes20, mas5, mas20, error20, mas60;
  const MedicionArchivo(this.bolsa, this.idioma, this.casos,
      {required this.antes20,
      required this.mas5,
      required this.mas20,
      required this.error20,
      required this.mas60,
      required this.favor20});
}

/// Medición de diciembre de 2026: 71.475 menciones en 338.293 episodios de 636
/// podcasts (de 2006 a 2026; casi todas de 2018 en adelante).
const archivoPodcasts = <MedicionArchivo>[
  MedicionArchivo('española', 'es', 15221,
      antes20: 0.57, mas5: -0.03, mas20: -0.15, error20: 0.17, mas60: -0.21, favor20: 48),
  MedicionArchivo('Nasdaq', 'en', 46529,
      antes20: 1.29, mas5: -0.13, mas20: -0.32, error20: 0.25, mas60: -0.61, favor20: 47),
  MedicionArchivo('Nasdaq', 'es', 8796,
      antes20: 1.37, mas5: -0.38, mas20: -0.84, error20: 0.30, mas60: -1.50, favor20: 45),
];
const episodiosDelArchivo = 338293, podcastsDelArchivo = 636, mencionesDelArchivo = 71475;

/// Un episodio y los valores que nombra.
class Episodio {
  final String podcast; // id del podcast
  final String titulo, notas, enlace;
  final DateTime fecha;
  final int duracion; // segundos (0 = no lo dice)
  final List<String> enTitulo, enNotas; // símbolos
  final int tono; // +1 el título usa palabras favorables, −1 desfavorables
  const Episodio(this.podcast, this.titulo, this.notas, this.enlace, this.fecha,
      {this.duracion = 0, this.enTitulo = const [], this.enNotas = const [], this.tono = 0});

  /// Todos los valores que nombra (primero los del título).
  List<String> get valores => [
        ...enTitulo,
        for (final s in enNotas)
          if (!enTitulo.contains(s)) s
      ];

  Map<String, dynamic> toJson() => {
        'p': podcast,
        't': titulo,
        if (notas.isNotEmpty) 'n': notas,
        'e': enlace,
        'd': fecha.millisecondsSinceEpoch,
        if (duracion > 0) 's': duracion,
        if (enTitulo.isNotEmpty) 'v': enTitulo,
        if (enNotas.isNotEmpty) 'w': enNotas,
        if (tono != 0) 'o': tono,
      };

  static Episodio fromJson(Map<String, dynamic> j) => Episodio(
        j['p'] as String? ?? '',
        j['t'] as String? ?? '',
        j['n'] as String? ?? '',
        j['e'] as String? ?? '',
        DateTime.fromMillisecondsSinceEpoch(((j['d'] as num?) ?? 0).toInt()),
        duracion: ((j['s'] as num?) ?? 0).toInt(),
        enTitulo: [for (final x in (j['v'] as List?) ?? const []) x as String],
        enNotas: [for (final x in (j['w'] as List?) ?? const []) x as String],
        tono: ((j['o'] as num?) ?? 0).toInt(),
      );
}

// ---------------------------------------------------------------------------
// Lectura de un canal
// ---------------------------------------------------------------------------

const _cabeceras = {
  'User-Agent': 'SimuladorIBEX/0.7 (Android; lector de podcasts)',
  'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
};

class LecturaPodcast {
  final List<Episodio> episodios;
  final bool sinCambios;
  final String? etag, modificado;
  final int bytes;

  /// Idioma que declara el canal (dos letras; vacío si no lo dice).
  final String idioma;
  const LecturaPodcast(this.episodios,
      {this.sinCambios = false, this.etag, this.modificado, this.bytes = 0, this.idioma = ''});
}

final _idiomaCanal = RegExp(r'<language>\s*([A-Za-z]{2})', caseSensitive: false);

/// Idioma que declara un canal en su cabecera (dos letras en minúscula; '' si no lo dice).
String idiomaDelCanal(String texto) {
  final cabecera = texto.length > 6000 ? texto.substring(0, 6000) : texto;
  return _idiomaCanal.firstMatch(cabecera)?.group(1)?.toLowerCase() ?? '';
}

/// Veces que se pide el canal de novedades de un canal de YouTube antes de darlo por
/// fallido. Su servidor contesta «503» a la mayoría de las peticiones (del 66 al 92 %
/// en las pruebas), sin que dependa del canal: a la primera se leyeron 29 de 101
/// canales y, pidiendo otra vez los que fallaban, 30 de 72 (investigacion/LEEME.md,
/// «Vídeos de YouTube»).
const intentosDeVideo = 3;

/// Lee lo más nuevo de un canal. Los canales de podcast traen todos sus episodios
/// (algunos pesan más de 20 MB) con los últimos al principio: se corta la descarga en
/// [maxBytes] y se entiende lo que haya llegado. Con [etag]/[modificado] de la lectura
/// anterior el servidor puede contestar «sin cambios» y no enviar nada. Con un canal de
/// YouTube, si el servidor falla se vuelve a pedir tras [pausa] (hasta [intentosDeVideo]).
Future<LecturaPodcast> leerPodcast(Podcast p,
    {http.Client? cliente,
    String? etag,
    String? modificado,
    int maxBytes = 120 * 1024,
    Duration pausa = const Duration(seconds: 2),
    Vigilante? vigilante}) async {
  final propio = cliente == null;
  final c = cliente ?? http.Client();
  try {
    final intentos = p.video ? intentosDeVideo : 1;
    late http.StreamedResponse r;
    for (var intento = 1; intento <= intentos; intento++) {
      final peticion = http.Request('GET', Uri.parse(p.url))
        ..headers.addAll({
          ..._cabeceras,
          if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
          if (modificado != null && modificado.isNotEmpty) 'If-Modified-Since': modificado,
        });
      r = await c.send(peticion).timeout(const Duration(seconds: 15));
      if (r.statusCode < 500 || intento == intentos) break;
      await r.stream.listen((_) {}).cancel();
      await Future<void>.delayed(pausa * intento);
    }
    if (r.statusCode == 304) {
      await r.stream.listen((_) {}).cancel();
      return LecturaPodcast(const [], sinCambios: true, etag: etag, modificado: modificado);
    }
    if (r.statusCode != 200) {
      await r.stream.listen((_) {}).cancel();
      throw Exception('respondió ${r.statusCode}');
    }
    final trozos = <int>[];
    final fin = Completer<void>();
    late final StreamSubscription<List<int>> escucha;
    escucha = r.stream.listen((trozo) {
      trozos.addAll(trozo);
      if (trozos.length >= maxBytes && !fin.isCompleted) fin.complete();
    }, onDone: () {
      if (!fin.isCompleted) fin.complete();
    }, onError: (Object e) {
      if (!fin.isCompleted) fin.completeError(e);
    }, cancelOnError: true);
    try {
      await fin.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      // Con lo que haya llegado: si no es bastante para entender nada, fallará al leerlo
    } finally {
      await escucha.cancel();
    }
    final texto = descodificar(trozos);
    return LecturaPodcast(interpretarPodcast(texto, p, vigilante: vigilante),
        etag: r.headers['etag'],
        modificado: r.headers['last-modified'],
        bytes: trozos.length,
        idioma: idiomaDelCanal(texto));
  } finally {
    if (propio) c.close();
  }
}

/// El documento del canal aunque llegue cortado: se queda con los episodios enteros.
XmlDocument _documento(String texto) {
  try {
    return XmlDocument.parse(texto);
  } on Exception {
    // cortado a medias: se intenta cerrar tras el último episodio completo
  }
  const cierres = ['</item>', '</entry>'];
  const restos = ['</channel></rss>', '</feed>'];
  for (var k = 0; k < cierres.length; k++) {
    final i = texto.lastIndexOf(cierres[k]);
    if (i <= 0) continue;
    try {
      return XmlDocument.parse(texto.substring(0, i + cierres[k].length) + restos[k]);
    } on Exception {
      // se prueba la otra forma
    }
  }
  throw const FormatException('no se entiende el canal');
}

final _bloque = RegExp(r'<\s*(br|/p|/li|/div|/h\d|/tr)\b[^>]*>|[\r\n]+', caseSensitive: false);
final _corte = RegExp(r'https?://\S+|www\.\S+|(?<=[.!?…:;])\s+|\s[|•·–—-]{1,3}\s|\p{So}+',
    unicode: true);
final _cifras = RegExp(r'\d+');

/// Nombres de empresas que en un podcast casi siempre son la plataforma donde se
/// escucha o una red social («en Apple Podcasts», «síguenos en Instagram»).
final _plataformas = RegExp(
    r'\b(apple\s+(podcasts?|music|tv|store|books|watch)|'
    r'google\s+(podcasts?|play|maps|news|forms|drive|meet)|'
    r'amazon\s+(music|prime|audible|alexa|kindle)|itunes|youtube(\s+music)?|instagram|facebook|'
    r'whatsapp)\b',
    caseSensitive: false);

/// Las notas de un episodio partidas en frases y líneas (sin etiquetas ni enlaces).
List<String> segmentosDeNotas(String html) {
  final out = <String>[];
  for (final linea in html.split(_bloque)) {
    final limpia = limpiarTexto(linea);
    if (limpia.isEmpty) continue;
    for (final s in limpia.split(_corte)) {
      final t = s.trim();
      if (t.length > 2) out.add(t);
    }
  }
  return out;
}

String _clave(String segmento) {
  final k = segmento.toLowerCase().replaceAll(_cifras, '#');
  return k.length > 90 ? k.substring(0, 90) : k;
}

/// De las notas de varios episodios de un mismo podcast quita lo que se repite de uno a
/// otro (enlaces a redes, avisos legales, patrocinios) y deja lo propio de cada uno.
List<String> quitarRepetido(List<List<String>> notas) {
  final cuenta = <String, int>{};
  for (final segs in notas) {
    for (final k in {for (final s in segs) _clave(s)}) {
      cuenta[k] = (cuenta[k] ?? 0) + 1;
    }
  }
  // Con pocos episodios a la vista basta que una frase salga en dos para darla por repetida
  final limite = notas.length >= 5 ? 3 : 2;
  return [
    for (final segs in notas)
      _unir([
        for (final s in segs)
          if (notas.length < 2 || (cuenta[_clave(s)] ?? 0) < limite) s
      ]).replaceAll(_plataformas, ' ').replaceAll(RegExp(r'\s+'), ' ').trim()
  ];
}

const _finales = '.!?…:;,';

/// Une las frases con un punto, salvo detrás de las que ya acaban en un signo.
String _unir(List<String> segmentos) {
  final b = StringBuffer();
  var anterior = '';
  for (final s in segmentos) {
    if (anterior.isNotEmpty) {
      b.write(_finales.contains(anterior[anterior.length - 1]) ? ' ' : '. ');
    }
    b.write(s);
    anterior = s;
  }
  return b.toString();
}

List<String> _valoresEn(Vigilante v, String texto, String contexto) {
  if (texto.isEmpty) return const [];
  final may = palabras(texto);
  if (may.isEmpty) return const [];
  final minus = [for (final w in may) w.toLowerCase()];
  final mayC = palabras(contexto);
  final minusC = [for (final w in mayC) w.toLowerCase()];
  final vistos = <String>{};
  for (final e in v.empresas(may, minus, mayCtx: mayC, minusCtx: minusC, economica: true)) {
    vistos.add(e.$1);
  }
  return vistos.toList()..sort();
}

int _segundos(String d) {
  final t = d.trim();
  if (t.isEmpty) return 0;
  var s = 0.0;
  for (final parte in t.split(':')) {
    final x = double.tryParse(parte.trim());
    if (x == null) return 0;
    s = s * 60 + x;
  }
  return s.round();
}

/// Entiende el canal de un podcast (RSS; también cortado a medias) o el de novedades
/// de un canal de YouTube (Atom) y saca de cada episodio o vídeo qué valores nombra en
/// el título y en las notas o la descripción.
List<Episodio> interpretarPodcast(String texto, Podcast p, {int maximo = 40, Vigilante? vigilante}) {
  final v = vigilante ?? Vigilante.propio;
  final doc = _documento(texto);
  final items = doc.descendantElements
      .where((e) {
        final n = e.name.local.toLowerCase();
        return n == 'item' || n == 'entry';
      })
      .take(maximo)
      .toList();
  final titulos = <String>[], enlaces = <String>[];
  final fechas = <DateTime?>[];
  final duraciones = <int>[];
  final notas = <List<String>>[];
  for (final item in items) {
    var titulo = '', enlace = '', audio = '', fecha = '', duracion = '', cuerpo = '';
    for (final h in item.childElements) {
      final n = h.name.local.toLowerCase();
      final t = h.innerText.trim();
      if (n == 'title' && titulo.isEmpty) {
        titulo = limpiarTexto(t);
      } else if (n == 'link' && enlace.isEmpty) {
        enlace = t.isNotEmpty ? t : (h.getAttribute('href') ?? '');
      } else if (n == 'enclosure' && audio.isEmpty) {
        audio = h.getAttribute('url') ?? '';
      } else if ((n == 'pubdate' || n == 'published' || n == 'updated' || n == 'date') &&
          fecha.isEmpty) {
        fecha = t;
      } else if (n == 'duration' && duracion.isEmpty) {
        duracion = t;
      } else if ((n == 'description' || n == 'encoded' || n == 'summary' || n == 'subtitle') &&
          t.length > cuerpo.length) {
        cuerpo = t;
      } else if (n == 'group') {
        // YouTube: la descripción del vídeo va dentro de <media:group>
        for (final g in h.childElements) {
          if (g.name.local.toLowerCase() != 'description') continue;
          final d = g.innerText.trim();
          if (d.length > cuerpo.length) cuerpo = d;
        }
      }
    }
    if (titulo.isEmpty) continue;
    titulos.add(titulo);
    enlaces.add(enlace.isNotEmpty ? enlace : audio);
    fechas.add(fechaCanal(fecha));
    duraciones.add(_segundos(duracion));
    notas.add(segmentosDeNotas(cuerpo));
  }
  final propias = quitarRepetido(notas);
  final out = <Episodio>[];
  for (var k = 0; k < titulos.length; k++) {
    final fecha = fechas[k];
    if (fecha == null) continue;
    // (para buscar empresas, el título sin los nombres de las plataformas)
    final titulo = titulos[k].replaceAll(_plataformas, ' ');
    final contexto = '$titulo. ${propias[k]}';
    final enTitulo = _valoresEn(v, titulo, contexto);
    final enNotas = _valoresEn(v, propias[k], contexto);
    final minus = [for (final w in palabras(titulo)) w.toLowerCase()];
    out.add(Episodio(
      p.id,
      titulos[k],
      propias[k].length > 320 ? '${propias[k].substring(0, 320)}…' : propias[k],
      enlaces[k],
      fecha,
      duracion: duraciones[k],
      enTitulo: enTitulo,
      enNotas: [
        for (final s in enNotas)
          if (!enTitulo.contains(s)) s
      ],
      tono: enTitulo.isEmpty && enNotas.isEmpty ? 0 : v.tono(minus, p.idioma),
    ));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Lo aprendido de cada podcast
// ---------------------------------------------------------------------------

/// Qué hicieron los valores después de que un podcast los nombrara, medido por la app
/// desde que lo sigue: exceso frente al índice y frente a lo normal del valor (en %).
class HistorialPodcast {
  int n5, n20;
  double media5, media20, favor5, favor20;
  HistorialPodcast(
      {this.n5 = 0, this.n20 = 0, this.media5 = 0, this.media20 = 0, this.favor5 = 0, this.favor20 = 0});

  void aprender(int sesiones, double exceso) {
    if (sesiones == 5) {
      n5++;
      media5 += (exceso - media5) / n5;
      favor5 += ((exceso > 0 ? 1 : 0) - favor5) / n5;
    } else {
      n20++;
      media20 += (exceso - media20) / n20;
      favor20 += ((exceso > 0 ? 1 : 0) - favor20) / n20;
    }
  }

  Map<String, dynamic> toJson() =>
      {'n5': n5, 'n20': n20, 'm5': media5, 'm20': media20, 'f5': favor5, 'f20': favor20};

  static HistorialPodcast fromJson(Map<String, dynamic> j) => HistorialPodcast(
        n5: ((j['n5'] as num?) ?? 0).toInt(),
        n20: ((j['n20'] as num?) ?? 0).toInt(),
        media5: ((j['m5'] as num?) ?? 0).toDouble(),
        media20: ((j['m20'] as num?) ?? 0).toDouble(),
        favor5: ((j['f5'] as num?) ?? 0).toDouble(),
        favor20: ((j['f20'] as num?) ?? 0).toDouble(),
      );
}

int _hasta(Serie s, DateTime fecha) {
  // última vela con fecha <= la dada (−1 si no hay)
  var lo = 0, hi = s.velas.length - 1, r = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (s.velas[mid].fecha.isAfter(fecha)) {
      hi = mid - 1;
    } else {
      r = mid;
      lo = mid + 1;
    }
  }
  return r;
}

double? _exceso(Serie s, Serie indice, int a, int b) {
  final ia = _hasta(indice, s.velas[a].fecha), ib = _hasta(indice, s.velas[b].fecha);
  if (ia < 0 || ib < 0) return null;
  final ca = s.velas[a].cierre, ci = indice.velas[ia].cierre;
  if (ca <= 0 || ci <= 0) return null;
  return (s.velas[b].cierre / ca - indice.velas[ib].cierre / ci) * 100;
}

/// Lo que hizo el valor entre la vela [i] y [k] sesiones después, frente a su índice y
/// descontando lo que ese valor venía haciendo de media en el año anterior (en %). Así
/// un valor que lleva meses batiendo al índice no cuenta como acierto de quien lo nombra.
/// Devuelve null si no se puede medir (faltan datos o hay un salto imposible).
double? excesoSobreLoNormal(Serie s, Serie indice, int i, int k) {
  if (i < 0 || i + k >= s.velas.length) return null;
  final e = _exceso(s, indice, i, i + k);
  if (e == null || e.abs() > 60) return null;
  var suma = 0.0, n = 0;
  for (var a = math.max(0, i - 250); a + k <= i; a++) {
    final x = _exceso(s, indice, a, a + k);
    if (x != null && x.abs() <= 60) {
      suma += x;
      n++;
    }
  }
  return e - (n >= 60 ? suma / n : 0.0);
}

class ResumenEscucha {
  /// Episodios nuevos de este ciclo (los más recientes primero).
  final List<Episodio> nuevos;

  /// Resultados medidos en este ciclo, ya redactados para el diario: los de los
  /// podcasts y, aparte, los de los canales de YouTube.
  final List<String> lecciones, leccionesDeVideo;
  final int leidos, fallados;

  /// Podcasts que la app ha empezado a seguir en este ciclo (revisión mensual) y
  /// nombres de los que ha dejado de seguir porque ya no publican.
  final List<Podcast> descubiertos;
  final List<String> retirados;

  /// Resumen de la revisión mensual si ha terminado en este ciclo (para el diario).
  final String? revision;

  /// Nombre de cada podcast que se sigue (por su id).
  final Map<String, String> nombres;
  const ResumenEscucha(this.nuevos, this.lecciones, this.leidos, this.fallados,
      {this.leccionesDeVideo = const [],
      this.descubiertos = const [],
      this.retirados = const [],
      this.revision,
      this.nombres = const {}});
}

/// ¿Es de un canal de YouTube? (los canales de vídeo llevan ese prefijo en su id)
bool esVideo(String idDeLaFuente) => idDeLaFuente.startsWith('yt_');

String _huella(String podcast, String titulo, DateTime fecha) {
  var h = 0x811c9dc5;
  for (final c in '$podcast|${titulo.toLowerCase()}|${fecha.millisecondsSinceEpoch ~/ 60000}'
      .codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

String _porcentaje(double x) =>
    '${x >= 0 ? '+' : '−'}${x.abs().toStringAsFixed(1).replaceAll('.', ',')} %';

/// Por qué no se sigue un podcast de las listas, en singular y en plural.
const _porQueNo = <String, List<String>>{
  'idioma': ['no está en español ni en inglés', 'no están en español ni en inglés'],
  'parado': ['no publica desde hace un mes', 'no publican desde hace un mes'],
  'maquina': ['saca demasiados episodios al día', 'sacan demasiados episodios al día'],
  'valores': ['no habla lo bastante de los valores que sigo',
      'no hablan lo bastante de los valores que sigo'],
  'mudo': ['no ha respondido (lo miro otra vez el mes que viene)',
      'no han respondido (los miro otra vez el mes que viene)'],
  'cupo': ['vale, pero ya no caben más este mes (lo miro en la próxima revisión)',
      'valen, pero ya no caben más este mes (los miro en la próxima revisión)'],
};

/// «3 no hablan de los valores que sigo», «1 está en otro idioma»...
String fraseDeMotivo(String motivo, int n) {
  final f = _porQueNo[motivo];
  return f == null ? '$n: $motivo' : '$n ${f[n == 1 ? 0 : 1]}';
}

/// Idioma en el que se lee un podcast encontrado en las listas: el que declara su canal
/// si es español o inglés; el de la lista si no declara ninguno; null si declara otro.
String? idiomaDePodcast(String delCanal, String deLaLista) {
  if (delCanal.isEmpty) return deLaLista;
  return delCanal == 'es' || delCanal == 'en' ? delCanal : null;
}

/// Por qué no se empieza a seguir un podcast encontrado en las listas (null = sí se
/// sigue): 'idioma', 'parado', 'maquina' o 'valores'. [episodios]: los últimos de su
/// canal; [idioma]: el de [idiomaDePodcast]. Tiene que estar en español o en inglés,
/// seguir publicando, no ser una máquina de sacar episodios y hablar de varios de los
/// valores que sigo.
///
/// Cuánto es «hablar»: con la regla floja (3 episodios y el 15 %) pasaban 138 de los 409
/// podcasts activos de las listas, entre ellos los de un solo tema que nombran siempre
/// a la misma empresa. Pidiendo además variedad de valores quedan 84, que son los de
/// bolsa (investigacion/LEEME.md). En inglés hay cientos y se pide más; en español hay
/// pocos y basta con menos.
String? motivoParaNoSeguir(List<Episodio> episodios, DateTime ahora, {required String? idioma}) {
  if (idioma == null) return 'idioma';
  final recientes = [
    for (final e in episodios)
      if (ahora.difference(e.fecha).inDays < 30 && !e.fecha.isAfter(ahora.add(const Duration(days: 1))))
        e
  ]..sort((a, b) => b.fecha.compareTo(a.fecha));
  if (recientes.length < 2) return 'parado';
  if (recientes.length >= 30 &&
      recientes.first.fecha.difference(recientes[29].fecha).inHours < 36) {
    return 'maquina';
  }
  final conValores = recientes.where((e) => e.valores.isNotEmpty).length;
  final distintos = {for (final e in recientes) ...e.valores}.length;
  final ingles = idioma == 'en';
  final minEpisodios = ingles ? 4 : 3, minPorCien = ingles ? 20 : 15, minValores = ingles ? 6 : 3;
  if (conValores < minEpisodios ||
      conValores * 100 < recientes.length * minPorCien ||
      distintos < minValores) {
    return 'valores';
  }
  return null;
}

/// ¿Publica casi a diario? (para leerlo más a menudo)
bool publicaADiario(List<Episodio> episodios, DateTime ahora) {
  final recientes = [
    for (final e in episodios)
      if (ahora.difference(e.fecha).inDays < 30) e.fecha
  ]..sort();
  if (recientes.length < 5) return false;
  final dias = math.max(1, ahora.difference(recientes.first).inDays);
  return recientes.length / dias >= 0.5;
}

class Escucha {
  final Almacen al;
  Escucha(this.al);

  static const archivo = 'podcasts';
  static const _maxEpisodios = 400, _maxSucesos = 1500;

  /// Cada cuánto se lee un podcast diario y uno que no lo es.
  static const cadaDiario = Duration(hours: 8), cadaOtros = Duration(hours: 24);

  /// Cuánto se espera para volver a leer un canal que ha fallado: una hora un podcast
  /// y un cuarto de hora un canal de YouTube (su servidor falla al azar, no por canal:
  /// lo que no sale ahora suele salir en el ciclo siguiente).
  static const reintento = Duration(hours: 1), reintentoDeVideo = Duration(minutes: 15);

  /// Canales que se leen como mucho en un ciclo (el resto, en los siguientes). Los de
  /// YouTube llevan su cupo aparte: su servidor falla a menudo y, a fuerza de
  /// reintentarlos, no deben quitar el sitio a los podcasts (ni al revés).
  static const porCiclo = 12, videosPorCiclo = 12;

  /// Hasta cuántos días de antigüedad se recoge un episodio.
  static const diasRecientes = 4;

  /// Revisión de podcasts nuevos: cada cuánto, cuántos se miran cada vez como mucho,
  /// cuántos se añaden cada vez y cuántos hallados por la app se siguen a la vez.
  static const cadaRevision = Duration(days: 30);
  static const maxMirados = 40, maxAnadidos = 6, maxHallados = 24;

  /// Listas de Apple Podcasts que se miran: país, género (1412 Inversión, 1490
  /// Noticias de negocios) e idioma que se supone si el canal no dice el suyo.
  static const _listas = [
    ['es', '1412', 'es'],
    ['es', '1490', 'es'],
    ['us', '1412', 'en'],
    ['us', '1490', 'en'],
  ];

  Map<String, dynamic> leerTodo() => al.leerJson(archivo) ?? <String, dynamic>{};

  static List<Episodio> episodiosDe(Map<String, dynamic> j) => [
        for (final e in (j['episodios'] as List? ?? const []))
          Episodio.fromJson((e as Map).cast<String, dynamic>())
      ];

  static Map<String, HistorialPodcast> historialDe(Map<String, dynamic> j) => {
        for (final e in ((j['historial'] as Map?) ?? const {}).entries)
          e.key as String: HistorialPodcast.fromJson((e.value as Map).cast<String, dynamic>())
      };

  /// Podcasts que la app ha encontrado por su cuenta en las revisiones mensuales.
  static List<Podcast> halladosDe(Map<String, dynamic> j) => [
        for (final e in (j['hallados'] as List? ?? const []))
          Podcast.fromJson((e as Map).cast<String, dynamic>())
      ];

  /// Todo lo que se lee: los podcasts y los canales de YouTube de la lista de la app y
  /// los podcasts hallados después.
  static List<Podcast> podcastsDe(Map<String, dynamic> j) =>
      [...fuentesDeEscucha, ...halladosDe(j)];

  /// Cuándo toca la próxima revisión de podcasts nuevos (null: aún no se ha hecho
  /// ninguna; la primera se hace en cuanto hay red).
  static DateTime? proximaRevision(Map<String, dynamic> j) {
    final ultima = (j['revision'] as num?)?.toInt();
    return ultima == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ultima).add(cadaRevision);
  }

  /// Episodios guardados, los más recientes primero.
  List<Episodio> episodios() => episodiosDe(leerTodo());

  /// Episodios de los últimos [dias] días que nombran un valor.
  static List<Episodio> deUnValor(List<Episodio> l, String simbolo, DateTime ahora, {int dias = 14}) =>
      [
        for (final e in l)
          if (ahora.difference(e.fecha).inDays < dias && e.valores.contains(simbolo)) e
      ];

  /// Cuántos episodios nombran cada valor en los últimos [dias] días (de más a menos).
  static List<MapEntry<String, int>> masNombrados(List<Episodio> l, DateTime ahora, {int dias = 7}) {
    final cuenta = <String, int>{};
    for (final e in l) {
      if (ahora.difference(e.fecha).inDays >= dias) continue;
      for (final s in e.valores) {
        cuenta[s] = (cuenta[s] ?? 0) + 1;
      }
    }
    return cuenta.entries.toList()
      ..sort((a, b) {
        final d = b.value.compareTo(a.value);
        return d != 0 ? d : a.key.compareTo(b.key);
      });
  }

  /// Sesión en cuyo cierre el episodio ya estaba publicado (fecha local de su bolsa).
  static DateTime diaDeReferencia(String simbolo, DateTime publicado) {
    final m = mercadoDeSimbolo(simbolo);
    final h = horaMercado(m, publicado);
    final cierre = m == Mercado.espana ? 17 * 60 + 35 : 16 * 60;
    final dia = DateTime(h.year, h.month, h.day);
    return h.hour * 60 + h.minute > cierre ? DateTime(h.year, h.month, h.day + 1) : dia;
  }

  /// Lee los podcasts que tocan, apunta los valores que nombran los episodios nuevos y
  /// mide lo que pasó con los ya apuntados. Una vez al mes busca podcasts nuevos.
  /// [canalesDePrueba]: el contenido de cada canal dado a mano (para las pruebas, sin
  /// red). [soloSeguir]: sin leer nada. [revisarYa]: hace la revisión mensual aunque no
  /// toque (para las pruebas).
  Future<ResumenEscucha> ciclo({
    required DateTime ahora,
    http.Client? cliente,
    void Function(String mensaje)? progreso,
    List<Podcast>? lista,
    bool soloSeguir = false,
    bool revisarYa = false,
    Map<String, String>? canalesDePrueba,
    Duration pausa = const Duration(seconds: 2),
  }) async {
    final j = leerTodo();
    final canales = Map<String, dynamic>.from((j['canales'] as Map?) ?? const {});
    final episodios = episodiosDe(j);
    final vistos = Map<String, dynamic>.from((j['vistos'] as Map?) ?? const {});
    final claves = Map<String, dynamic>.from((j['claves'] as Map?) ?? const {});
    final sucesos = [
      for (final s in (j['sucesos'] as List? ?? const [])) (s as Map).cast<String, dynamic>()
    ];
    final hist = historialDe(j);
    final hallados = halladosDe(j);
    final revision = _Revision.de(j);
    final nuevos = <Episodio>[];
    final descubiertos = <Podcast>[];
    final retirados = <String>[];
    String? resumenRevision;
    var leidos = 0, fallados = 0;
    final ms = ahora.millisecondsSinceEpoch;

    final conRed = !soloSeguir && canalesDePrueba == null;
    final propio = cliente == null && conRed;
    final c = conRed ? (cliente ?? http.Client()) : null;
    try {
      // Una vez al mes: podcasts nuevos en las listas de los más escuchados
      if (c != null) {
        try {
          resumenRevision = await _revisar(
              revision, hallados, canales, lista ?? fuentesDeEscucha, ahora, c, descubiertos,
              retirados, progreso,
              ya: revisarYa);
        } catch (e) {
          // Si falla (sin red, Apple no contesta), se vuelve a intentar al día siguiente
          revision.error = '$e';
          revision.reintento = ms + const Duration(hours: 24).inMilliseconds;
        }
      }

      if (!soloSeguir) {
        final todos = [...(lista ?? fuentesDeEscucha), ...hallados];
        int ultima(Podcast p) => (((canales[p.id] as Map?)?['leido'] as num?) ?? 0).toInt();
        final tocan = [
          for (final p in todos)
            if (canalesDePrueba != null
                ? canalesDePrueba.containsKey(p.id)
                : ms - ultima(p) >= (p.diario ? cadaDiario : cadaOtros).inMilliseconds)
              p
        ]..sort((a, b) => ultima(a).compareTo(ultima(b)));
        final lote = canalesDePrueba != null
            ? tocan
            : [
                ...tocan.where((p) => !p.video).take(porCiclo),
                ...tocan.where((p) => p.video).take(videosPorCiclo),
              ];
        if (lote.isNotEmpty) {
          final nv = lote.where((p) => p.video).length;
          progreso?.call(nv == 0
              ? 'Leyendo ${lote.length} podcasts de bolsa...'
              : (nv == lote.length
                  ? 'Leyendo $nv canales de YouTube...'
                  : 'Leyendo ${lote.length - nv} podcasts y $nv canales de YouTube...'));
        }
        const aLaVez = 6;
        for (var a = 0; a < lote.length; a += aLaVez) {
          final grupo = lote.sublist(a, math.min(a + aLaVez, lote.length));
          final lecturas = await Future.wait([
            for (final p in grupo)
              _leerUno(p, c, (canales[p.id] as Map?) ?? const {}, canalesDePrueba?[p.id],
                  pausa: pausa)
          ]);
          for (var k = 0; k < grupo.length; k++) {
            final p = grupo[k];
            final previo = ((canales[p.id] as Map?) ?? const {}).cast<String, dynamic>();
            final r = lecturas[k];
            if (r.error != null) {
              fallados++;
              // Se vuelve a intentar dentro de un rato, no en cada ciclo
              final espera = (p.diario ? cadaDiario : cadaOtros).inMilliseconds;
              canales[p.id] = {
                ...previo,
                'error': r.error,
                'fallo': ms,
                'leido': ms - espera + (p.video ? reintentoDeVideo : reintento).inMilliseconds,
              };
              continue;
            }
            leidos++;
            final nuevosDelCanal = _apuntar(p, r.lectura!.episodios, ahora, episodios, nuevos,
                vistos, claves, sucesos);
            var ultimo = ((previo['ultimo'] as num?) ?? 0).toInt();
            for (final e in r.lectura!.episodios) {
              ultimo = math.max(ultimo, e.fecha.millisecondsSinceEpoch);
            }
            canales[p.id] = {
              'ok': ms,
              'leido': ms,
              'n': r.lectura!.sinCambios ? (previo['n'] ?? 0) : r.lectura!.episodios.length,
              'nuevos': nuevosDelCanal,
              if (ultimo > 0) 'ultimo': ultimo,
              if (r.lectura!.sinCambios) 'sinCambios': true,
              if (r.lectura!.etag != null) 'etag': r.lectura!.etag,
              if (r.lectura!.modificado != null) 'mod': r.lectura!.modificado,
            };
          }
        }
      }
    } finally {
      if (propio) c?.close();
    }

    // Seguimiento de lo apuntado: como mucho cada dos horas (los cierres no cambian antes)
    final nombres = {
      for (final p in [...(lista ?? fuentesDeEscucha), ...hallados]) p.id: p.nombre
    };
    final lecciones = <String>[], leccionesDeVideo = <String>[];
    final seguido = ((j['seguido'] as num?) ?? 0).toInt();
    final tocaSeguir = canalesDePrueba != null ||
        soloSeguir ||
        ms - seguido >= const Duration(hours: 2).inMilliseconds;
    if (tocaSeguir) _seguir(sucesos, hist, ahora, lecciones, leccionesDeVideo, nombres);

    // Limpieza
    nuevos.sort((a, b) => b.fecha.compareTo(a.fecha));
    episodios.sort((a, b) => b.fecha.compareTo(a.fecha));
    episodios.removeWhere((e) => ahora.difference(e.fecha).inDays > 21);
    if (episodios.length > _maxEpisodios) episodios.removeRange(_maxEpisodios, episodios.length);
    final limite = ms - const Duration(days: 30).inMilliseconds;
    vistos.removeWhere((_, v) => (v as num) < limite);
    claves.removeWhere((_, v) => (v as num) < limite);
    sucesos.removeWhere((s) =>
        s['x'] == true ||
        s['m20'] != null ||
        ms - (s['d'] as num) > const Duration(days: 75).inMilliseconds);
    if (sucesos.length > _maxSucesos) sucesos.removeRange(0, sucesos.length - _maxSucesos);

    al.guardarJson(archivo, {
      'hora': ms,
      'lectura': soloSeguir ? j['lectura'] : ms,
      'seguido': tocaSeguir ? ms : seguido,
      'canales': canales,
      'episodios': [for (final e in episodios) e.toJson()],
      'vistos': vistos,
      'claves': claves,
      'sucesos': sucesos,
      'historial': hist.map((k, v) => MapEntry(k, v.toJson())),
      'hallados': [for (final p in hallados) p.toJson()],
      ...revision.toJson(),
    });
    return ResumenEscucha(nuevos, lecciones, leidos, fallados,
        leccionesDeVideo: leccionesDeVideo,
        descubiertos: descubiertos,
        retirados: retirados,
        revision: resumenRevision,
        nombres: nombres);
  }

  /// Guarda los episodios que no se habían visto y apunta cada valor que nombran.
  /// Devuelve cuántos episodios eran nuevos.
  int _apuntar(Podcast p, List<Episodio> leidos, DateTime ahora, List<Episodio> episodios,
      List<Episodio> nuevos, Map<String, dynamic> vistos, Map<String, dynamic> claves,
      List<Map<String, dynamic>> sucesos) {
    final ms = ahora.millisecondsSinceEpoch;
    var n = 0;
    for (final e in leidos) {
      final edad = ahora.difference(e.fecha);
      if (edad.inDays >= diasRecientes || edad.inHours < -24) continue;
      final h = _huella(p.id, e.titulo, e.fecha);
      if (vistos.containsKey(h)) continue;
      vistos[h] = ms;
      n++;
      nuevos.add(e);
      episodios.add(e);
      for (final s in e.valores) {
        final dia = diaDeReferencia(s, e.fecha);
        final clave = '${p.id}|$s|${dia.millisecondsSinceEpoch}';
        if (claves.containsKey(clave)) continue; // el mismo podcast, el mismo día
        claves[clave] = ms;
        sucesos.add({
          'p': p.id,
          's': s,
          'd': e.fecha.millisecondsSinceEpoch,
          'dia': dia.millisecondsSinceEpoch,
          if (e.enTitulo.contains(s)) 't': true,
        });
      }
    }
    return n;
  }

  Future<_Leido> _leerUno(Podcast p, http.Client? c, Map previo, String? dePrueba,
      {Duration pausa = const Duration(seconds: 2)}) async {
    try {
      if (dePrueba != null) {
        return _Leido(
            LecturaPodcast(interpretarPodcast(dePrueba, p), idioma: idiomaDelCanal(dePrueba)), null);
      }
      return _Leido(
          await leerPodcast(p,
              cliente: c,
              etag: previo['etag'] as String?,
              modificado: previo['mod'] as String?,
              pausa: pausa),
          null);
    } catch (e) {
      final txt = '$e';
      return _Leido(null, txt.length > 90 ? txt.substring(0, 90) : txt);
    }
  }

  // -------------------------------------------------------------------------
  // Revisión mensual: podcasts nuevos
  // -------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _json(http.Client c, String url) async {
    final r = await c.get(Uri.parse(url), headers: _cabeceras).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('Apple Podcasts respondió ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
    return j is Map<String, dynamic> ? j : null;
  }

  /// Un paso de la revisión mensual. Primero (cuando toca) hace la cola de podcasts que
  /// no conocía; después, en cada ciclo, lee unos pocos de la cola y decide. Devuelve el
  /// resumen cuando la revisión termina; null mientras tanto.
  Future<String?> _revisar(_Revision rev, List<Podcast> hallados, Map<String, dynamic> canales,
      List<Podcast> base, DateTime ahora, http.Client c, List<Podcast> descubiertos,
      List<String> retirados, void Function(String)? progreso,
      {bool ya = false}) async {
    final ms = ahora.millisecondsSinceEpoch;
    if (rev.cola == null) {
      // La primera, nada más instalar: las listas cambian a diario y desde que se hizo
      // la de la app ([fechaDeLaLista]) ya puede haber alguno nuevo
      final ultima = rev.ultima;
      final pronto = ultima != null && ms - ultima < cadaRevision.inMilliseconds;
      if (!ya && (pronto || ms < rev.reintento)) return null;
      progreso?.call('Revisión mensual: buscando podcasts de bolsa nuevos...');
      // Los que hallé yo y llevan dos meses sin publicar se dejan de seguir
      hallados.removeWhere((p) {
        final ultimo = (((canales[p.id] as Map?)?['ultimo'] as num?) ?? p.hallado).toInt();
        final parado = ms - ultimo > const Duration(days: 60).inMilliseconds;
        if (parado) {
          retirados.add(p.nombre);
          canales.remove(p.id);
          rev.descartados[p.id.replaceFirst('apple_', '')] = ms;
        }
        return parado;
      });
      // Fichas de las listas que no conozco
      final conocidas = {
        ...revisadosEnLaInvestigacion,
        for (final k in rev.descartados.keys) int.tryParse(k) ?? 0,
        for (final p in hallados) int.tryParse(p.id.replaceFirst('apple_', '')) ?? 0,
      };
      final porLista = <List<int>>[];
      for (final l in _listas) {
        final j = await _json(
            c, 'https://itunes.apple.com/${l[0]}/rss/toppodcasts/limit=100/genre=${l[1]}/json');
        final entradas = (j?['feed'] as Map?)?['entry'];
        final lista = entradas is List ? entradas : (entradas is Map ? [entradas] : const []);
        porLista.add([
          for (final e in lista)
            int.tryParse('${(((e as Map)['id'] as Map?)?['attributes'] as Map?)?['im:id']}') ?? 0
        ]);
      }
      // De las cuatro listas a la vez, por orden de puesto (primero las más escuchadas)
      final nuevas = <int, String>{}; // ficha -> idioma de la lista
      for (var puesto = 0; puesto < 100; puesto++) {
        for (var k = 0; k < porLista.length; k++) {
          if (puesto >= porLista[k].length) continue;
          final ficha = porLista[k][puesto];
          if (ficha > 0 && !conocidas.contains(ficha)) {
            nuevas.putIfAbsent(ficha, () => _listas[k][2]);
          }
        }
      }
      final cola = <Map<String, dynamic>>[];
      final urls = {for (final p in [...base, ...hallados]) p.url};
      final fichas = nuevas.keys.take(maxMirados).toList();
      for (var a = 0; a < fichas.length; a += 100) {
        final grupo = fichas.sublist(a, math.min(a + 100, fichas.length));
        final j = await _json(
            c, 'https://itunes.apple.com/lookup?entity=podcast&id=${grupo.join(',')}');
        for (final r in (j?['results'] as List?) ?? const []) {
          if (r is! Map) continue;
          final ficha = (r['collectionId'] as num?)?.toInt();
          final url = r['feedUrl'] as String? ?? '';
          if (ficha == null || !nuevas.containsKey(ficha) || url.isEmpty || urls.contains(url)) {
            continue;
          }
          urls.add(url);
          cola.add({
            'id': ficha,
            'n': r['collectionName'] as String? ?? '',
            'a': r['artistName'] as String? ?? '',
            'u': url,
            'i': nuevas[ficha] ?? 'es',
          });
        }
      }
      // Las fichas sin canal (o que no ha devuelto Apple) no se vuelven a mirar en 3 meses
      for (final f in fichas) {
        if (!cola.any((x) => x['id'] == f)) rev.descartados['$f'] = ms;
      }
      rev
        ..cola = cola
        ..ultima = ms
        ..mirados = 0
        ..anadidos = []
        ..motivos = {}
        ..error = null;
    }

    // Unos pocos de la cola en cada ciclo
    final cola = rev.cola!;
    bool lleno() => rev.anadidos.length >= maxAnadidos || hallados.length >= maxHallados;
    void noSigo(String motivo) =>
        rev.motivos[motivo] = ((rev.motivos[motivo] as num?) ?? 0).toInt() + 1;
    const porVez = 4;
    final ahoraTocan = lleno() ? const <Map<String, dynamic>>[] : cola.take(porVez).toList();
    if (ahoraTocan.isNotEmpty) {
      progreso?.call('Revisión mensual: mirando ${ahoraTocan.length} podcasts nuevos...');
    }
    final lecturas = await Future.wait([
      for (final x in ahoraTocan)
        _leerUno(
            Podcast('apple_${x['id']}', x['n'] as String, x['a'] as String, x['u'] as String,
                idioma: x['i'] as String),
            c,
            const {},
            null)
    ]);
    for (var k = 0; k < ahoraTocan.length; k++) {
      final x = ahoraTocan[k];
      cola.remove(x);
      rev.mirados++;
      final r = lecturas[k].lectura;
      if (r == null) {
        noSigo('mudo'); // puede ser un fallo de un día: no se descarta
        continue;
      }
      final idioma = idiomaDePodcast(r.idioma, x['i'] as String);
      final motivo = motivoParaNoSeguir(r.episodios, ahora, idioma: idioma);
      if (motivo != null) {
        rev.descartados['${x['id']}'] = ms;
        noSigo(motivo);
        continue;
      }
      if (lleno()) {
        noSigo('cupo');
        continue;
      }
      final p = Podcast('apple_${x['id']}', x['n'] as String, x['a'] as String, x['u'] as String,
          idioma: idioma ?? x['i'] as String,
          diario: publicaADiario(r.episodios, ahora),
          hallado: ms);
      hallados.add(p);
      descubiertos.add(p);
      rev.anadidos.add(p.nombre);
    }
    // Si ya no caben más, lo que queda en la cola se mira en la próxima revisión
    if (cola.isNotEmpty && !lleno()) return null;

    // Terminada
    final resumen = _resumenDeRevision(rev, cola.length);
    rev
      ..cola = null
      ..resumen = resumen;
    // Lo descartado se olvida a los tres meses, por si ha cambiado
    final caduca = ms - const Duration(days: 90).inMilliseconds;
    rev.descartados.removeWhere((_, v) => (v as num) < caduca);
    return resumen;
  }

  /// [sinMirar]: los que se quedan en la cola porque ya no caben más.
  static String _resumenDeRevision(_Revision rev, int sinMirar) {
    final pendientes = sinMirar == 0
        ? ''
        : ' ${sinMirar == 1 ? 'Queda 1 sin mirar' : 'Quedan $sinMirar sin mirar'} porque ya no '
            'caben más: lo haré en la próxima revisión.';
    if (rev.mirados == 0) {
      return sinMirar > 0
          ? 'Revisión mensual de podcasts: hay podcasts que no conocía en las listas de los más '
              'escuchados, pero ya sigo todos los que caben.$pendientes'
          : 'Revisión mensual de podcasts: no hay ninguno nuevo en las listas de los más '
              'escuchados de inversión y de noticias de negocios (España y Estados Unidos).';
    }
    final motivos = rev.motivos.entries.toList()
      ..sort((a, b) => (b.value as num).compareTo(a.value as num));
    final demas = [for (final m in motivos) fraseDeMotivo(m.key, (m.value as num).toInt())];
    return 'Revisión mensual de podcasts: he mirado ${rev.mirados} que no conocía en las listas '
        'de los más escuchados (España y Estados Unidos). '
        '${rev.anadidos.isEmpty ? 'No empiezo a seguir ninguno.' : 'Empiezo a seguir ${rev.anadidos.length}: ${rev.anadidos.join(', ')}.'}'
        '${demas.isEmpty ? '' : ' Los demás: ${demas.join('; ')}.'}$pendientes';
  }

  /// Mide lo que hizo cada valor apuntado 5 y 20 sesiones después de que lo nombraran.
  void _seguir(List<Map<String, dynamic>> sucesos, Map<String, HistorialPodcast> hist,
      DateTime ahora, List<String> lecciones, List<String> leccionesDeVideo,
      Map<String, String> nombres) {
    final series = <String, Serie?>{};
    Serie? serie(String s) => series.putIfAbsent(s, () => al.leerReciente(s));
    for (final s in sucesos) {
      if (s['x'] == true || s['m20'] != null) continue;
      final simbolo = s['s'] as String;
      final m = mercadoDeSimbolo(simbolo);
      final valor = serie(simbolo), indice = serie(indiceDe(m));
      if (valor == null || indice == null || valor.velas.length < 30) continue;
      // ¿Esa sesión ya ha cerrado? (una vela con fecha posterior a hoy no cuenta)
      final hoy = fechaSesion(m, ahora);
      bool cerrada(DateTime sesion) => !sesion.isAfter(hoy) && velaCompletaEn(m, sesion, ahora);
      // Primera sesión con fecha igual o posterior a la de referencia
      final dia = DateTime.fromMillisecondsSinceEpoch((s['dia'] as num).toInt());
      final previa = _hasta(valor, DateTime(dia.year, dia.month, dia.day - 1));
      final i = previa + 1;
      if (i >= valor.velas.length || !cerrada(valor.velas[i].fecha)) continue;
      if (valor.velas[i].fecha.difference(dia).inDays > 6) {
        s['x'] = true; // dejó de cotizar o faltan datos: no se puede medir
        continue;
      }
      for (final k in const [5, 20]) {
        if (s['m$k'] != null) continue;
        final b = i + k;
        if (b >= valor.velas.length || !cerrada(valor.velas[b].fecha)) continue;
        final e = excesoSobreLoNormal(valor, indice, i, k);
        if (e == null) {
          s['x'] = true;
          break;
        }
        s['m$k'] = e;
        final id = s['p'] as String;
        // Los vídeos llevan su cuenta aparte: de ellos no hay archivo con el que comparar
        final video = esVideo(id);
        for (final clave in video
            ? [id, '_videos', '_videos_${m.name}']
            : [id, '_todos', '_${m.name}']) {
          (hist[clave] ??= HistorialPodcast()).aprender(k, e);
        }
        if (k == 20) {
          final dicho = DateTime.fromMillisecondsSinceEpoch((s['d'] as num).toInt());
          (video ? leccionesDeVideo : lecciones).add('${nombreDe(simbolo)}: «${nombres[id] ?? id}» lo nombró el '
              '${dicho.day}/${dicho.month}; 20 sesiones después ha hecho ${_porcentaje(e)} frente a '
              'su índice y a lo que venía haciendo.');
        }
      }
    }
  }

  /// Frase con lo medido desde que la app sigue los podcasts (o null si aún no hay casos).
  static String? fraseDeLoMedido(HistorialPodcast? h, {String de = 'los podcasts'}) {
    if (h == null || h.n5 == 0) return null;
    final a20 = h.n20 == 0
        ? 'A 20 sesiones todavía no hay ningún caso medido.'
        : 'A 20 sesiones (${h.n20} ${h.n20 == 1 ? 'caso' : 'casos'}): ${_porcentaje(h.media20)} de '
            'media, a favor el ${(h.favor20 * 100).round()} % de las veces.';
    return 'Desde que sigo $de: ${h.n5} ${h.n5 == 1 ? 'mención medida' : 'menciones medidas'} a 5 '
        'sesiones, con ${_porcentaje(h.media5)} de media frente al índice y a lo normal del valor '
        '(a favor el ${(h.favor5 * 100).round()} % de las veces). $a20';
  }
}

class _Leido {
  final LecturaPodcast? lectura;
  final String? error;
  const _Leido(this.lectura, this.error);
}

/// Estado de la revisión mensual de podcasts nuevos.
class _Revision {
  /// Cuándo empezó la última (ms); null si la app aún no ha hecho ninguna.
  int? ultima;

  /// Podcasts que faltan por mirar en la revisión en curso (null = no hay ninguna).
  List<Map<String, dynamic>>? cola;
  int mirados;
  List<String> anadidos;

  /// Por qué no se sigue a los que se han mirado en la revisión en curso (motivo -> cuántos).
  Map<String, dynamic> motivos;

  /// Fichas miradas y no seguidas (ficha -> cuándo), para no volver a leerlas cada mes.
  Map<String, dynamic> descartados;
  int reintento;
  String? error;

  /// Lo que salió de la última revisión terminada.
  String? resumen;
  _Revision(this.ultima, this.cola, this.mirados, this.anadidos, this.motivos, this.descartados,
      this.reintento, this.error, this.resumen);

  static _Revision de(Map<String, dynamic> j) {
    final r = ((j['revisionEnCurso'] as Map?) ?? const {}).cast<String, dynamic>();
    return _Revision(
      (j['revision'] as num?)?.toInt(),
      r['cola'] == null
          ? null
          : [for (final x in r['cola'] as List) (x as Map).cast<String, dynamic>()],
      ((r['mirados'] as num?) ?? 0).toInt(),
      [for (final x in (r['anadidos'] as List?) ?? const []) x as String],
      Map<String, dynamic>.from((r['motivos'] as Map?) ?? const {}),
      Map<String, dynamic>.from((j['descartados'] as Map?) ?? const {}),
      ((j['revisionReintento'] as num?) ?? 0).toInt(),
      j['revisionError'] as String?,
      j['revisionResumen'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        if (ultima != null) 'revision': ultima,
        if (cola != null)
          'revisionEnCurso': {
            'cola': cola,
            'mirados': mirados,
            'anadidos': anadidos,
            'motivos': motivos,
          },
        'descartados': descartados,
        if (reintento > 0) 'revisionReintento': reintento,
        if (error != null) 'revisionError': error,
        if (resumen != null) 'revisionResumen': resumen,
      };
}
