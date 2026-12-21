// Canales de YouTube: busca el identificador de cada canal a partir de su nombre de
// usuario (el enlace al canal de novedades que anuncia la propia página) y comprueba
// que ese canal de novedades se puede leer y cómo viene.
// Se lanza con "[investigacion] prueba=youtube". En claro solo salen identificadores,
// nombres de canal y recuentos (ni títulos ni descripciones de los vídeos).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _cabeceras = {
  'User-Agent': 'SimuladorIBEX/0.7 (Android; lector de podcasts)',
  'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8',
};

const candidatos = [
  // Los que nombró el usuario
  'nicocabrera', 'frandeolza', 'coachfonoticias',
  // Bolsa y economía en español
  'JoseLuisCava', 'PabloGilTrader', 'ArtedeInvertir', 'LocosdeWallStreet', 'NegociosTV',
  'ValueSchool', 'juanrallo', 'GiselaTurazzini', 'Bolsashoy', 'Estrategiasdeinversion',
  'Rankia', 'ElClubdeInversion', 'CapitalRadioB', 'expansioncom', 'elEconomistaes',
  'Bolsamania', 'Finect', 'XTBEspana', 'InvestingEspanol', 'intereconomia', 'BolsaGeneral',
  'JosefAjram', 'Renta4Banco', 'IGEspana', 'Bankinter', 'MarcVidal', 'Eurekers',
  'AlbertoIturralde', 'invertirenbolsa', 'TradingyBolsaParaTorpes', 'hablemosdebolsa',
  'InvirtiendoenCalidad', 'AdrianGodas', 'CincoDias', 'elpais', 'bloombergenespanol',
  'EuropaPress', 'SerenityMarkets', 'JavierAlfayate', 'DavidGalan', 'UriVyce', 'gurusblog',
  // En inglés
  'CNBCtelevision', 'YahooFinance', 'markets', 'TheMotleyFool', 'MeetKevin',
  'JosephCarlsonShow', 'FinancialEducation', 'EverythingMoney', 'TomNashTV',
  'TheCompoundNews', 'InvestorsBusinessDaily', 'SchwabNetwork', 'CNBC', 'FoxBusiness',
  'barrons', 'MorningstarInc', 'TickerSymbolYOU', 'felixfriends', 'ChartGuys', 'WSJ',
  'BloombergTechnology', 'PatrickBoyleOnFinance', 'NewMoneyYouTube', 'InTheMoneyAdam',
];

String? _uno(RegExp r, String texto) => r.firstMatch(texto)?.group(1);

void main() {
  test('canales de YouTube', () async {
    final c = http.Client();
    final canonico =
        RegExp(r'<link rel="canonical" href="https://www\.youtube\.com/channel/(UC[\w-]{22})"');
    final rss = RegExp(r'feeds/videos\.xml\?channel_id=(UC[\w-]{22})');
    final externo = RegExp(r'"externalId":"(UC[\w-]{22})"');
    final nombre = RegExp(r'<meta property="og:title" content="([^"]*)"');
    final suscriptores = RegExp(r'"subscriberCountText":\{"accessibility":\{"accessibilityData":\{"label":"([^"]*)"');
    final suscriptores2 = RegExp(r'"metadataParts":\[\{"text":\{"content":"([^"]*suscriptores|[^"]*subscribers)"');
    var bien = 0;
    for (final h in candidatos) {
      String linea;
      try {
        final r = await c
            .get(Uri.parse('https://www.youtube.com/@$h'), headers: _cabeceras)
            .timeout(const Duration(seconds: 20));
        final t = utf8.decode(r.bodyBytes, allowMalformed: true);
        final id = _uno(canonico, t) ?? _uno(rss, t) ?? _uno(externo, t);
        final consentimiento = t.contains('consent.youtube.com');
        linea = '@$h → ${r.statusCode} · ${t.length} car. · id ${id ?? '—'} · '
            '«${_uno(nombre, t) ?? '—'}» · ${_uno(suscriptores, t) ?? _uno(suscriptores2, t) ?? '?'}'
            '${consentimiento ? ' · PIDE CONSENTIMIENTO' : ''}';
        if (id != null) {
          final f = await c
              .get(Uri.parse('https://www.youtube.com/feeds/videos.xml?channel_id=$id'),
                  headers: _cabeceras)
              .timeout(const Duration(seconds: 20));
          final x = utf8.decode(f.bodyBytes, allowMalformed: true);
          final entradas = '<entry>'.allMatches(x).length;
          final fechas = [
            for (final m in RegExp(r'<published>([^<]*)</published>').allMatches(x)) m.group(1)!
          ];
          linea += '\n      novedades ${f.statusCode} · ${f.bodyBytes.length} bytes · $entradas vídeos · '
              'del ${fechas.length > 1 ? fechas.last.substring(0, 10) : '—'} al '
              '${fechas.length > 1 ? fechas[1].substring(0, 10) : '—'} · descripciones '
              '${'<media:description>'.allMatches(x).length} · etag ${f.headers['etag'] != null} · '
              'modificado ${f.headers['last-modified'] != null} · ${f.headers['content-type']}';
          if (f.statusCode == 200 && entradas > 0) bien++;
        }
      } catch (e) {
        linea = '@$h → ERROR ${e.runtimeType}';
      }
      print(linea);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    c.close();
    print('CANALES CON NOVEDADES LEGIBLES: $bien de ${candidatos.length}');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
