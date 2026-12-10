/// Noticias financieras por empresa (Google Noticias) y su tono.
library;

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

class Noticia {
  final String titulo, enlace, fuente;
  final DateTime? fecha;
  final int tono; // +1 positiva, 0 neutra, -1 negativa
  Noticia(this.titulo, this.enlace, this.fuente, this.fecha, this.tono);

  Map<String, dynamic> toJson() => {
        't': titulo,
        'e': enlace,
        'f': fuente,
        'd': fecha?.millisecondsSinceEpoch,
        'n': tono,
      };
  static Noticia fromJson(Map<String, dynamic> j) => Noticia(
        j['t'] as String,
        j['e'] as String,
        j['f'] as String,
        j['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['d'] as num).toInt()),
        (j['n'] as num).toInt(),
      );
}

class ResumenNoticias {
  final List<Noticia> noticias;
  ResumenNoticias(this.noticias);

  /// Media del tono de las noticias de los últimos 7 días (-1 a 1)
  double get tono {
    final recientes = noticias.where((n) =>
        n.fecha == null || DateTime.now().difference(n.fecha!).inDays <= 7);
    if (recientes.isEmpty) return 0;
    return recientes.map((n) => n.tono).reduce((a, b) => a + b) / recientes.length;
  }

  bool get positivas => noticias.length >= 3 && tono >= 0.25;
  bool get negativas => noticias.isNotEmpty && tono <= -0.2;
}

const _positivas = [
  'sube', 'suben', 'subida', 'dispara', 'disparan', 'récord', 'record', 'beneficio',
  'beneficios', 'gana', 'ganan', 'mejora', 'mejoran', 'eleva', 'elevan', 'crece',
  'crecen', 'crecimiento', 'aumenta', 'alza', 'alcista', 'repunta', 'rebota',
  'comprar', 'sobreponderar', 'recomprar', 'recompra', 'dividendo extraordinario',
  'supera', 'superan', 'adjudica', 'contrato', 'acuerdo', 'adquiere', 'máximos',
  'revaloriza', 'optimismo', 'impulsa', 'lidera', 'potencial',
];

const _negativas = [
  'cae', 'caen', 'caída', 'desploma', 'desploman', 'hunde', 'hunden', 'pérdida',
  'pérdidas', 'pierde', 'pierden', 'recorta', 'recortan', 'rebaja', 'rebajan',
  'baja', 'bajista', 'multa', 'sanción', 'investigación', 'demanda', 'litigio',
  'despidos', 'ere', 'deuda', 'advierte', 'alerta', 'infraponderar', 'vender',
  'mínimos', 'desplome', 'crisis', 'quiebra', 'concurso', 'decepciona', 'peor',
  'riesgo', 'retrasa', 'suspende', 'dimite', 'opa hostil', 'ampliación de capital',
];

const _positivasEn = [
  'surge', 'surges', 'soar', 'soars', 'jump', 'jumps', 'rally', 'rallies', 'beat',
  'beats', 'record', 'upgrade', 'upgraded', 'upgrades', 'raises', 'raised', 'growth',
  'strong', 'profit', 'gain', 'gains', 'outperform', 'bullish', 'partnership', 'deal',
  'wins', 'approval', 'approved', 'expands', 'boost', 'boosts', 'buyback', 'top pick',
  'all-time high', 'higher', 'climbs', 'rises', 'tops estimates',
];

const _negativasEn = [
  'fall', 'falls', 'drop', 'drops', 'plunge', 'plunges', 'slump', 'slumps', 'tumble',
  'tumbles', 'miss', 'misses', 'downgrade', 'downgraded', 'cut', 'cuts', 'loss',
  'losses', 'lawsuit', 'sued', 'probe', 'investigation', 'fined', 'recall', 'layoffs',
  'weak', 'warning', 'warns', 'underperform', 'bearish', 'decline', 'declines',
  'sinks', 'crash', 'antitrust', 'ban', 'lower', 'slides', 'selloff', 'sell-off',
  'bubble', 'fraud', 'delay', 'delays',
];

int tonoDe(String texto, {bool ingles = false}) {
  final t = ' ${texto.toLowerCase()} ';
  int p = 0, n = 0;
  bool contiene(String palabra) =>
      RegExp('(^|[^a-záéíóúñü])${RegExp.escape(palabra)}([^a-záéíóúñü]|\$)')
          .hasMatch(t);
  for (final w in ingles ? _positivasEn : _positivas) {
    if (contiene(w)) p++;
  }
  for (final w in ingles ? _negativasEn : _negativas) {
    if (contiene(w)) n++;
  }
  if (p > n) return 1;
  if (n > p) return -1;
  return 0;
}

/// Noticias de los últimos días. Para empresas de EE. UU. ([ingles]) busca en
/// la prensa financiera en inglés, que es donde salen antes.
Future<ResumenNoticias> buscarNoticias(String empresa, {bool ingles = false}) async {
  final consulta = Uri.encodeQueryComponent(
      ingles ? '$empresa stock when:7d' : '$empresa bolsa OR acciones when:14d');
  final url = Uri.parse(ingles
      ? 'https://news.google.com/rss/search?q=$consulta&hl=en-US&gl=US&ceid=US:en'
      : 'https://news.google.com/rss/search?q=$consulta&hl=es&gl=ES&ceid=ES:es');
  final r = await http.get(url, headers: {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14) Chrome/124.0 Mobile',
  }).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) return ResumenNoticias([]);

  final doc = XmlDocument.parse(r.body);
  final lista = <Noticia>[];
  for (final item in doc.findAllElements('item').take(15)) {
    String txt(String tag) {
      final e = item.findElements(tag);
      return e.isEmpty ? '' : e.first.innerText.trim();
    }

    var titulo = txt('title');
    final fuente = txt('source');
    if (fuente.isNotEmpty && titulo.endsWith(' - $fuente')) {
      titulo = titulo.substring(0, titulo.length - fuente.length - 3);
    }
    lista.add(Noticia(titulo, txt('link'), fuente, _fechaRss(txt('pubDate')),
        tonoDe(titulo, ingles: ingles)));
  }
  return ResumenNoticias(lista);
}

DateTime? _fechaRss(String s) {
  // Formato: "Thu, 10 Dec 2026 08:15:00 GMT"
  const meses = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
    'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };
  final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(s);
  if (m == null) return null;
  final mes = meses[m.group(2)];
  if (mes == null) return null;
  return DateTime.utc(int.parse(m.group(3)!), mes, int.parse(m.group(1)!),
          int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6)!))
      .toLocal();
}
