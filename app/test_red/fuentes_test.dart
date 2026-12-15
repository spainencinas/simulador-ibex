// Comprueba desde GitHub qué fuentes de noticias responden y cómo vienen.
// (Desde el móvil pueden responder otras: algunas webs bloquean a los
// servidores.) Se lanza con "[investigacion] prueba=fuentes".
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:simulador_ibex/noticias/fuentes.dart';

String _gn(String consulta, {bool ingles = false}) =>
    'https://news.google.com/rss/search?q=${Uri.encodeQueryComponent(consulta)}'
    '${ingles ? '&hl=en-US&gl=US&ceid=US:en' : '&hl=es&gl=ES&ceid=ES:es'}';

void main() {
  test('fuentes de noticias', () async {
    final candidatas = <Fuente>[
      ...fuentes,
      const Fuente('exp_portada', 'Expansión · Portada', 'https://e00-expansion.uecdn.es/rss/portada.xml'),
      const Fuente('cincodias_mercados', 'Cinco Días · Mercados',
          'https://feeds.elpais.com/mrss-s/pages/ep/site/cincodias.elpais.com/section/mercados-financieros/portada'),
      const Fuente('cincodias_companias', 'Cinco Días · Compañías',
          'https://feeds.elpais.com/mrss-s/pages/ep/site/cincodias.elpais.com/section/companias/portada'),
      const Fuente('eleconomista_economia', 'elEconomista · Economía', 'https://www.eleconomista.es/rss/rss-economia.php'),
      const Fuente('bolsamania', 'Bolsamanía', 'https://www.bolsamania.com/rss/rss_bolsamania.xml'),
      const Fuente('investing_es', 'Investing España', 'https://es.investing.com/rss/news_25.rss'),
      const Fuente('estrategias', 'Estrategias de Inversión', 'https://www.estrategiasdeinversion.com/rss/ultimas-noticias'),
      const Fuente('capitalbolsa', 'Capital Bolsa', 'https://www.capitalbolsa.com/rss/noticias.xml'),
      const Fuente('invertia', 'El Español · Invertia', 'https://www.elespanol.com/rss/invertia/'),
      const Fuente('abc', 'ABC · Economía', 'https://www.abc.es/rss/2.0/economia/'),
      const Fuente('rtve', 'RTVE · Economía', 'https://api2.rtve.es/rss/temas_economia.xml'),
      const Fuente('elpais', 'El País · Economía', 'https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/economia/portada'),
      const Fuente('20minutos', '20 Minutos · Economía', 'https://www.20minutos.es/rss/economia/'),
      const Fuente('lainformacion', 'La Información', 'https://www.lainformacion.com/rss/economia-negocios-y-finanzas/'),
      const Fuente('finanzas', 'Finanzas.com', 'https://www.finanzas.com/feed/'),
      const Fuente('merca2', 'Merca2', 'https://www.merca2.es/feed/'),
      const Fuente('economiadigital', 'Economía Digital', 'https://www.economiadigital.es/feed'),
      const Fuente('okdiario', 'OKdiario · Economía', 'https://okdiario.com/economia/feed'),
      const Fuente('vozpopuli', 'Vozpópuli · Economía', 'https://www.vozpopuli.com/rss/economia_y_finanzas/'),
      const Fuente('nyt_dealbook', 'NYT · DealBook', 'https://rss.nytimes.com/services/xml/rss/nyt/Dealbook.xml', idioma: 'en'),
      const Fuente('nyt_tech', 'NYT · Technology', 'https://rss.nytimes.com/services/xml/rss/nyt/Technology.xml', idioma: 'en'),
      const Fuente('cnbc_earnings', 'CNBC · Earnings', 'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=15839135', idioma: 'en'),
      const Fuente('cnbc_finance', 'CNBC · Finance', 'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=10000664', idioma: 'en'),
      const Fuente('mw_bulletins', 'MarketWatch · Bulletins', 'https://feeds.content.dowjones.io/public/rss/mw_bulletins', idioma: 'en'),
      const Fuente('mw_realtime', 'MarketWatch · Real-time', 'https://feeds.content.dowjones.io/public/rss/mw_realtimeheadlines', idioma: 'en'),
      const Fuente('wsj_business', 'WSJ · Business', 'https://feeds.content.dowjones.io/public/rss/WSJcomUSBusiness', idioma: 'en'),
      const Fuente('ft', 'Financial Times', 'https://www.ft.com/rss/home', idioma: 'en'),
      const Fuente('ft_companies', 'FT · Companies', 'https://www.ft.com/companies?format=rss', idioma: 'en'),
      const Fuente('investing_en', 'Investing.com', 'https://www.investing.com/rss/news_25.rss', idioma: 'en'),
      const Fuente('seekingalpha', 'Seeking Alpha', 'https://seekingalpha.com/market_currents.xml', idioma: 'en'),
      const Fuente('yahoo_ticker', 'Yahoo Finance por valor',
          'https://feeds.finance.yahoo.com/rss/2.0/headline?s=NVDA,AMD,TSLA&region=US&lang=en-US', idioma: 'en'),
      const Fuente('nasdaq', 'Nasdaq.com', 'https://www.nasdaq.com/feed/rssoutbound?category=Markets', idioma: 'en'),
      const Fuente('prnewswire', 'PR Newswire', 'https://www.prnewswire.com/rss/news-releases-list.rss', idioma: 'en'),
      const Fuente('globenewswire', 'GlobeNewswire', 'https://www.globenewswire.com/RssFeed/orgclass/1/feedTitle/GlobeNewswire%20-%20News%20about%20Public%20Companies', idioma: 'en'),
      const Fuente('reuters_gn', 'Reuters (vía Google)', 'https://news.google.com/rss/search?q=site%3Areuters.com+business+when%3A1d&hl=en-US&gl=US&ceid=US:en', idioma: 'en'),
      const Fuente('gn_negocios_es', 'Google Noticias · Economía', 'https://news.google.com/rss/headlines/section/topic/BUSINESS?hl=es&gl=ES&ceid=ES:es'),
      const Fuente('gn_business_us', 'Google News · Business', 'https://news.google.com/rss/headlines/section/topic/BUSINESS?hl=en-US&gl=US&ceid=US:en', idioma: 'en'),
      Fuente('gn_intereconomia', 'Intereconomía (vía Google)', _gn('site:intereconomia.com when:1d')),
      Fuente('gn_expansion', 'Expansión (vía Google)', _gn('site:expansion.com when:1d')),
      // ¿Sirve Google Noticias para reconstruir el pasado?
      Fuente('gn_pasado_talgo', 'Pasado: Talgo jul 2026', _gn('"Talgo" after:2026-07-20 before:2026-07-27')),
      Fuente('gn_pasado_talgo23', 'Pasado: Talgo 2023', _gn('"Talgo" after:2023-03-01 before:2023-04-01')),
      Fuente('gn_pasado_caf', 'Pasado: CAF contrato 2024', _gn('"CAF" (contrato OR adjudica) after:2024-01-01 before:2024-04-01')),
      Fuente('gn_pasado_nvda', 'Pasado: Nvidia 2024', _gn('"Nvidia" stock after:2024-05-20 before:2024-05-27', ingles: true), idioma: 'en'),
    ];
    final cliente = http.Client();
    var bien = 0;
    for (final f in candidatas) {
      final t = DateTime.now();
      try {
        final l = await leerFuente(f, cliente: cliente, maximo: 200);
        final ms = DateTime.now().difference(t).inMilliseconds;
        final fechas = [for (final x in l) if (x.fecha != null) x.fecha!]..sort();
        final conResumen = l.where((x) => x.resumen.isNotEmpty).length;
        print('OK   ${f.id}: ${l.length} titulares (${conResumen} con resumen), $ms ms, '
            'fechas ${fechas.isEmpty ? 'SIN FECHA' : '${fechas.first.toUtc()} → ${fechas.last.toUtc()}'}');
        for (final x in l.take(f.id.startsWith('gn_pasado') ? 6 : 3)) {
          print('       [${x.fecha?.toUtc()}] ${x.titulo} · ${x.fuente}');
          if (x.resumen.isNotEmpty && f.id.startsWith('cnmv')) print('           ${x.resumen}');
        }
        if (l.isNotEmpty) bien++;
      } catch (e) {
        final ms = DateTime.now().difference(t).inMilliseconds;
        final txt = '$e';
        print('FALLA ${f.id}: ${txt.length > 150 ? txt.substring(0, 150) : txt} ($ms ms) ${f.url}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    cliente.close();
    print('RESPONDEN $bien de ${candidatas.length}');
    expect(bien > 5, isTrue);
  }, timeout: const Timeout(Duration(minutes: 20)));
}
