/// Los canales de YouTube de bolsa y de economía que lee la app. De cada uno se lee
/// su canal público de novedades (los 15 últimos vídeos, con título y descripción);
/// no se ve el vídeo ni se oye lo que se dice en él.
///
/// La lista está hecha a mano (investigacion/LEEME.md, «Vídeos de YouTube»): los dos
/// canales que pidió el usuario y canales conocidos de bolsa en español y en inglés.
/// El identificador de cada canal se sacó de su propia página en diciembre de 2026 y
/// se comprobó que el nombre coincide y que sigue publicando. En YouTube hay canales
/// que imitan el nombre de gente conocida para estafar: por eso no se añade ninguno
/// sin comprobar antes de quién es.
library;

import 'podcasts.dart';

/// Dirección del canal de novedades de un canal de YouTube (falta su identificador).
const novedadesDeYouTube = 'https://www.youtube.com/feeds/videos.xml?channel_id=';

/// Página del canal de YouTube de [p] (vacío si no es un canal de YouTube).
String paginaDelCanal(Podcast p) => p.video && p.url.startsWith(novedadesDeYouTube)
    ? 'https://www.youtube.com/channel/${p.url.substring(novedadesDeYouTube.length)}'
    : '';

const canalesDeVideo = <Podcast>[
  // --- Los que pidió el usuario
  Podcast('yt_nico_cabrera', 'Nico Cabrera', 'Nico Cabrera',
      '${novedadesDeYouTube}UCp8G_hybt1jWTQxisyTpnwg',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_fran_de_olza', 'Fran De Olza', 'Fran De Olza',
      '${novedadesDeYouTube}UCO0nEAVR_bhq8pw7riKy6Ag',
      idioma: 'es', video: true),
  // --- En español
  Podcast('yt_jose_luis_cava', 'José Luis Cava', 'José Luis Cava',
      '${novedadesDeYouTube}UCvCCLJkQpRg0NdT3zNcI08A',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_pablo_gil', 'Pablo Gil Trader', 'Pablo Gil',
      '${novedadesDeYouTube}UCPQ2dheMajZPnIleYZHzblg',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_arte_de_invertir', 'Arte de invertir', 'Alejandro Estebaranz',
      '${novedadesDeYouTube}UC-yJ1V3fN75A4dlR6dgRgEg',
      idioma: 'es', video: true),
  Podcast('yt_negocios_tv', 'Negocios TV', 'Negocios TV',
      '${novedadesDeYouTube}UCwd8Byi93KbnsYmCcKLExvQ',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_estrategias', 'Estrategias de inversión', 'Estrategias de inversión',
      '${novedadesDeYouTube}UCC0fs2Wo-OIZfJmo7ZbGc8g',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_rankia', 'Rankia', 'Rankia', '${novedadesDeYouTube}UC71VTsUKOsh6QEGnzaa2KuQ',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_bolsamania', 'BolsamaniaTV', 'Bolsamanía',
      '${novedadesDeYouTube}UCPriqlF3Aj3a47VH5fD5DFg',
      idioma: 'es', video: true),
  Podcast('yt_xtb_espana', 'XTB España', 'XTB', '${novedadesDeYouTube}UCvOJuZVrABFHxz4VttghTKA',
      idioma: 'es', video: true),
  Podcast('yt_eleconomista', 'elEconomista', 'elEconomista.es',
      '${novedadesDeYouTube}UCYZ6TjhJKgyy8EyL7ltuKAQ',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_finect', 'Finect', 'Finect', '${novedadesDeYouTube}UCzKnSeOq30zVvgosDFlne5g',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_hector_chamizo', 'Héctor Chamizo', 'Héctor Chamizo',
      '${novedadesDeYouTube}UCfPrh2GfUkRFawG9whMacpA',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_club_de_inversion', 'El Club de Inversión', 'Andrea Redondo',
      '${novedadesDeYouTube}UCtWEGc5ws4HvMvCW-hVY-Gw',
      idioma: 'es', video: true),
  Podcast('yt_value_school', 'Value School', 'Value School',
      '${novedadesDeYouTube}UCpLie5obXFdf8T0NG-IRHsA',
      idioma: 'es', video: true),
  Podcast('yt_garcia_sesma', 'Invertir en Bolsa', 'Alberto García Sesma',
      '${novedadesDeYouTube}UCFZAJAxLbxoGYsxlLDHi-0A',
      idioma: 'es', video: true),
  Podcast('yt_gregorio_hernandez', 'IF y Dividendos', 'Gregorio Hernández',
      '${novedadesDeYouTube}UCmguA6bCoYoIvRzr1gp1WpA',
      idioma: 'es', video: true),
  Podcast('yt_javier_alfayate', 'Javier Alfayate', 'Javier Alfayate',
      '${novedadesDeYouTube}UClQoK0yDVd6YQLUdHL5UBKA',
      idioma: 'es', video: true),
  Podcast('yt_josef_ajram', 'Josef Ajram', 'Josef Ajram',
      '${novedadesDeYouTube}UC1e9EU8l1by6nwFCz4R3psQ',
      idioma: 'es', video: true),
  Podcast('yt_juan_rallo', 'Juan Ramón Rallo', 'Juan Ramón Rallo',
      '${novedadesDeYouTube}UCBLCvUUCiSqBCEc-TqZ9rGw',
      idioma: 'es', diario: true, video: true),
  Podcast('yt_visualeconomik', 'VisualEconomik', 'VisualEconomik',
      '${novedadesDeYouTube}UC5HdVtarytnZi4eLogHAfoQ',
      idioma: 'es', video: true),
  // --- En inglés
  Podcast('yt_cnbc_television', 'CNBC Television', 'CNBC',
      '${novedadesDeYouTube}UCrp_UI8XtuYfpiqluWLD7Lw',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_cnbc', 'CNBC', 'CNBC', '${novedadesDeYouTube}UCvJJ_dzjViJCoLf5uKUTwoA',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_yahoo_finance', 'Yahoo Finance', 'Yahoo Finance',
      '${novedadesDeYouTube}UCEAZeUIeJs0IjQiqTCdVSIg',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_bloomberg_tv', 'Bloomberg Television', 'Bloomberg',
      '${novedadesDeYouTube}UCIALMKvObZNtJ6AmdCLP7Lg',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_schwab_network', 'Schwab Network', 'Charles Schwab',
      '${novedadesDeYouTube}UCqoSrYgusd8ZddtMoWhjHYA',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_ibd', 'Investor\'s Business Daily', 'Investor\'s Business Daily',
      '${novedadesDeYouTube}UC5fZv7bPcF5j2RsfO-9OiLA',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_motley_fool', 'The Motley Fool', 'The Motley Fool',
      '${novedadesDeYouTube}UCpRQuynBX9Qy9tPrcswpPag',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_benzinga', 'Benzinga', 'Benzinga', '${novedadesDeYouTube}UCqQs28K2zj2dOsc5NfXUKEg',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_thestreet', 'TheStreet', 'TheStreet',
      '${novedadesDeYouTube}UCp6aBHRM6ZS_kLeC57HV4kg',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_morningstar', 'Morningstar', 'Morningstar',
      '${novedadesDeYouTube}UChub1tZZuWn9YYHJZZYTbMg',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_meet_kevin', 'Meet Kevin', 'Kevin Paffrath',
      '${novedadesDeYouTube}UCUvvj5lwue7PspotMDjk5UA',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_the_compound', 'The Compound', 'Ritholtz Wealth Management',
      '${novedadesDeYouTube}UCBRpqrzuuqE8TZcWw75JSdw',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_amit_kukreja', 'Amit Kukreja', 'Amit Kukreja',
      '${novedadesDeYouTube}UCjZnbgPb08NFg7MHyPQRZ3Q',
      idioma: 'en', diario: true, video: true),
  Podcast('yt_tom_nash', 'Tom Nash', 'Tom Nash', '${novedadesDeYouTube}UCJwKCyEIFHwUOPQQ-4kC1Zw',
      idioma: 'en', video: true),
  Podcast('yt_everything_money', 'Everything Money', 'Everything Money',
      '${novedadesDeYouTube}UChBVf9YnourrEDTsbbwJPRA',
      idioma: 'en', video: true),
  Podcast('yt_ticker_symbol_you', 'Ticker Symbol: YOU', 'Ticker Symbol: YOU',
      '${novedadesDeYouTube}UC7kCeZ53sli_9XwuQeFxLqw',
      idioma: 'en', video: true),
  Podcast('yt_financial_education', 'Financial Education', 'Jeremy Lefebvre',
      '${novedadesDeYouTube}UCnMn36GT_H0X-w5_ckLtlgQ',
      idioma: 'en', video: true),
  Podcast('yt_patrick_boyle', 'Patrick Boyle', 'Patrick Boyle',
      '${novedadesDeYouTube}UCASM0cgfkJxQ1ICmRilfHLw',
      idioma: 'en', video: true),
];
