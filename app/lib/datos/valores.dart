/// Valores que vigila el simulador (símbolos de Yahoo Finance, Bolsa de Madrid).
/// Revisa la lista del IBEX 35 tras cada revisión trimestral del índice.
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
  'TRE.MC': 'Técnicas Reunidas',
};

const Map<String, String> mercadoContinuo = {
  'VIS.MC': 'Viscofan',
  'EBRO.MC': 'Ebro Foods',
  'CIE.MC': 'CIE Automotive',
  'FAE.MC': 'Faes Farma',
  'PHM.MC': 'PharmaMar',
  'ALM.MC': 'Almirall',
  'ENC.MC': 'Ence',
  'MEL.MC': 'Meliá Hotels',
  'VID.MC': 'Vidrala',
  'GEST.MC': 'Gestamp',
};

/// Todos los valores que se pueden comprar (sin el índice).
Map<String, String> get valoresOperables => {...ibex35, ...mercadoContinuo};

String nombreDe(String simbolo) =>
    simbolo == simboloIndice ? 'IBEX 35' : (valoresOperables[simbolo] ?? simbolo);

bool esIbex(String simbolo) => ibex35.containsKey(simbolo);
