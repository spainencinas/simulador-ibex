// Canales de YouTube: busca el identificador de cada canal a partir de su nombre de
// usuario (el enlace al canal de novedades que anuncia la propia página) y comprueba
// que ese canal de novedades se puede leer, cómo viene y cuántas veces falla.
// Se lanza con "[investigacion] prueba=youtube". En claro solo salen identificadores,
// nombres de canal y recuentos (ni títulos ni descripciones de los vídeos).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _cabeceras = {
  'User-Agent': 'SimuladorIBEX/0.7 (Android; lector de podcasts)',
  'Accept-Language': 'es-ES,es;q=0.9,en;q=0.8',
};

/// Identificadores ya localizados (primera pasada de esta prueba).
const conocidos = <String, String>{
  'UCp8G_hybt1jWTQxisyTpnwg': 'Nico Cabrera',
  'UCO0nEAVR_bhq8pw7riKy6Ag': 'Fran De Olza (@frandeolza)',
  'UC4FnNaxdHVCBvwUDihVNylw': 'Fran De Olza (@coachfonoticias)',
  'UCPQ2dheMajZPnIleYZHzblg': 'Pablo Gil Trader',
  'UC-yJ1V3fN75A4dlR6dgRgEg': 'Arte de invertir',
  'UCCVIYA5kpLvEToE8Gj8Fszw': 'Locos de Wall Street',
  'UCwd8Byi93KbnsYmCcKLExvQ': 'Negocios TV',
  'UCpLie5obXFdf8T0NG-IRHsA': 'Value School',
  'UCBLCvUUCiSqBCEc-TqZ9rGw': 'Juan Ramón Rallo',
  'UCC0fs2Wo-OIZfJmo7ZbGc8g': 'Estrategias de inversión',
  'UC71VTsUKOsh6QEGnzaa2KuQ': 'Rankia',
  'UCtWEGc5ws4HvMvCW-hVY-Gw': 'El Club de Inversión',
  'UCmU9b04Ym19_OvsSdt7rRYg': 'Capital Radio',
  'UCYZ6TjhJKgyy8EyL7ltuKAQ': 'elEconomista',
  'UCzKnSeOq30zVvgosDFlne5g': 'Finect',
  'UCYVcbrBO73LlcMc4n2YaUCg': 'BolsaGeneral',
  'UC1e9EU8l1by6nwFCz4R3psQ': 'Josef Ajram',
  'UCuwtIT8yKNqp7lrnqpnWReg': 'IG España',
  'UC2H1ZIa12SL7VJkeYwnZ0fQ': 'bankinter',
  'UCoa8xt6HfwpMMazMeRJC6jg': 'Eurekers',
  'UCeKAeVBFFGkqVDgdR9yAjXQ': 'Invertirenbolsa',
  'UCNdMTwq3mM-raqr6jDsdXJw': 'Invirtiendo en Calidad',
  'UCxy_2pzDLYcQHMCWlMwGOXg': 'CincoDías',
  'UClQoK0yDVd6YQLUdHL5UBKA': 'Javier Alfayate',
  'UCDM4gHuLmONC_NtESLi_V1g': 'Uri Vyce',
  'UCHUGxiXN_S6hwgAf7S7ejhw': 'Gurusblog',
  'UCPriqlF3Aj3a47VH5fD5DFg': 'BolsamaniaTV',
  'UC-euAkuF-fOPF-lqiDamrsw': 'Renta4',
  'UCWcFkWDnl9z8CRTuNWWlipw': 'Bolsas hoy (Esteban Pérez)',
  'UCrp_UI8XtuYfpiqluWLD7Lw': 'CNBC Television',
  'UCEAZeUIeJs0IjQiqTCdVSIg': 'Yahoo Finance',
  'UCIALMKvObZNtJ6AmdCLP7Lg': 'Bloomberg Television',
  'UCUvvj5lwue7PspotMDjk5UA': 'Meet Kevin',
  'UCbta0n8i6Rljh0obO7HzG9A': 'Joseph Carlson',
  'UCnMn36GT_H0X-w5_ckLtlgQ': 'Financial Education',
  'UChBVf9YnourrEDTsbbwJPRA': 'Everything Money',
  'UCJwKCyEIFHwUOPQQ-4kC1Zw': 'Tom Nash',
  'UCBRpqrzuuqE8TZcWw75JSdw': 'The Compound',
  'UC5fZv7bPcF5j2RsfO-9OiLA': 'Investor\'s Business Daily',
  'UCqoSrYgusd8ZddtMoWhjHYA': 'Schwab Network',
  'UCvJJ_dzjViJCoLf5uKUTwoA': 'CNBC',
  'UCOfQuCs1g5_wjr3GPKKYSoA': 'Barron\'s',
  'UC7kCeZ53sli_9XwuQeFxLqw': 'Ticker Symbol: YOU',
  'UCH4x3bCmrtFVdZbRfXbSHuQ': 'Felix & Friends',
  'UCnqZ2hx679DqRi6khRUNw2g': 'TheChartGuys',
  'UCK7tptUDHh-RYDsdxO1-5QQ': 'The Wall Street Journal',
  'UCvSXMi2LebwJEM1s4bz5IBA': 'New Money',
  'UCfMiRVQJuTj3NpZZP1tKShQ': 'InTheMoney',
};

/// Nombres de usuario que faltan por localizar o por comprobar.
const candidatos = [
  // En español
  'JoseLuisCavatv', 'epinversor', 'Renta4BancoESP', 'Renta4Television', 'bolsamaniatv',
  'AlbertoGarciaSesma', 'AlejandroEstebaranz', 'VisualEconomik', 'dlacalle', 'inversionracional',
  'XTBes', 'investingcom', 'Expansion', 'expansion_com', 'IntereconomiaTV', 'intereconomiacom',
  'momentumfinanciero', 'JoseAntonioMadrigal', 'tradingpro', 'EnbolsaNet', 'ganarenbolsa',
  'hectorchamizo', 'gestionpatrimonial', 'LaBolsaHoy', 'BolsayMercados', 'BMEBolsasyMercados',
  'CNMV_MEDIOS', 'funcas', 'bancodeespana', 'eleconomistaTV', 'CapitalRadio', 'RadioIntereconomia',
  'InvertirenBolsaSinSecretos', 'elclubdeinversion', 'DividendStreet', 'MasDividendos',
  'InvestingcomEspanol', 'SelfBankTV', 'singularbank', 'Cobas_AM', 'azvalor', 'magallanesvalue',
  // En inglés
  'MotleyFool', 'technology', 'PBoyle', 'morningstar', 'Benzinga', 'TheStreet', 'MarketWatch',
  'FinancialTimes', 'ZacksInvestmentResearch', 'tastylive', 'amitinvesting', 'StockMoe',
  'DailyStockPick', 'CouchInvestor', 'TheInvestorChannel', 'StocktwitsTV', 'Stocktwits',
  'NYSE', 'Nasdaq', 'RealVisionFinance', 'unusual_whales', 'JerryRomineStocks',
  'TheDavidLinReport', 'BloombergPodcasts', 'bloombergoriginals', 'Reuters', 'ChrisCameraStocks',
  'AndreiJikh', 'ClearValueTax', 'MarketGauge', 'StockCharts', 'TradingView', 'DividendBull',
  'ParkevTatevosianCFA', 'TheLongInvestor', 'InvestwithHenry', 'NanalyzeYoutube', 'DanIvesTech',
];

String? _uno(RegExp r, String texto) => r.firstMatch(texto)?.group(1);

class _Canal {
  final String id, nombre;
  final estados = <int>[];
  String detalle = '';
  bool leido = false;
  _Canal(this.id, this.nombre);
}

String _detalleDe(String x, http.Response f) {
  final entradas = '<entry>'.allMatches(x).length;
  final fechas = [
    for (final m in RegExp(r'<published>([^<]*)</published>').allMatches(x)) m.group(1)!
  ];
  final cortos = '/shorts/'.allMatches(x).length;
  final largos = [
    for (final m in RegExp(r'<media:description>([^<]*)</media:description>').allMatches(x))
      m.group(1)!.length
  ]..sort();
  final titulo = RegExp(r'<title>([^<]*)</title>').firstMatch(x)?.group(1) ?? '—';
  return '${f.bodyBytes.length} bytes · «$titulo» · $entradas vídeos ($cortos cortos) · '
      'del ${fechas.length > 1 ? fechas.last.substring(0, 10) : '—'} al '
      '${fechas.length > 1 ? fechas[1].substring(0, 10) : '—'} · descripción mediana '
      '${largos.isEmpty ? 0 : largos[largos.length ~/ 2]} car. · etag ${f.headers['etag'] != null} · '
      'caché «${f.headers['cache-control'] ?? '—'}»';
}

void main() {
  test('canales de YouTube', () async {
    final c = http.Client();
    final canonico =
        RegExp(r'<link rel="canonical" href="https://www\.youtube\.com/channel/(UC[\w-]{22})"');
    final rss = RegExp(r'feeds/videos\.xml\?channel_id=(UC[\w-]{22})');
    final externo = RegExp(r'"externalId":"(UC[\w-]{22})"');
    final nombre = RegExp(r'<meta property="og:title" content="([^"]*)"');
    final descripcion = RegExp(r'<meta property="og:description" content="([^"]*)"');
    final cifras = RegExp(
        r'"content":"([^"]{1,40}(?:suscriptores|subscribers|suscriptor|vídeos|videos|vídeo))"');
    final canales = <_Canal>[for (final e in conocidos.entries) _Canal(e.key, e.value)];

    // 1) Nombres de usuario que faltaban
    print('--- NOMBRES DE USUARIO');
    for (final h in candidatos) {
      String linea;
      try {
        final r = await c
            .get(Uri.parse('https://www.youtube.com/@$h'), headers: _cabeceras)
            .timeout(const Duration(seconds: 20));
        final t = utf8.decode(r.bodyBytes, allowMalformed: true);
        final id = _uno(canonico, t) ?? _uno(rss, t) ?? _uno(externo, t);
        final d = (_uno(descripcion, t) ?? '').toLowerCase();
        final pistas = [
          for (final p in const [
            'bolsa', 'invers', 'trading', 'mercado', 'econom', 'stock', 'invest', 'market',
            'cripto', 'crypto', 'bitcoin', 'telegram', 'whatsapp', 't.me'
          ])
            if (d.contains(p)) p
        ];
        final datos = <String>{for (final m in cifras.allMatches(t)) m.group(1)!}.take(3).join(' · ');
        linea = '@$h → ${r.statusCode} · id ${id ?? '—'} · «${_uno(nombre, t) ?? '—'}» · '
            '${datos.isEmpty ? '?' : datos} · pistas: ${pistas.join(',')}'
            '${t.contains('consent.youtube.com') ? ' · PIDE CONSENTIMIENTO' : ''}';
        if (id != null && !conocidos.containsKey(id)) {
          canales.add(_Canal(id, '${_uno(nombre, t) ?? h} (@$h)'));
        }
      } catch (e) {
        linea = '@$h → ERROR ${e.runtimeType}';
      }
      print(linea);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    // 2) Canal de novedades de cada uno, en varias pasadas: ¿falla al azar o siempre
    //    en los mismos?
    print('--- NOVEDADES (${canales.length} canales)');
    const esperas = [0, 20, 40, 60, 90];
    for (var pasada = 0; pasada < esperas.length; pasada++) {
      final faltan = canales.where((k) => !k.leido).toList();
      if (faltan.isEmpty) break;
      await Future<void>.delayed(Duration(seconds: esperas[pasada]));
      var bien = 0;
      String? aviso;
      for (final k in faltan) {
        try {
          final f = await c
              .get(Uri.parse('https://www.youtube.com/feeds/videos.xml?channel_id=${k.id}'),
                  headers: _cabeceras)
              .timeout(const Duration(seconds: 20));
          k.estados.add(f.statusCode);
          if (f.statusCode == 200) {
            k.leido = true;
            bien++;
            k.detalle = _detalleDe(utf8.decode(f.bodyBytes, allowMalformed: true), f);
          } else {
            aviso ??= 'reintento «${f.headers['retry-after'] ?? '—'}» · servidor '
                '«${f.headers['server'] ?? '—'}» · ${f.headers['content-type']}';
          }
        } catch (e) {
          k.estados.add(-1);
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      print('pasada ${pasada + 1}: leídos $bien de ${faltan.length}'
          '${aviso == null ? '' : ' · en los fallos: $aviso'}');
    }
    for (final k in canales) {
      print('${k.id} · ${k.nombre} · ${k.estados.join(',')}${k.leido ? ' · ${k.detalle}' : ''}');
    }
    final leidos = canales.where((k) => k.leido).length;
    print('CANALES CON NOVEDADES LEGIBLES: $leidos de ${canales.length}');

    // 3) La otra dirección de las mismas novedades (lista de subidas del canal): ¿falla menos?
    print('--- POR LISTA DE SUBIDAS');
    var porLista = 0, probados = 0;
    for (final k in canales.take(24)) {
      for (final prefijo in const ['UU', 'UULF']) {
        try {
          final f = await c
              .get(
                  Uri.parse('https://www.youtube.com/feeds/videos.xml?playlist_id='
                      '$prefijo${k.id.substring(2)}'),
                  headers: _cabeceras)
              .timeout(const Duration(seconds: 20));
          final x = utf8.decode(f.bodyBytes, allowMalformed: true);
          if (prefijo == 'UU') {
            probados++;
            if (f.statusCode == 200) porLista++;
          }
          print('${k.nombre} · $prefijo → ${f.statusCode} · ${'<entry>'.allMatches(x).length} vídeos · '
              '${'/shorts/'.allMatches(x).length} cortos');
        } catch (e) {
          print('${k.nombre} · $prefijo → ERROR ${e.runtimeType}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
    print('POR LISTA DE SUBIDAS: $porLista de $probados');
    c.close();
  }, timeout: const Timeout(Duration(minutes: 25)));
}
