/// Prensa económica y comunicados oficiales que lee el vigilante de noticias
/// (canales RSS/Atom públicos). Cada fuente es independiente: si una falla o
/// tarda, las demás se leen igual.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

class Fuente {
  final String id, nombre, url;
  final String idioma; // 'es' o 'en'
  /// Cada cuántos ciclos se lee (1 = en todos).
  final int cada;
  /// Comunicados oficiales de las empresas (CNMV): máxima fiabilidad.
  final bool oficial;
  const Fuente(this.id, this.nombre, this.url,
      {this.idioma = 'es', this.cada = 1, this.oficial = false});
}

class Titular {
  final String titulo, resumen, enlace, fuente, idioma;
  final DateTime? fecha;
  final bool oficial;
  const Titular(this.titulo, this.resumen, this.enlace, this.fuente, this.idioma, this.fecha,
      {this.oficial = false});

  Map<String, dynamic> toJson() => {
        't': titulo,
        if (resumen.isNotEmpty) 'r': resumen,
        'e': enlace,
        'f': fuente,
        'i': idioma,
        'd': fecha?.millisecondsSinceEpoch,
        if (oficial) 'o': true,
      };

  static Titular fromJson(Map<String, dynamic> j) => Titular(
        j['t'] as String? ?? '',
        j['r'] as String? ?? '',
        j['e'] as String? ?? '',
        j['f'] as String? ?? '',
        j['i'] as String? ?? 'es',
        j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['d'] as num).toInt()),
        oficial: j['o'] == true,
      );
}

String _gn(String consulta, {bool ingles = false}) =>
    'https://news.google.com/rss/search?q=${Uri.encodeQueryComponent(consulta)}'
    '${ingles ? '&hl=en-US&gl=US&ceid=US:en' : '&hl=es&gl=ES&ceid=ES:es'}';

/// Fuentes que se leen de forma continua.
final List<Fuente> fuentes = [
  // --- Comunicados oficiales de las cotizadas españolas
  const Fuente('cnmv_ip', 'CNMV · Información privilegiada',
      'https://www.cnmv.es/portal/informacion-privilegiada/RSS.asmx/GetNoticiasCNMV',
      oficial: true),
  const Fuente('cnmv_oir', 'CNMV · Otra información relevante',
      'https://www.cnmv.es/portal/Otra-Informacion-Relevante/RSS.asmx/GetNoticiasCNMV',
      oficial: true),
  // --- Prensa económica española
  const Fuente('exp_mercados', 'Expansión · Mercados',
      'https://e00-expansion.uecdn.es/rss/mercados.xml'),
  const Fuente('exp_empresas', 'Expansión · Empresas',
      'https://e00-expansion.uecdn.es/rss/empresas.xml'),
  const Fuente('exp_economia', 'Expansión · Economía',
      'https://e00-expansion.uecdn.es/rss/economia.xml', cada: 2),
  const Fuente('cincodias', 'Cinco Días',
      'https://feeds.elpais.com/mrss-s/pages/ep/site/cincodias.elpais.com/portada'),
  const Fuente('eleconomista_mercados', 'elEconomista · Mercados',
      'https://www.eleconomista.es/rss/rss-mercados.php'),
  const Fuente('eleconomista_empresas', 'elEconomista · Empresas',
      'https://www.eleconomista.es/rss/rss-empresas.php'),
  const Fuente('europapress', 'Europa Press · Economía',
      'https://www.europapress.es/rss/rss.aspx?ch=00136'),
  const Fuente('intereconomia', 'Intereconomía', 'https://intereconomia.com/feed/'),
  const Fuente('elconfidencial_mercados', 'El Confidencial · Mercados',
      'https://rss.elconfidencial.com/mercados/'),
  const Fuente('elconfidencial_empresas', 'El Confidencial · Empresas',
      'https://rss.elconfidencial.com/empresas/', cada: 2),
  const Fuente('lavanguardia', 'La Vanguardia · Economía',
      'https://www.lavanguardia.com/rss/economia.xml', cada: 2),
  const Fuente('elmundo', 'El Mundo · Economía',
      'https://e00-elmundo.uecdn.es/elmundo/rss/economia.xml', cada: 2),
  Fuente('gn_bolsa_es', 'Google Noticias · Bolsa española',
      _gn('(bolsa OR IBEX OR acciones OR cotizada OR CNMV) when:1d')),
  Fuente('gn_hechos_es', 'Google Noticias · Contratos, OPAs y resultados',
      _gn('(adjudica OR adjudicación OR OPA OR "precio objetivo" OR "se dispara" OR "se desploma") '
          '(bolsa OR acciones OR cotizada) when:1d')),
  // --- Prensa internacional
  const Fuente('nyt_business', 'New York Times · Business',
      'https://rss.nytimes.com/services/xml/rss/nyt/Business.xml', idioma: 'en', cada: 2),
  const Fuente('nyt_economy', 'New York Times · Economy',
      'https://rss.nytimes.com/services/xml/rss/nyt/Economy.xml', idioma: 'en', cada: 3),
  const Fuente('cnbc_top', 'CNBC · Top News',
      'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=100003114',
      idioma: 'en'),
  const Fuente('cnbc_markets', 'CNBC · Markets',
      'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=20910258',
      idioma: 'en'),
  const Fuente('cnbc_tech', 'CNBC · Technology',
      'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=19854910',
      idioma: 'en', cada: 2),
  const Fuente('marketwatch', 'MarketWatch',
      'https://feeds.content.dowjones.io/public/rss/mw_topstories', idioma: 'en'),
  const Fuente('marketwatch_pulse', 'MarketWatch · Market Pulse',
      'https://feeds.content.dowjones.io/public/rss/mw_marketpulse', idioma: 'en'),
  const Fuente('wsj_markets', 'Wall Street Journal · Markets',
      'https://feeds.content.dowjones.io/public/rss/RSSMarketsMain', idioma: 'en', cada: 2),
  const Fuente('bbc_business', 'BBC · Business',
      'https://feeds.bbci.co.uk/news/business/rss.xml', idioma: 'en', cada: 2),
  const Fuente('guardian_business', 'The Guardian · Business',
      'https://www.theguardian.com/uk/business/rss', idioma: 'en', cada: 3),
  const Fuente('yahoo_finance', 'Yahoo Finance', 'https://finance.yahoo.com/news/rssindex',
      idioma: 'en'),
  Fuente('gn_nasdaq', 'Google News · Nasdaq',
      _gn('(Nasdaq OR "tech stocks" OR earnings OR shares) when:1d', ingles: true),
      idioma: 'en', cada: 2),
];

const _cabeceras = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
  'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
  'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8',
};

/// Lee una fuente. Lanza una excepción si no responde o no se entiende.
Future<List<Titular>> leerFuente(Fuente f, {http.Client? cliente, int maximo = 60}) async {
  final get = cliente == null ? http.get : cliente.get;
  final r = await get(Uri.parse(f.url), headers: _cabeceras)
      .timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('respondió ${r.statusCode}');
  return interpretarCanal(descodificar(r.bodyBytes), f, maximo: maximo);
}

/// Texto de la respuesta respetando la codificación que declara el XML.
String descodificar(List<int> bytes) {
  final cabecera = latin1.decode(bytes.take(200).toList()).toLowerCase();
  if (cabecera.contains('iso-8859') || cabecera.contains('windows-1252')) {
    return latin1.decode(bytes);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// Entiende RSS 2.0 y Atom.
List<Titular> interpretarCanal(String texto, Fuente f, {int maximo = 60}) {
  final doc = XmlDocument.parse(texto);
  final lista = <Titular>[];

  // Primer hijo con ese nombre que tenga texto (o, si no, su atributo href)
  String hijo(XmlElement e, String nombre) {
    var href = '';
    for (final h in e.childElements) {
      if (h.name.local != nombre) continue;
      final t = h.innerText.trim();
      if (t.isNotEmpty) return t;
      if (href.isEmpty) href = h.getAttribute('href') ?? '';
    }
    return href;
  }

  final items = doc.descendantElements.where((e) => e.name.local == 'item').toList();
  if (items.isNotEmpty) {
    for (final item in items.take(maximo)) {
      var titulo = limpiarTexto(hijo(item, 'title'));
      final origen = limpiarTexto(hijo(item, 'source'));
      // Google Noticias añade " - Medio" al final del titular
      if (origen.isNotEmpty && titulo.endsWith(' - $origen')) {
        titulo = titulo.substring(0, titulo.length - origen.length - 3);
      }
      if (titulo.isEmpty) continue;
      var resumen = limpiarTexto(hijo(item, 'description'));
      if (resumen.length > 400) resumen = '${resumen.substring(0, 400)}…';
      // En Google Noticias el resumen repite el titular
      if (f.url.contains('news.google.com')) resumen = '';
      final fecha = fechaCanal(hijo(item, 'pubDate')) ?? fechaCanal(hijo(item, 'date'));
      lista.add(Titular(
          titulo,
          resumen,
          hijo(item, 'link'),
          origen.isNotEmpty && f.url.contains('news.google.com') ? origen : f.nombre,
          f.idioma,
          fecha,
          oficial: f.oficial));
    }
    return lista;
  }

  for (final e in doc.descendantElements.where((e) => e.name.local == 'entry').take(maximo)) {
    final titulo = limpiarTexto(hijo(e, 'title'));
    if (titulo.isEmpty) continue;
    var enlace = '';
    for (final h in e.childElements) {
      if (h.name.local == 'link') {
        enlace = h.getAttribute('href') ?? h.innerText.trim();
        if ((h.getAttribute('rel') ?? 'alternate') == 'alternate') break;
      }
    }
    var resumen = limpiarTexto(hijo(e, 'summary'));
    if (resumen.length > 400) resumen = '${resumen.substring(0, 400)}…';
    final fecha = fechaCanal(hijo(e, 'published')) ?? fechaCanal(hijo(e, 'updated'));
    lista.add(Titular(titulo, resumen, enlace, f.nombre, f.idioma, fecha, oficial: f.oficial));
  }
  return lista;
}

const _entidades = {
  '&nbsp;': ' ', '&amp;': '&', '&quot;': '"', '&apos;': "'", '&#39;': "'", '&lt;': '<',
  '&gt;': '>', '&laquo;': '«', '&raquo;': '»', '&euro;': '€', '&aacute;': 'á',
  '&eacute;': 'é', '&iacute;': 'í', '&oacute;': 'ó', '&uacute;': 'ú', '&ntilde;': 'ñ',
  '&Aacute;': 'Á', '&Eacute;': 'É', '&Iacute;': 'Í', '&Oacute;': 'Ó', '&Uacute;': 'Ú',
  '&Ntilde;': 'Ñ', '&uuml;': 'ü', '&iquest;': '¿', '&iexcl;': '¡', '&rsquo;': '’',
  '&lsquo;': '‘', '&ldquo;': '“', '&rdquo;': '”', '&ndash;': '–', '&mdash;': '—',
  '&hellip;': '…',
};

/// Quita etiquetas HTML y entidades de un texto de un canal.
String limpiarTexto(String s) {
  var t = s.replaceAll(RegExp(r'<[^>]*>'), ' ');
  _entidades.forEach((k, v) => t = t.replaceAll(k, v));
  t = t.replaceAllMapped(RegExp(r'&#(\d{2,5});'), (m) {
    final c = int.tryParse(m.group(1)!);
    return c == null ? ' ' : String.fromCharCode(c);
  });
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _meses = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8,
  'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  'ene': 1, 'abr': 4, 'ago': 8, 'dic': 12,
};

const _husos = {
  'gmt': 0, 'ut': 0, 'utc': 0, 'z': 0, 'est': -300, 'edt': -240, 'cst': -360, 'cdt': -300,
  'pst': -480, 'pdt': -420, 'cet': 60, 'cest': 120, 'bst': 60,
};

/// Fecha de un canal: "Tue, 15 Dec 2026 07:10:00 +0100" o "2026-12-15T07:10:00Z".
/// Devuelve la hora local del teléfono.
DateTime? fechaCanal(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  final iso = DateTime.tryParse(t);
  if (iso != null) return iso.toLocal();
  final m = RegExp(r'(\d{1,2})\s+([A-Za-zñ]{3})[a-z]*\.?\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Za-z]{1,4})?')
      .firstMatch(t);
  if (m == null) return null;
  final mes = _meses[m.group(2)!.toLowerCase()];
  if (mes == null) return null;
  var minutos = 0;
  final huso = m.group(7);
  if (huso != null) {
    if (huso.startsWith('+') || huso.startsWith('-')) {
      final signo = huso.startsWith('-') ? -1 : 1;
      minutos = signo * (int.parse(huso.substring(1, 3)) * 60 + int.parse(huso.substring(3, 5)));
    } else {
      minutos = _husos[huso.toLowerCase()] ?? 0;
    }
  }
  final utc = DateTime.utc(int.parse(m.group(3)!), mes, int.parse(m.group(1)!),
          int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'))
      .subtract(Duration(minutes: minutos));
  return utc.toLocal();
}
