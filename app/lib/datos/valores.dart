/// Valores que vigila el simulador: todo el mercado continuo español y las
/// mayores empresas del Nasdaq (símbolos de Yahoo Finance).
///
/// La pertenencia al IBEX 35 es la vigente tras la revisión de junio de 2026.
/// Si algún símbolo deja de cotizar o Yahoo no lo tiene, la app lo salta sola
/// y lo muestra en "Aprendizaje > Funcionamiento". (Cox, Digi, GAM, Indexa e
/// Innovative Solutions Ecosystem no están porque Yahoo no tiene sus datos.)
library;

const String simboloIndice = '^IBEX';

const Map<String, String> ibex35 = {
  'ANA.MC': 'Acciona',
  'ANE.MC': 'Acciona Energía',
  'ACX.MC': 'Acerinox',
  'ACS.MC': 'ACS',
  'AENA.MC': 'Aena',
  'AMS.MC': 'Amadeus',
  'MTS.MC': 'ArcelorMittal',
  'SAB.MC': 'Banco Sabadell',
  'SAN.MC': 'Banco Santander',
  'BKT.MC': 'Bankinter',
  'BBVA.MC': 'BBVA',
  'CABK.MC': 'CaixaBank',
  'CLNX.MC': 'Cellnex',
  'ENG.MC': 'Enagás',
  'ELE.MC': 'Endesa',
  'FER.MC': 'Ferrovial',
  'FDR.MC': 'Fluidra',
  'GRF.MC': 'Grifols',
  'IAG.MC': 'IAG',
  'IBE.MC': 'Iberdrola',
  'IDR.MC': 'Indra',
  'ITX.MC': 'Inditex',
  'COL.MC': 'Inmobiliaria Colonial',
  'LOG.MC': 'Logista',
  'MAP.MC': 'Mapfre',
  'MRL.MC': 'Merlin Properties',
  'NTGY.MC': 'Naturgy',
  'PUIG.MC': 'Puig',
  'RED.MC': 'Redeia',
  'REP.MC': 'Repsol',
  'ROVI.MC': 'Laboratorios Rovi',
  'SCYR.MC': 'Sacyr',
  'SLR.MC': 'Solaria',
  'TEF.MC': 'Telefónica',
  'UNI.MC': 'Unicaja',
};

/// Resto del mercado continuo (sin los del IBEX 35).
const Map<String, String> mercadoContinuo = {
  'ADZ.MC': 'Adolfo Domínguez',
  'AEDAS.MC': 'Aedas Homes',
  'AIR.MC': 'Airbus',
  'AI.MC': 'Airtificial',
  'ALNT.MC': 'Alantra',
  'ALM.MC': 'Almirall',
  'AMP.MC': 'Amper',
  'EAT.MC': 'AmRest',
  'APAM.MC': 'Aperam',
  'ARM.MC': 'Árima',
  'ART.MC': 'Arteche',
  'A3M.MC': 'Atresmedia',
  'ATRY.MC': 'Atrys Health',
  'ADX.MC': 'Audax Renovables',
  'AZK.MC': 'Azkoyen',
  'BKY.MC': 'Berkeley Energía',
  'RIO.MC': 'Bodegas Riojanas',
  'CAF.MC': 'CAF',
  'CMO.MC': 'Cementos Molins',
  'CEV.MC': 'CEVASA',
  'CIE.MC': 'CIE Automotive',
  'CIRSA.MC': 'Cirsa',
  'CBAV.MC': 'Clínica Baviera',
  'CCEP.MC': 'Coca-Cola Europacific',
  'OLE.MC': 'Deoleo',
  'DESA.MC': 'DESA',
  'DIA.MC': 'DIA',
  'MDF.MC': 'Duro Felguera',
  'EBRO.MC': 'Ebro Foods',
  'ENER.MC': 'Ecoener',
  'EDR.MC': 'eDreams Odigeo',
  'ENO.MC': 'Elecnor',
  'ENC.MC': 'Ence',
  'FAE.MC': 'Faes Farma',
  'FCC.MC': 'FCC',
  'GEST.MC': 'Gestamp',
  'DOM.MC': 'Global Dominion',
  'GRE.MC': 'Grenergy',
  'GRF-P.MC': 'Grifols B',
  'GSJ.MC': 'Grupo San José',
  'EZE.MC': 'Ezentis',
  'HBX.MC': 'HBX Group',
  'IBG.MC': 'Iberpapel',
  'IMC.MC': 'Inmocemento',
  'ISUR.MC': 'Insur',
  'IZER.MC': 'Izertis',
  'RJF.MC': 'Reig Jofré',
  'LIB.MC': 'Libertas 7',
  'LDA.MC': 'Línea Directa',
  'LGT.MC': 'Lingotes Especiales',
  'MEL.MC': 'Meliá Hotels',
  'MVC.MC': 'Metrovacesa',
  'MFEA.MC': 'MFE-MediaForEurope',
  'MCM.MC': 'Miquel y Costas',
  'MTB.MC': 'Montebalito',
  'NTH.MC': 'Naturhouse',
  'HOME.MC': 'Neinor Homes',
  'NXT.MC': 'Nextil',
  'NEA.MC': 'Nicolás Correa',
  'NYE.MC': 'Nyesa',
  'OHLA.MC': 'OHLA',
  'ORY.MC': 'Oryzon Genomics',
  'PVA.MC': 'Pescanova',
  'PHM.MC': 'PharmaMar',
  'PRM.MC': 'Prim',
  'PRS.MC': 'Prisa',
  'PSG.MC': 'Prosegur',
  'CASH.MC': 'Prosegur Cash',
  'RLIA.MC': 'Realia',
  'R4.MC': 'Renta 4',
  'REN.MC': 'Renta Corporación',
  'SOL.MC': 'Soltec',
  'SQRL.MC': 'Squirrel Media',
  'TLGO.MC': 'Talgo',
  'TRE.MC': 'Técnicas Reunidas',
  'TSK.MC': 'TSK',
  'TUB.MC': 'Tubacex',
  'UBS.MC': 'Urbas',
  'VID.MC': 'Vidrala',
  'VIS.MC': 'Viscofan',
  'VOC.MC': 'Vocento',
};

/// Las 40 mayores empresas del Nasdaq 100 por peso (diciembre de 2026).
/// Cotizan en dólares, de 15:30 a 22:00 hora española.
const Map<String, String> nasdaq = {
  'AAPL': 'Apple',
  'MSFT': 'Microsoft',
  'NVDA': 'Nvidia',
  'AMZN': 'Amazon',
  'SPCX': 'SpaceX',
  'GOOGL': 'Alphabet (Google)',
  'META': 'Meta Platforms',
  'AVGO': 'Broadcom',
  'TSLA': 'Tesla',
  'WMT': 'Walmart',
  'MU': 'Micron',
  'AMD': 'AMD',
  'ASML': 'ASML',
  'COST': 'Costco',
  'CSCO': 'Cisco',
  'PLTR': 'Palantir',
  'PANW': 'Palo Alto Networks',
  'INTC': 'Intel',
  'AMGN': 'Amgen',
  'TXN': 'Texas Instruments',
  'NFLX': 'Netflix',
  'CRWD': 'CrowdStrike',
  'AMAT': 'Applied Materials',
  'LIN': 'Linde',
  'LRCX': 'Lam Research',
  'GILD': 'Gilead Sciences',
  'SHOP': 'Shopify',
  'PEP': 'PepsiCo',
  'KLAC': 'KLA',
  'TMUS': 'T-Mobile US',
  'QCOM': 'Qualcomm',
  'ARM': 'Arm Holdings',
  'ADI': 'Analog Devices',
  'APP': 'AppLovin',
  'ISRG': 'Intuitive Surgical',
  'VRTX': 'Vertex Pharmaceuticals',
  'MRVL': 'Marvell Technology',
  'FTNT': 'Fortinet',
  'PDD': 'PDD Holdings',
};

const String simboloIndiceEeuu = '^NDX';
const String simboloCambio = 'EURUSD=X'; // dólares por euro

/// Para el repaso de escenarios: el petróleo Brent y el tipo del bono de Estados Unidos
/// a 10 años (en %).
const String simboloPetroleo = 'BZ=F';
const String simboloTipos = '^TNX';

enum Mercado { espana, eeuu }

Mercado mercadoDeSimbolo(String s) =>
    s.endsWith('.MC') || s == simboloIndice ? Mercado.espana : Mercado.eeuu;

bool esEeuu(String s) => mercadoDeSimbolo(s) == Mercado.eeuu;

/// Moneda en la que cotiza un valor.
String monedaDe(String s) => esEeuu(s) ? r'$' : '€';

String indiceDe(Mercado m) => m == Mercado.espana ? simboloIndice : simboloIndiceEeuu;

Map<String, String> valoresDe(Mercado m) =>
    m == Mercado.espana ? {...ibex35, ...mercadoContinuo} : nasdaq;

String nombreMercado(Mercado m) => m == Mercado.espana ? 'Bolsa española' : 'Nasdaq';

/// Nombre con el que se buscan noticias cuando el nombre corto es ambiguo.
const Map<String, String> _nombreNoticias = {
  'CAF.MC': 'CAF Construcciones y Auxiliar de Ferrocarriles',
  'DIA.MC': 'Supermercados DIA',
  'PRM.MC': 'Prim ortopedia',
  'DESA.MC': 'Desa anclajes',
  'IAG.MC': 'IAG Iberia',
  'ENC.MC': 'Ence celulosa',
  'GRF-P.MC': 'Grifols',
  'MFEA.MC': 'MediaForEurope',
  'TSK.MC': 'TSK ingeniería',
  'R4.MC': 'Renta 4 Banco',
};

/// Todos los valores que se pueden comprar (sin los índices).
Map<String, String> get valoresOperables => {...ibex35, ...mercadoContinuo, ...nasdaq};

String nombreDe(String simbolo) => switch (simbolo) {
      simboloIndice => 'IBEX 35',
      simboloIndiceEeuu => 'Nasdaq 100',
      simboloCambio => 'Euro/dólar',
      simboloPetroleo => 'Petróleo Brent',
      simboloTipos => 'Bono de EE. UU. a 10 años',
      _ => valoresOperables[simbolo] ?? simbolo,
    };

String nombreNoticias(String simbolo) => _nombreNoticias[simbolo] ?? nombreDe(simbolo);

bool esIbex(String simbolo) => ibex35.containsKey(simbolo);

String mercadoDe(String simbolo) =>
    esIbex(simbolo) ? 'IBEX 35' : (esEeuu(simbolo) ? 'Nasdaq' : 'Continuo');
