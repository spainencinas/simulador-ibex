"""Mapa de empresas, sectores y hechos con el que el vigilante entiende las
noticias. Es la fuente única: de aquí salen el JSON que usa la investigación
y el archivo Dart que lleva la app (ver generar.py).

Convenciones de texto (iguales en Python y en la app):
- Todo se compara sin acentos. Un alias con alguna MAYÚSCULA exige que el
  titular lo traiga escrito exactamente así (p. ej. "DIA", "Meta"); en
  minúsculas vale cualquier forma.
- En las frases de las reglas: "adjudic*" = palabra que empieza así;
  "_" = de 0 a 3 palabras cualesquiera; "%" = símbolo de porcentaje.
"""
from __future__ import annotations

import json

EMPRESAS: dict[str, dict] = {}


def E(simbolo: str, *alias: str, contexto: list[str] | None = None, excluye: list[str] | None = None,
      consulta: str | None = None):
    EMPRESAS[simbolo] = {'alias': list(alias)}
    if contexto:
        EMPRESAS[simbolo]['contexto'] = contexto
    if excluye:
        EMPRESAS[simbolo]['excluye'] = excluye
    if consulta:
        EMPRESAS[simbolo]['consulta'] = consulta


BOLSA = ['bolsa', 'accion', 'acciones', 'cotiza*', 'ibex', 'cnmv', 'inversor*', 'accionista*', 'dividendo*',
         'beneficio*', 'resultados', 'opa', 'empresa', 'compania', 'grupo', 'millones']

# ---------------------------------------------------------------- IBEX 35
E('ANA.MC', 'acciona', excluye=['acciona energia'])
E('ANE.MC', 'acciona energia', 'acciona energias renovables')
E('ACX.MC', 'acerinox')
E('ACS.MC', 'ACS', 'grupo acs', 'dragados', 'hochtief', 'florentino perez acs',
  contexto=['constructora', 'florentino', 'obra*', 'contrato*', 'adjudic*', 'infraestructura*', 'concesion*',
            'turner', 'abertis', 'centros de datos'] + BOLSA,
  excluye=['american cancer society', 'chemical society'], consulta='ACS constructora OR Dragados OR Hochtief')
E('AENA.MC', 'aena')
E('AMS.MC', 'amadeus', contexto=['reservas', 'viajes', 'turismo', 'aerolinea*', 'tecnologi*', 'it group'] + BOLSA,
  excluye=['mozart'], consulta='Amadeus IT')
E('MTS.MC', 'arcelormittal', 'arcelor mittal', 'arcelor')
E('SAB.MC', 'banco sabadell', 'banc sabadell', 'Sabadell',
  contexto=['banco', 'banc', 'banca', 'entidad', 'opa', 'tsb', 'oliu', 'gonzalez bueno', 'hipoteca*', 'bbva',
            'creditos', 'oficinas'] + BOLSA,
  excluye=['ce sabadell', 'ayuntamiento de sabadell', 'futbol'], consulta='"Banco Sabadell"')
E('SAN.MC', 'banco santander', 'Santander',
  contexto=['banco', 'banca', 'entidad', 'botin', 'hipoteca*', 'creditos', 'openbank', 'bancaria*',
            'consumer', 'financiera'] + BOLSA,
  excluye=['racing', 'ayuntamiento de santander', 'puerto de santander', 'cantabria'], consulta='"Banco Santander"')
E('BKT.MC', 'bankinter')
E('BBVA.MC', 'bbva', 'banco bilbao vizcaya argentaria')
E('CABK.MC', 'caixabank', 'caixa bank')
E('CLNX.MC', 'cellnex')
E('ENG.MC', 'enagas')
E('ELE.MC', 'endesa')
E('FER.MC', 'ferrovial')
E('FDR.MC', 'fluidra')
E('GRF.MC', 'grifols')
E('IAG.MC', 'IAG', 'iberia', 'british airways', 'vueling', 'aer lingus', 'international consolidated airlines group',
  'international airlines group',
  excluye=['peninsula iberica', 'iberia cards'], consulta='IAG Iberia')
E('IBE.MC', 'iberdrola', 'scottish power', 'avangrid')
E('IDR.MC', 'indra', 'minsait', excluye=['indra nooyi'])
E('ITX.MC', 'inditex', 'industria de diseno textil', 'Zara', 'massimo dutti', 'bershka', 'stradivarius', 'pull bear')
E('COL.MC', 'inmobiliaria colonial', 'Colonial',
  contexto=['socimi', 'oficinas', 'inmobiliaria', 'sfl', 'alquiler*', 'criteria'] + BOLSA,
  excluye=['epoca colonial', 'estilo colonial'], consulta='"Inmobiliaria Colonial" OR "Colonial" socimi')
E('LOG.MC', 'logista')
E('MAP.MC', 'mapfre')
E('MRL.MC', 'merlin properties', 'Merlin',
  contexto=['socimi', 'oficinas', 'centros de datos', 'logistic*', 'inmobiliaria', 'clemente'] + BOLSA,
  consulta='"Merlin Properties"')
E('NTGY.MC', 'naturgy')
E('PUIG.MC', 'puig brands', 'Puig',
  contexto=['perfume*', 'moda', 'belleza', 'cosmetic*', 'lujo', 'marc puig', 'rabanne', 'charlotte tilbury',
            'fragancia*', 'estee lauder'] + BOLSA,
  excluye=['puigdemont'], consulta='Puig perfumes OR belleza')
E('RED.MC', 'redeia', 'red electrica', 'ree')
E('REP.MC', 'repsol')
E('ROVI.MC', 'rovi', 'laboratorios rovi')
E('SCYR.MC', 'sacyr')
E('SLR.MC', 'solaria')
E('TEF.MC', 'telefonica', 'movistar', 'o2 telefonica', 'virgin media o2')
E('UNI.MC', 'unicaja')

# ------------------------------------------------------- Mercado continuo
E('ADZ.MC', 'adolfo dominguez')
E('AEDAS.MC', 'aedas homes', 'aedas')
E('AIR.MC', 'airbus')
E('AI.MC', 'airtificial')
E('ALNT.MC', 'alantra')
E('ALM.MC', 'almirall')
E('AMP.MC', 'amper', 'grupo amper')
E('EAT.MC', 'amrest')
E('APAM.MC', 'aperam')
E('ARM.MC', 'arima real estate', 'Arima', contexto=['socimi', 'oficinas', 'inmobiliaria'] + BOLSA,
  consulta='"Árima" socimi')
E('ART.MC', 'arteche')
E('A3M.MC', 'atresmedia', 'antena 3', 'la sexta', 'lasexta')
E('ATRY.MC', 'atrys health', 'atrys')
E('ADX.MC', 'audax renovables', 'audax')
E('AZK.MC', 'azkoyen')
E('BKY.MC', 'berkeley energia', 'berkeley minera', 'Berkeley',
  contexto=['uranio', 'salamanca', 'retortillo', 'mina', 'minera'], consulta='"Berkeley" uranio')
E('RIO.MC', 'bodegas riojanas')
E('CAF.MC', 'construcciones y auxiliar de ferrocarriles', 'CAF',
  contexto=['tren*', 'ferroviari*', 'ferrocarril*', 'autobus*', 'solaris', 'beasain', 'tranvia*', 'metro',
            'unidades', 'pedido*', 'contrato*', 'locomotora*', 'renfe', 'talgo', 'adjudic*', 'material rodante',
            'senalizacion', 'bolsa', 'acciones', 'cotiza*', 'beneficio*'],
  excluye=['futbol', 'africana', 'copa africa', 'confederacion', 'banco de desarrollo', 'america latina',
           'caja de compensacion', 'seleccion'],
  consulta='"CAF" trenes OR ferroviario OR autobuses OR Beasain')
E('CMO.MC', 'cementos molins', 'Molins', contexto=['cemento*', 'cementera'] + BOLSA)
E('CEV.MC', 'cevasa', 'compania espanola de viviendas en alquiler')
E('CIE.MC', 'cie automotive')
E('CIRSA.MC', 'cirsa')
E('CBAV.MC', 'clinica baviera')
E('CCEP.MC', 'coca cola europacific', 'coca cola europacific partners', 'ccep')
E('OLE.MC', 'deoleo')
E('DESA.MC', 'desarrollos especiales de sistemas de anclaje', 'DESA', contexto=['anclaje*', 'fijacion*', 'sujecion'],
  consulta='"DESA" anclajes')
E('DIA.MC', 'supermercados dia', 'grupo dia', 'distribuidora internacional de alimentacion', 'DIA',
  contexto=['supermercado*', 'tiendas', 'cadena', 'distribucion', 'letterone', 'franquicia*'],
  consulta='"DIA" supermercados')
E('MDF.MC', 'duro felguera')
E('EBRO.MC', 'ebro foods', 'Ebro', contexto=['arroz', 'pasta', 'alimentacion', 'alimentaria', 'foods'] + BOLSA,
  excluye=['rio ebro', 'delta del ebro', 'valle del ebro', 'ebro ev', 'cuenca del ebro'], consulta='"Ebro Foods"')
E('ENER.MC', 'ecoener')
E('EDR.MC', 'edreams', 'edreams odigeo')
E('ENO.MC', 'elecnor')
E('ENC.MC', 'ence energia', 'Ence', contexto=['celulosa', 'pontevedra', 'navia', 'biomasa', 'pasta'] + BOLSA,
  consulta='"Ence" celulosa')
E('FAE.MC', 'faes farma', 'faes')
E('FCC.MC', 'FCC', 'fomento de construcciones y contratas',
  contexto=['constructora', 'esther koplowitz', 'slim', 'servicios', 'obra*', 'contrato*', 'adjudic*', 'aqualia',
            'residuos', 'medio ambiente', 'concesion*'] + BOLSA,
  excluye=['federal communications'], consulta='FCC constructora OR Aqualia')
E('GEST.MC', 'gestamp')
E('DOM.MC', 'global dominion', 'Dominion', contexto=['servicios', 'ingenieria', 'bilbao'] + BOLSA,
  excluye=['dominion energy', 'dominion voting'], consulta='"Global Dominion"')
E('GRE.MC', 'grenergy')
E('GRF-P.MC', 'grifols clase b')
E('GSJ.MC', 'grupo san jose', 'grupo sanjose', 'grupo empresarial san jose', 'constructora san jose', 'sanjose constructora')
E('EZE.MC', 'ezentis')
E('HBX.MC', 'hbx group', 'hotelbeds')
E('IBG.MC', 'iberpapel')
E('IMC.MC', 'inmocemento')
E('ISUR.MC', 'grupo insur', 'inmobiliaria del sur', 'Insur', contexto=['promotora', 'inmobiliaria', 'viviendas'] + BOLSA)
E('IZER.MC', 'izertis')
E('RJF.MC', 'reig jofre')
E('LIB.MC', 'libertas 7')
E('LDA.MC', '?linea directa', 'linea directa aseguradora', contexto=['aseguradora', 'seguros', 'bankinter', 'polizas', 'primas'] + BOLSA,
  consulta='"Línea Directa" aseguradora')
E('LGT.MC', 'lingotes especiales')
E('MEL.MC', 'melia', 'melia hotels', 'escarrer')
E('MVC.MC', 'metrovacesa')
E('MFEA.MC', 'mediaforeurope', 'media for europe', 'MFE', 'mediaset espana', 'mediaset',
  consulta='MediaForEurope OR Mediaset')
E('MCM.MC', 'miquel y costas')
E('MTB.MC', 'montebalito')
E('NTH.MC', 'naturhouse')
E('HOME.MC', 'neinor homes', 'neinor')
E('NXT.MC', 'nextil', 'nueva expresion textil')
E('NEA.MC', 'nicolas correa')
E('NYE.MC', 'nyesa')
E('OHLA.MC', 'ohla', 'OHL', 'obrascon huarte lain', consulta='OHLA constructora')
E('ORY.MC', 'oryzon', 'oryzon genomics')
E('PVA.MC', 'pescanova', 'nueva pescanova')
E('PHM.MC', 'pharmamar', 'pharma mar')
E('PRM.MC', 'Prim', contexto=['ortopedia', 'suministros medicos', 'hospitalari*', 'sanitari*'] + ['bolsa', 'acciones', 'cotiza*', 'opa', 'dividendo*'],
  excluye=['general prim', 'calle prim', 'juan prim'], consulta='"Prim" ortopedia OR suministros médicos bolsa')
E('PRS.MC', 'Prisa', 'grupo prisa', 'promotora de informaciones', excluye=['sin prisa', 'con prisa', 'de prisa', 'tanta prisa', 'mete prisa',
                                            'prisa por', 'tiene prisa', 'hay prisa', 'tener prisa', 'dan prisa',
                                            'dar prisa', 'mucha prisa', 'ninguna prisa', 'a toda prisa'],
  consulta='"Grupo Prisa" OR "Prisa" Oughourlian')
E('PSG.MC', 'prosegur', excluye=['prosegur cash'])
E('CASH.MC', 'prosegur cash')
E('RLIA.MC', 'realia')
E('R4.MC', '?renta 4', '?renta 4 banco', contexto=['gana', 'beneficio*', 'dividendo*', 'opa', 'acciones de renta 4',
                                                'cotiza*', 'resultados', 'juan carlos ureta'],
  consulta='"Renta 4 Banco" beneficio OR resultados OR dividendo')
E('REN.MC', 'renta corporacion')
E('SOL.MC', 'soltec')
E('SQRL.MC', 'squirrel media', 'squirrel')
E('TLGO.MC', 'talgo')
E('TRE.MC', 'tecnicas reunidas')
E('TSK.MC', 'TSK', contexto=['ingenieria', 'asturiana', 'gijon', 'energia', 'contrato*', 'salida a bolsa'] + BOLSA,
  consulta='"TSK" ingeniería')
E('TUB.MC', 'tubacex')
E('UBS.MC', 'urbas')
E('VID.MC', 'vidrala')
E('VIS.MC', 'viscofan')
E('VOC.MC', 'vocento')

# ------------------------------------------------------------------ Nasdaq
E('AAPL', 'Apple', 'iphone', 'tim cook', excluye=['apple tv series'])
E('MSFT', 'microsoft', 'satya nadella')
E('NVDA', 'nvidia', 'jensen huang')
E('AMZN', 'Amazon', 'aws', 'amazon web services', 'andy jassy', excluye=['amazon rainforest', 'amazon river'])
E('SPCX', 'spacex', 'starlink', 'starship')
E('GOOGL', 'alphabet', 'google', 'youtube', 'waymo', 'sundar pichai')
E('META', 'meta platforms', 'facebook', 'instagram', 'whatsapp', 'zuckerberg', 'Meta',
  contexto=['platforms', 'facebook', 'instagram', 'whatsapp', 'zuckerberg', 'stock', 'shares', 'ai', 'ads',
            'antitrust', 'earnings', 'acciones', 'bolsa', 'tecnologica*', 'redes sociales', 'llama', 'metaverse',
            'metaverso', 'capex', 'data center', 'superintelligence', 'ftc', 'reality labs', 'threads'])
E('AVGO', 'broadcom')
E('TSLA', 'tesla', 'cybertruck', 'robotaxi')
E('WMT', 'walmart')
E('MU', 'micron', 'micron technology', excluye=['micron scale'])
E('AMD', 'AMD', 'advanced micro devices', 'lisa su')
E('ASML', 'ASML')
E('COST', 'costco')
E('CSCO', 'cisco')
E('PLTR', 'palantir')
E('PANW', 'palo alto networks')
E('INTC', 'Intel', excluye=['intel community', 'intel agencies', 'military intel', 'intel chief', 'intel sharing',
                             'intel report', 'us intel', 'intel committee', 'intel official*'])
E('AMGN', 'amgen')
E('TXN', 'texas instruments')
E('NFLX', 'netflix')
E('CRWD', 'crowdstrike')
E('AMAT', 'applied materials')
E('LIN', 'Linde', contexto=['gas', 'gases', 'industrial', 'stock', 'shares', 'hydrogen', 'earnings'])
E('LRCX', 'lam research')
E('GILD', 'gilead', 'gilead sciences')
E('SHOP', 'shopify')
E('PEP', 'pepsico', 'pepsi', 'frito lay')
E('KLAC', 'kla corp', 'kla corporation', 'KLA', contexto=['chip*', 'semiconductor*', 'stock', 'shares', 'earnings'])
E('TMUS', 't mobile')
E('QCOM', 'qualcomm')
E('ARM', 'arm holdings', 'Arm', contexto=['chip*', 'semiconductor*', 'softbank', 'holdings', 'stock', 'shares',
                                         'licens*', 'designs', 'qualcomm', 'earnings', 'ipo'])
E('ADI', 'analog devices')
E('APP', 'applovin')
E('ISRG', 'intuitive surgical', 'da vinci robot')
E('VRTX', 'vertex pharmaceuticals', 'Vertex', contexto=['pharma*', 'drug', 'fda', 'cystic', 'trial', 'stock', 'shares'])
E('MRVL', 'marvell technology', 'Marvell', contexto=['chip*', 'semiconductor*', 'technology', 'stock', 'shares', 'ai'])
E('FTNT', 'fortinet')
E('PDD', 'pdd holdings', 'pinduoduo', 'temu')

# ------------------------------------------------------------------- Temas
# relacion: 'rivales' (compiten: lo que gana una lo pierde otra) o 'sector'.
TEMAS = [
    {'id': 'ferroviario', 'nombre': 'Trenes y ferrocarril', 'relacion': 'rivales',
     'sector': {'contrato_pendiente': 0, 'contrato_ganado': 0, 'contrato_perdido': 0, 'accidente': -1,
                'laboral': -1, 'regulatorio_negativo': -1, 'sancion': -1},
     'palabras': ['tren', 'trenes', 'renfe', 'adif', 'AVE', 'alta velocidad', 'cercanias', 'rodalies',
                  'ferroviari*', 'ferrocarril*', 'descarril*', 'locomotora*', 'tranvia*', 'ouigo', 'iryo',
                  'material rodante', 'rail', 'railway', 'trains', 'high speed rail'],
     'valores': ['TLGO.MC', 'CAF.MC']},
    {'id': 'construccion', 'nombre': 'Construcción y concesiones', 'relacion': 'sector',
     'palabras': ['obra publica', 'licitacion*', 'autopista*', 'concesion*', 'infraestructuras', 'constructora*',
                  'carretera*', 'autovia*', 'obras del', 'obras de', 'seopan', 'adjudicacion de obras'],
     'valores': ['ACS.MC', 'FER.MC', 'SCYR.MC', 'OHLA.MC', 'FCC.MC', 'ANA.MC', 'GSJ.MC', 'ENO.MC']},
    {'id': 'defensa', 'nombre': 'Defensa', 'relacion': 'sector',
     'palabras': ['defensa', 'militar*', 'armamento', 'ejercito', 'otan', 'nato', 'gasto en defensa', 'fragata*',
                  'eurofighter', 'fcas', 'blindado*', 'santa barbara', 'drones', 'rearme', 'defense spending',
                  'pentagon', 'misiles'],
     'valores': ['IDR.MC', 'AIR.MC', 'AMP.MC']},
    {'id': 'banca', 'nombre': 'Bancos', 'relacion': 'sector',
     'palabras': ['banca', 'bancos', 'bancario', 'bancaria', 'euribor', 'hipotecas', 'impuesto a la banca',
                  'morosidad', 'margen de intereses', 'test de estres', 'banks'],
     'valores': ['SAN.MC', 'BBVA.MC', 'CABK.MC', 'SAB.MC', 'BKT.MC', 'UNI.MC']},
    {'id': 'seguros', 'nombre': 'Seguros', 'relacion': 'sector',
     'palabras': ['aseguradora*', 'seguros', 'siniestralidad', 'polizas'],
     'valores': ['MAP.MC', 'LDA.MC']},
    {'id': 'electricas', 'nombre': 'Eléctricas y redes', 'relacion': 'sector',
     'palabras': ['electricas', 'precio de la luz', 'mercado electrico', 'redes electricas', 'apagon', 'nuclear*',
                  'tarifa electrica', 'pool electrico', 'retribucion de las redes', 'peajes electricos'],
     'valores': ['IBE.MC', 'ELE.MC', 'NTGY.MC', 'RED.MC', 'ENG.MC']},
    {'id': 'renovables', 'nombre': 'Renovables', 'relacion': 'sector',
     'palabras': ['renovables', 'fotovoltaic*', 'eolic*', 'energia solar', 'placas solares', 'subasta de renovables',
                  'hidrogeno verde', 'solar', 'wind power'],
     'valores': ['SLR.MC', 'ANE.MC', 'GRE.MC', 'ENER.MC', 'SOL.MC', 'ADX.MC']},
    {'id': 'petroleo', 'nombre': 'Petróleo y gas', 'relacion': 'sector',
     'palabras': ['petroleo', 'brent', 'crudo', 'opep', 'barril', 'refino', 'gas natural', 'oil prices', 'crude',
                  'opec'],
     'valores': ['REP.MC', 'TRE.MC', 'TUB.MC', 'ENG.MC']},
    {'id': 'turismo', 'nombre': 'Turismo y aerolíneas', 'relacion': 'sector',
     'palabras': ['turismo', 'turistas', 'aerolinea*', 'vuelos', 'pasajeros', 'aeropuerto*', 'hoteles',
                  'ocupacion hotelera', 'controladores aereos', 'airlines', 'air travel'],
     'valores': ['IAG.MC', 'AENA.MC', 'AMS.MC', 'MEL.MC', 'EDR.MC', 'HBX.MC']},
    {'id': 'inmobiliario', 'nombre': 'Inmobiliarias y promotoras', 'relacion': 'sector',
     'palabras': ['vivienda', 'viviendas', 'promotora*', 'socimi*', 'ley de vivienda', 'alquileres',
                  'precio de la vivienda', 'inmobiliario', 'compraventa de viviendas'],
     'valores': ['COL.MC', 'MRL.MC', 'HOME.MC', 'AEDAS.MC', 'MVC.MC', 'ISUR.MC', 'RLIA.MC', 'REN.MC', 'ARM.MC',
                 'CEV.MC', 'MTB.MC', 'LIB.MC', 'UBS.MC', 'NYE.MC']},
    {'id': 'acero', 'nombre': 'Acero y metales', 'relacion': 'sector',
     'palabras': ['acero', 'acero inoxidable', 'niquel', 'siderurgi*', 'steel', 'aranceles al acero'],
     'valores': ['ACX.MC', 'MTS.MC', 'APAM.MC', 'TUB.MC']},
    {'id': 'automocion', 'nombre': 'Automoción', 'relacion': 'sector',
     'palabras': ['automovil*', 'automocion', 'coches', 'vehiculo electrico', 'matriculaciones', 'fabricantes de coches',
                  'carmakers', 'auto tariffs'],
     'valores': ['GEST.MC', 'CIE.MC', 'LGT.MC']},
    {'id': 'farmacia', 'nombre': 'Farmacia y salud', 'relacion': 'sector',
     'palabras': ['farmaceutica*', 'medicamento*', 'farmaco*', 'ensayo clinico', 'fda', 'EMA', 'aemps', 'fase iii',
                  'fase 3', 'vacuna*', 'biotecnologi*', 'plasma', 'drug pricing', 'clinical trial', 'biotech'],
     'valores': ['GRF.MC', 'ROVI.MC', 'ALM.MC', 'PHM.MC', 'FAE.MC', 'ORY.MC', 'RJF.MC', 'ATRY.MC',
                 'AMGN', 'GILD', 'VRTX']},
    {'id': 'telecos', 'nombre': 'Telecomunicaciones', 'relacion': 'sector',
     'palabras': ['telecomunicaciones', 'operadoras', 'telecos', 'fibra optica', '5g', 'torres de telefonia',
                  'espectro', 'telecom'],
     'valores': ['TEF.MC', 'CLNX.MC', 'TMUS']},
    {'id': 'medios', 'nombre': 'Medios y publicidad', 'relacion': 'sector',
     'palabras': ['inversion publicitaria', 'audiencias', 'television', 'publicidad', 'medios de comunicacion'],
     'valores': ['A3M.MC', 'MFEA.MC', 'PRS.MC', 'VOC.MC', 'SQRL.MC']},
    {'id': 'alimentacion', 'nombre': 'Alimentación y distribución', 'relacion': 'sector',
     'palabras': ['supermercados', 'gran consumo', 'alimentacion', 'aceite de oliva', 'distribucion alimentaria',
                  'cesta de la compra'],
     'valores': ['DIA.MC', 'EBRO.MC', 'OLE.MC', 'VIS.MC', 'PVA.MC', 'CCEP.MC', 'RIO.MC', 'NTH.MC', 'EAT.MC']},
    {'id': 'moda', 'nombre': 'Moda y lujo', 'relacion': 'sector',
     'palabras': ['moda', 'textil', 'lujo', 'perfumes', 'ventas de ropa', 'fast fashion'],
     'valores': ['ITX.MC', 'PUIG.MC', 'ADZ.MC', 'NXT.MC']},
    {'id': 'papel', 'nombre': 'Papel y envases', 'relacion': 'sector',
     'palabras': ['celulosa', 'pasta de papel', 'papelera*', 'envases de vidrio'],
     'valores': ['ENC.MC', 'IBG.MC', 'MCM.MC', 'VID.MC']},
    {'id': 'ingenieria', 'nombre': 'Ingeniería e industria', 'relacion': 'sector',
     'palabras': ['ingenieria', 'bienes de equipo', 'maquina herramienta'],
     'valores': ['TRE.MC', 'MDF.MC', 'DOM.MC', 'ENO.MC', 'ART.MC', 'NEA.MC', 'AZK.MC', 'AI.MC', 'TSK.MC',
                 'IZER.MC', 'EZE.MC']},
    {'id': 'seguridad', 'nombre': 'Seguridad privada', 'relacion': 'sector',
     'palabras': ['seguridad privada', 'alarmas', 'transporte de fondos'],
     'valores': ['PSG.MC', 'CASH.MC']},
    {'id': 'juego', 'nombre': 'Juego y apuestas', 'relacion': 'sector',
     'palabras': ['juego online', 'apuestas', 'casinos', 'ley del juego', 'gambling'],
     'valores': ['CIRSA.MC']},
    {'id': 'uranio', 'nombre': 'Uranio', 'relacion': 'sector',
     'palabras': ['uranio', 'uranium'],
     'valores': ['BKY.MC']},
    {'id': 'chips', 'nombre': 'Semiconductores', 'relacion': 'sector',
     'palabras': ['chips', 'semiconductor*', 'chipmaker*', 'export controls', 'controles de exportacion', 'tsmc',
                  'foundry', 'ai chips', 'gpu', 'gpus', 'dram', 'nand', 'lithography', 'euv', 'microchips',
                  'fabricantes de chips', 'chip stocks', 'memory prices'],
     'valores': ['NVDA', 'AMD', 'AVGO', 'MU', 'INTC', 'QCOM', 'TXN', 'ADI', 'MRVL', 'ARM', 'ASML', 'AMAT',
                 'LRCX', 'KLAC']},
    {'id': 'ia', 'nombre': 'Inteligencia artificial y nube', 'relacion': 'sector',
     'palabras': ['inteligencia artificial', 'artificial intelligence', 'openai', 'anthropic', 'hyperscaler*',
                  'centros de datos', 'data centers', 'data center', 'ai spending', 'ai capex', 'ai bubble',
                  'burbuja de la ia', 'cloud computing', 'gasto en ia'],
     'valores': ['NVDA', 'MSFT', 'GOOGL', 'AMZN', 'META', 'AVGO', 'PLTR', 'AMD', 'MU']},
    {'id': 'ciberseguridad', 'nombre': 'Ciberseguridad', 'relacion': 'sector',
     # un ciberataque a otros suele traer más negocio a las empresas de seguridad
     'sector': {'accidente': 1},
     'palabras': ['ciberseguridad', 'cybersecurity', 'ransomware', 'ciberataque*', 'cyberattack*', 'data breach'],
     'valores': ['PANW', 'CRWD', 'FTNT']},
    {'id': 'consumo_eeuu', 'nombre': 'Consumo en EE. UU.', 'relacion': 'sector',
     'palabras': ['retail sales', 'consumer spending', 'black friday', 'holiday sales', 'retailers',
                  'consumer confidence'],
     'valores': ['WMT', 'COST', 'AMZN', 'PEP', 'PDD', 'SHOP']},
    {'id': 'coche_electrico', 'nombre': 'Coche eléctrico', 'relacion': 'sector',
     'palabras': ['electric vehicles', 'electric vehicle', 'ev sales', 'ev tax credit', 'coche electrico',
                  'coches electricos', 'byd'],
     'valores': ['TSLA']},
]

# ----------------------------------------------------------- Factores macro
# Cuando el factor SUBE, a cada valor le afecta con ese signo (y al revés si baja).
FACTORES = [
    {'id': 'tipos', 'nombre': 'Tipos de interés',
     'palabras': ['tipos de interes', 'tipos', 'bce', 'fed', 'reserva federal', 'interest rates', 'rates', 'ecb',
                  'federal reserve'],
     'sube': ['sube los tipos', 'subida de tipos', 'subidas de tipos', 'sube tipos', 'subira los tipos',
              'eleva los tipos', 'endurece', 'rate hike', 'rate hikes', 'raises rates', 'hikes rates',
              'raise rates', 'hawkish', 'alza de tipos'],
     'baja': ['baja los tipos', 'bajada de tipos', 'bajadas de tipos', 'recorte de tipos', 'recortes de tipos',
              'recorta los tipos', 'rebaja los tipos', 'rebaja de tipos', 'bajara los tipos', 'rate cut',
              'rate cuts', 'cuts rates', 'cut rates', 'lowers rates', 'dovish'],
     'efecto': {'SAN.MC': 1, 'BBVA.MC': 1, 'CABK.MC': 1, 'SAB.MC': 1, 'BKT.MC': 1, 'UNI.MC': 1, 'MAP.MC': 1,
                'COL.MC': -1, 'MRL.MC': -1, 'CLNX.MC': -1, 'IBE.MC': -1, 'ELE.MC': -1, 'RED.MC': -1,
                'ENG.MC': -1, 'SLR.MC': -1, 'ANE.MC': -1, 'GRE.MC': -1, 'HOME.MC': -1, 'AEDAS.MC': -1,
                'MVC.MC': -1}},
    {'id': 'petroleo', 'nombre': 'Precio del petróleo',
     'palabras': ['petroleo', 'brent', 'crudo', 'barril', 'oil', 'crude'],
     'sube': ['se dispara', 'sube', 'repunta', 'escala', 'maximos', 'se encarece', 'a el alza', 'surges', 'soars', 'jumps',
              'rallies', 'spikes', 'climbs', 'rises', 'surge', 'soar', 'jump', 'rally', 'spike', 'climb', 'rise'],
     'baja': ['se desploma', 'cae', 'baja', 'se hunde', 'minimos', 'se abarata', 'a la baja', 'plunges', 'tumbles', 'slumps',
              'sinks', 'drops', 'falls', 'slides', 'plunge', 'tumble', 'slump', 'sink', 'drop', 'fall', 'slide'],
     'efecto': {'REP.MC': 1, 'TRE.MC': 1, 'TUB.MC': 1, 'IAG.MC': -1}},
    {'id': 'aranceles', 'nombre': 'Aranceles',
     'palabras': ['arancel', 'aranceles', 'tariff', 'tariffs', 'guerra comercial', 'trade war'],
     'sube': ['impone', 'impondra', 'anuncia', 'nuevos aranceles', 'sube los aranceles', 'eleva los aranceles',
              'amenaza', 'amenaza con', 'amenaza con nuevos', 'imposes', 'impose', 'new tariffs',
              'raises tariffs', 'threatens', 'threatens to impose', 'hikes tariffs', 'slaps'],
     'baja': ['retira', 'suspende', 'rebaja los aranceles', 'elimina', 'pausa', 'acuerdo comercial', 'tregua',
              'exencion', 'lifts tariffs', 'cuts tariffs', 'pauses', 'trade deal', 'truce', 'exempt*',
              'rolls back'],
     'efecto': {'ACX.MC': -1, 'MTS.MC': -1, 'APAM.MC': -1, 'GEST.MC': -1, 'CIE.MC': -1, 'ITX.MC': -1,
                'GRF.MC': -1, 'VIS.MC': -1, 'OLE.MC': -1, 'AAPL': -1, 'NVDA': -1, 'TSLA': -1, 'WMT': -1,
                'COST': -1, 'PDD': -1, 'AMD': -1, 'MU': -1, 'QCOM': -1}},
]

# ------------------------------------------------------------------- Reglas
# clase: 'sujeto'  = la empresa que va ANTES de la frase es la afectada (Talgo se adjudica…)
#        'objeto'  = la empresa que va DESPUÉS de la frase es la afectada (Renfe adjudica a Talgo…)
#        'libre'   = vale cualquier empresa del titular
# rivales: efecto sobre los competidores (−1 les perjudica, 0 nada, 1 igual signo).
REGLAS: list[dict] = []


def R(tipo, nombre, signo, peso, clase='libre', es=(), en=(), rivales=0, horizonte=3, ya=False, antes=None,
      con=None):
    r = {'tipo': tipo, 'nombre': nombre, 'signo': signo, 'peso': peso, 'clase': clase,
         'es': list(es), 'en': list(en), 'rivales': rivales, 'horizonte': horizonte, 'ya': ya}
    if antes:  # en reglas 'objeto': qué le pasa a la empresa que va ANTES de la frase
        r['antes'] = {'tipo': antes[0], 'nombre': antes[1], 'signo': antes[2]}
    if con:    # la regla solo vale si el titular trae alguna de las MARCAS de ese grupo
        r['con'] = con
    REGLAS.append(r)


R('contrato_ganado', 'Contrato o pedido conseguido', 1, 1.0, 'sujeto', rivales=-1,
  es=['se adjudica', 'se adjudico', 'se ha adjudicado', 'se adjudican', 'gana _ contrato', 'gana _ concurso',
      'gana _ licitacion', 'gana _ pedido', 'gana _ adjudicacion', 'logra _ contrato', 'logra _ pedido',
      'consigue _ contrato', 'consigue _ pedido', 'se hace con _ contrato', 'se hace con _ pedido',
      'se lleva _ contrato', 'firma _ contrato', 'cierra _ contrato', 'cierra _ pedido', 'obtiene _ contrato',
      'obtiene _ pedido', 'recibe _ pedido', 'resulta adjudicataria', 'adjudicataria', 'se impone en _ concurso',
      'suministrara', 'construira', 'fabricara', 'se encargara de', 'contrato millonario', 'macrocontrato',
      'macro contrato', 'megacontrato', 'nuevo contrato', 'pedido record', 'renueva _ contrato',
      'amplia _ contrato', 'se asegura _ contrato', 'gana _ puja', 'adjudicarse', 'tras ganar _ contrato',
      'tras lograr _ contrato', 'tras firmar _ contrato', 'tras cerrar _ contrato', 'se hace con',
      'logra _ adjudicacion', 'entra en _ con _ contrato', 'gana a', 'se impone a', 'arrebata a',
      'adjudicacion de _ contrato', 'la adjudicacion de', 'firma de _ contrato', 'formalizacion de _ contrato',
      'ha resultado adjudicataria', 'ha sido adjudicataria', 'le ha sido adjudicado', 'gana _ concesion',
      'logra _ concesion', 'se adjudica _ concesion', 'adjudicacion de _ pedido', 'nuevo pedido'],
  en=['wins _ contract', 'wins _ order', 'wins _ deal', 'wins _ bid', 'awarded _ contract', 'secures _ contract',
      'secures _ order', 'secures _ deal', 'lands _ contract', 'lands _ deal', 'lands _ order', 'signs _ deal',
      'signs _ agreement', 'signs _ contract', 'inks _ deal', 'strikes _ deal', 'selected to', 'chosen to',
      'to supply', 'supply deal', 'multiyear deal', 'multi year deal'])
R('contrato_ganado', 'Contrato o pedido conseguido', 1, 1.0, 'objeto', rivales=-1,
  es=['adjudica a', 'adjudico a', 'adjudican a', 'adjudicara a', 'adjudicado a', 'adjudicada a',
      'adjudicacion a', 'encarga a', 'elige a', 'selecciona a', 'contrata a', 'otorga a', 'confia a',
      'compra a', 'comprara a', 'encargo a', 'pedido a', 'contrato a', 'contrato para', 'se decanta por'],
  en=['awards', 'awarded to', 'picks', 'selects', 'chooses', 'taps', 'contract to', 'order to', 'deal with',
      'partnership with', 'partners with', 'teams up with', 'to buy _ from'])
R('contrato_pendiente', 'Concurso o contrato pendiente', 0, 0.8, 'libre', rivales=0, horizonte=5,
  es=['opta a', 'optan a', 'optaba* a', 'aspira a', 'aspiran a', 'puja por', 'pujan por', 'pujara por',
      'compite por', 'compiten por', 'se disputan', 'se disputa', 'disputan', 'licita', 'licitara', 'licitacion',
      'saca a concurso', 'sacara a concurso', 'lanza _ concurso', 'concurso para', 'finalista', 'finalistas',
      'favorita para', 'favorito para', 'favoritas para', 'presenta oferta', 'presentan oferta*',
      'pendiente de adjudicacion', 'adjudicara', 'recta final', 'ultima fase del concurso', 'ofertas para',
      'se juega', 'se juegan', 'en liza', 'candidata*', 'candidato a', 'precalificad*', 'pugna*',
      'apunta a _ contrato', 'apunta a _ pedido', 'a por _ contrato', 'opta a', 'en la carrera por',
      'ultima _ contrato', 'negocia _ contrato', 'negocia _ pedido', 'cerca de _ contrato',
      'pasa a la final', 'a la final por', 'pasa el corte', 'preseleccionad*', 'en la final'],
  en=['bids for', 'bidding for', 'vying for', 'shortlisted', 'frontrunner', 'tender for', 'competing for',
      'in the running', 'finalist', 'finalists', 'in talks to', 'in talks with', 'nears deal', 'close to deal'])
R('contrato_perdido', 'Contrato perdido o anulado', -1, 1.0, 'sujeto', rivales=-1,
  es=['pierde _ contrato', 'pierde _ concurso', 'pierde _ pedido', 'pierde _ licitacion', 'se queda sin',
      'queda fuera', 'quedan fuera', 'excluida', 'excluido', 'descartada', 'descartado', 'renuncia a',
      'se retira de', 'no optara', 'penalizacion*', 'retraso* en la entrega', 'retrasos'],
  en=['loses _ contract', 'loses _ bid', 'loses _ order', 'dropped from', 'withdraws from', 'pulls out of'])
R('contrato_perdido', 'Contrato perdido o anulado', -1, 1.0, 'objeto', rivales=-1,
  es=['excluye a', 'deja fuera a', 'rescinde _ contrato', 'cancela _ contrato', 'cancela _ pedido',
      'anula _ contrato', 'anula _ adjudicacion', 'resuelve _ contrato', 'en detrimento de', 'deja sin'],
  en=['cancels _ contract', 'cancels _ order', 'terminates _ contract', 'drops', 'beats out', 'over rival',
      'ahead of', 'snubs'])
R('opa', 'OPA o compra de la empresa', 1, 1.0, 'objeto', rivales=0, horizonte=5,
  antes=('compra_empresa', 'Compra otra empresa', 0),
  es=['opa sobre', 'opa por', 'opa a', 'oferta por', 'oferta sobre', 'oferta de compra por', 'compra de',
      'adquisicion de', 'hacerse con', 'toma de control de', 'interes por', 'interesado en', 'interesada en',
      'tantea _ compra de', 'negocia _ compra de', 'estudia _ compra de', 'ultima _ compra de',
      'exclusion de bolsa de', 'excluir de bolsa a', 'lanza _ opa sobre', 'lanza _ opa por', 'comprar'],
  en=['takeover of', 'bid for', 'offer for', 'to acquire', 'acquires', 'acquisition of', 'to buy', 'buys',
      'buyout of', 'take private', 'takeover bid for', 'merger with', 'in talks to buy', 'in talks to acquire'])
R('opa', 'OPA o compra de la empresa', 1, 0.8, 'libre', rivales=0, horizonte=5,
  es=['opa', 'opas', 'contraopa', 'oferta publica de adquisicion', 'fusion', 'se fusiona*', 'fusionarse',
      'absorcion', 'recibe _ oferta', 'recibe _ ofertas', 'pretendiente*'],
  en=['takeover', 'buyout', 'merger', 'takeover target', 'receives _ offer', 'takeover interest'])
R('resultados_buenos', 'Resultados mejores', 1, 0.9, 'sujeto',
  es=['gana un _ % mas', 'gano un _ % mas', 'gana _ millones', 'gano _ millones', 'beneficio record',
      'resultados record', 'dispara _ beneficio*', 'eleva _ beneficio*', 'aumenta _ beneficio*',
      'mejora _ beneficio*', 'duplica _ beneficio*', 'triplica _ beneficio*', 'multiplica _ beneficio*',
      'incrementa _ beneficio*', 'bate _ previsiones', 'supera _ previsiones', 'supera _ expectativas',
      'mejora _ previsiones', 'eleva _ previsiones', 'eleva _ objetivos', 'eleva _ guia', 'mejora _ guia',
      'mejora _ objetivos', 'revisa al alza', 'eleva _ dividendo', 'sube _ dividendo', 'aumenta _ dividendo',
      'dividendo extraordinario', 'reduce _ perdidas', 'recorta _ perdidas', 'vuelve a beneficios',
      'sale de perdidas', 'vuelve a ganar', 'ventas record', 'ingresos record', 'cartera record',
      'cartera de pedidos record', 'crece un _ %', 'aumenta _ ventas', 'eleva _ ventas', 'eleva _ ingresos',
      'gana _ % mas', 'beneficio _ % mas', 'beneficio crece', 'beneficio sube', 'adelanta _ objetivos',
      'cumple _ objetivos'],
  en=['beats estimates', 'tops estimates', 'beats expectations', 'tops expectations', 'beats forecasts',
      'raises guidance', 'raises forecast', 'raises outlook', 'lifts forecast', 'lifts guidance', 'record revenue',
      'record profit', 'record sales', 'profit jumps', 'profit surges', 'profit rises', 'profit soars',
      'earnings beat', 'strong earnings', 'strong results', 'blowout', 'boosts dividend', 'hikes dividend',
      'raises dividend', 'revenue jumps', 'revenue surges', 'sales surge', 'sales jump', 'upbeat forecast',
      'strong guidance', 'strong forecast', 'beat on'])
R('resultados_malos', 'Resultados peores', -1, 0.9, 'sujeto',
  es=['pierde _ millones', 'perdio _ millones', 'entra en perdidas', 'perdidas de', 'reduce _ beneficio*',
      'recorta _ beneficio*', 'cae _ beneficio*', 'baja _ beneficio*', 'gana un _ % menos', 'gano un _ % menos',
      'gana _ % menos', 'beneficio cae', 'beneficio baja', 'beneficio se desploma', 'desploma _ beneficio*',
      'hunde _ beneficio*', 'rebaja _ previsiones', 'recorta _ previsiones', 'rebaja _ objetivos',
      'recorta _ objetivos', 'rebaja _ guia', 'revisa a la baja', 'profit warning', 'incumple _ previsiones',
      'no cumplira', 'decepciona', 'decepcionan', 'suspende _ dividendo', 'recorta _ dividendo',
      'cancela _ dividendo', 'elimina _ dividendo', 'amplia _ perdidas', 'dispara _ perdidas',
      'eleva _ perdidas', 'aumenta _ perdidas', 'triplica _ perdidas', 'duplica _ perdidas', 'numeros rojos',
      'caen _ ventas', 'bajan _ ventas', 'reduce _ ventas', 'peores resultados', 'provisiona', 'deterioro de'],
  en=['misses estimates', 'misses expectations', 'misses forecasts', 'cuts guidance', 'cuts forecast',
      'cuts outlook', 'lowers guidance', 'lowers forecast', 'lowers outlook', 'profit warning', 'profit falls',
      'profit drops', 'profit plunges', 'profit slumps', 'earnings miss', 'weak guidance', 'weak forecast',
      'weak outlook', 'disappointing', 'disappoints', 'cuts dividend', 'suspends dividend', 'posts loss',
      'swings to loss', 'warns on profit', 'issues profit warning', 'revenue falls', 'revenue misses', 'sales fall', 'sales drop', 'sales slump',
      'soft guidance', 'slashes forecast', 'slashes outlook'])
R('recomendacion_mejora', 'Mejora de recomendación', 1, 0.7, 'objeto',
  es=['eleva _ precio objetivo de', 'sube _ precio objetivo de', 'mejora _ precio objetivo de',
      'mejora _ recomendacion de', 'mejora _ recomendacion sobre', 'eleva _ recomendacion de',
      'sube _ recomendacion de', 'recomienda comprar', 'aconseja comprar', 'sobrepondera', 'sobreponderar',
      'inicia _ cobertura de', 'mejora _ consejo sobre', 'mejora _ valoracion de', 'eleva _ valoracion de',
      'mejora _ calificacion de', 'eleva _ calificacion de', 'sube _ calificacion de'],
  en=['upgrades', 'upgrade', 'raises price target on', 'raises _ target on', 'lifts price target on',
      'boosts price target on', 'bullish on', 'initiates _ buy', 'reiterates buy', 'top pick', 'buy rating on',
      'overweight on', 'outperform on'])
# Frases que cualquiera puede decir (un directivo de la propia empresa, un cliente…): solo
# cuentan como recomendación si el titular nombra a un analista o a una casa de análisis.
# En el histórico, sin analista nombrado el precio no se movió (+0,02 % el día de la noticia,
# 22 casos); con las reglas ya limpias, +1,07 % entre el día de la noticia y el siguiente
# (45 casos).
R('recomendacion_mejora', 'Mejora de recomendación', 1, 0.7, 'objeto', con='analista',
  es=['alaba a', 'apuesta por', 'se decanta por', 'prefiere a', 'favoritas', 'mejora a', 'eleva a',
      'potencial a', 've potencial en', 've _ potencial en', 'da potencial a', 'confia en'])
R('recomendacion_mejora', 'Mejora de recomendación', 1, 0.7, 'sujeto',
  es=['precio objetivo _ al alza', 'recibe _ mejora', 'consejo de compra', 'a sobreponderar'],
  en=['upgraded', 'price target raised', 'gets upgrade', 'target raised', 'upgraded to buy',
      'upgraded to overweight', 'upgraded to outperform'])
R('recomendacion_mejora', 'Mejora de recomendación', 1, 0.7, 'sujeto', con='analista',
  es=['potencial del _ %', 'potencial de revalorizacion', 'a comprar'])
R('recomendacion_rebaja', 'Rebaja de recomendación', -1, 0.7, 'objeto',
  es=['rebaja _ precio objetivo de', 'recorta _ precio objetivo de', 'baja _ precio objetivo de',
      'reduce _ precio objetivo de', 'rebaja _ recomendacion de', 'rebaja _ recomendacion sobre',
      'recorta _ recomendacion de', 'baja _ recomendacion de', 'recomienda vender', 'aconseja vender',
      'infrapondera', 'infraponderar', 'recorta _ valoracion de', 'rebaja _ valoracion de',
      'rebaja _ consejo sobre', 'rebaja _ calificacion de', 'recorta _ calificacion de',
      'baja _ calificacion de'],
  en=['downgrades', 'downgrade', 'cuts price target on', 'lowers price target on', 'cuts _ target on',
      'bearish on', 'sell rating on', 'underweight on', 'underperform on'])
R('recomendacion_rebaja', 'Rebaja de recomendación', -1, 0.7, 'objeto', con='analista',
  es=['descarta a', 'rebaja a'])
R('recomendacion_rebaja', 'Rebaja de recomendación', -1, 0.7, 'sujeto',
  es=['precio objetivo _ a la baja', 'recibe _ rebaja', 'a infraponderar'],
  en=['downgraded', 'price target cut', 'target cut', 'downgraded to sell', 'downgraded to neutral',
      'downgraded to underweight', 'downgraded to hold'])
R('recomendacion_rebaja', 'Rebaja de recomendación', -1, 0.7, 'sujeto', con='analista',
  es=['a vender', 'sobrevalorada', 'sobrevalorado'])
R('sancion', 'Sanción, demanda o investigación', -1, 0.9, 'objeto',
  es=['multa a', 'multan a', 'sanciona a', 'sancionan a', 'expedienta a', 'penaliza a', 'reclama a',
      'demanda a', 'denuncia a', 'acusa a', 'investiga a', 'imputa a', 'condena a', 'multa de _ a',
      'sancion de _ a', 'sancion a', 'multa para', 'sancion para'],
  en=['fines', 'sues', 'probes', 'investigates', 'charges', 'accuses', 'raids', 'penalizes'])
R('sancion', 'Sanción, demanda o investigación', -1, 0.8, 'libre',
  es=['multa', 'multas', 'multada', 'multado', 'sancion', 'sanciones', 'sancionada', 'sancionado', 'expediente',
      'expedienta', 'investiga a', 'investigacion a', 'investigacion sobre', 'investigada', 'imputa*',
      'imputad*', 'querella', 'demanda a', 'demanda contra', 'demandan a', 'demandada', 'condena a', 'condenada',
      'condenado', 'fraude', 'soborno*', 'corrupcion', 'blanqueo', 'registra _ sede', 'registro en _ sede',
      'hacienda reclama', 'inspeccion', 'cartel', 'juicio contra', 'acusa a', 'denuncia a', 'denuncia contra'],
  en=['fined', 'fine', 'fines', 'lawsuit', 'sues', 'sued', 'probe', 'probes', 'investigation', 'investigates',
      'antitrust', 'indicted', 'charged', 'subpoena', 'fraud', 'penalty', 'accused', 'class action', 'raided'])
R('legal_favorable', 'Aprobación o fallo favorable', 1, 0.8, 'libre',
  es=['archiva', 'absuelve', 'absuelta', 'absuelto', 'gana _ juicio', 'gana _ arbitraje', 'gana _ laudo',
      'laudo favorable', 'anula _ multa', 'anula _ sancion', 'luz verde', 'recibe _ aprobacion',
      'obtiene _ aprobacion', 'obtiene _ autorizacion', 'logra _ autorizacion', 'logra _ aprobacion',
      'fda aprueba', 'EMA aprueba', 'EMA recomienda', 'aprueba _ farmaco', 'aprueba _ medicamento',
      'aprobacion de la fda', 'resultados positivos', 'exito en _ ensayo', 'supera _ ensayo',
      'cumple _ objetivo primario', 'da la razon a', 'sentencia favorable', 'gana _ recurso', 'visto bueno',
      'datos positivos', 'respuesta de el _ %'],
  en=['approves', 'wins ruling', 'wins case', 'wins appeal', 'positive results', 'meets primary endpoint',
      'fda approves', 'green light', 'greenlights', 'wins approval', 'gets approval', 'receives approval',
      'approved by', 'wins clearance', 'gets clearance'])
R('regulatorio_negativo', 'Rechazo o revés regulatorio', -1, 0.8, 'libre',
  es=['rechaza', 'veta', 'bloquea', 'prohibe', 'deniega', 'no autoriza', 'tumba', 'fracasa _ ensayo',
      'no cumple _ objetivo', 'resultados negativos', 'suspende _ ensayo', 'paraliza', 'retira _ licencia',
      'revoca', 'fda rechaza', 'veto a'],
  en=['rejects', 'blocks', 'bans', 'denies', 'fails', 'failed trial', 'misses primary endpoint', 'halts',
      'halted', 'rejected', 'blocked', 'banned', 'clinical hold', 'setback'])
R('operacion_frustrada', 'Operación frustrada', -1, 0.8, 'libre',
  es=['colapso de la fusion', 'fracasa _ fusion', 'fracasa _ opa', 'fracasa _ compra', 'fracaso de _ fusion',
      'se rompen _ negociaciones', 'rompe _ negociaciones', 'retira _ opa', 'retira _ oferta',
      'renuncia a _ compra', 'renuncia a _ opa', 'descarta _ opa', 'descarta _ compra', 'descarta _ fusion',
      'cancela _ fusion', 'cancela _ compra', 'se cae _ operacion', 'ruptura de _ negociaciones'],
  en=['talks fail', 'talks collapse', 'talks collapsed', 'calls off', 'called off', 'scraps', 'abandons',
      'walks away', 'deal collapses', 'merger collapses', 'collapse of _ merger', 'drops bid',
      'withdraws offer', 'withdraws bid', 'ends talks', 'terminates _ deal', 'terminates _ merger'])
R('accidente', 'Accidente o incidente grave', -1, 0.9, 'libre', rivales=0,
  es=['accidente', 'accidentes', 'descarrila*', 'descarrilamiento*', 'siniestro', 'incendio', 'explosion',
      'ciberataque', 'hackeo', 'averia', 'averias', 'apagon', 'fuga', 'vertido', 'colision', 'choque', 'muertos',
      'heridos', 'fallecidos', 'victimas', 'caida del sistema', 'retirada de producto', 'retira del mercado',
      'alerta sanitaria', 'brote', 'tragedia', 'catastrofe', 'se estrella', 'fallo de seguridad'],
  en=['crash', 'crashes', 'derail*', 'accident', 'explosion', 'fire', 'cyberattack', 'hack', 'hacked', 'outage',
      'data breach', 'recall', 'recalls', 'spill', 'deadly', 'grounded', 'grounding'])
R('laboral', 'Huelga o recorte de plantilla', -1, 0.4, 'libre',
  es=['huelga', 'huelgas', 'paros', 'ERE', 'ERTE', 'despidos', 'despedira', 'despide a', 'recorte de plantilla',
      'cierre de _ planta', 'cierra _ planta', 'cierre de _ fabrica', 'cierra _ fabrica'],
  en=['on strike', 'go on strike', 'goes on strike', 'strike action', 'workers strike', 'pilots strike',
      'strike over', 'strike vote', 'walkout', 'layoffs', 'job cuts', 'plant closure', 'to lay off', 'cuts jobs'])
R('ampliacion', 'Ampliación de capital o venta de acciones', -1, 0.9, 'libre',
  es=['ampliacion de capital', 'amplia capital', 'ampliara capital', 'ampliar capital', 'colocacion acelerada',
      'coloca un _ %', 'vende un _ %', 'emision de convertibles', 'bonos convertibles', 'dilucion',
      'vende _ acciones', 'venta de un _ %', 'se desprende de un _ %', 'reduce _ participacion',
      'sale del capital', 'vende _ participacion', 'posicion corta', 'posiciones cortas',
      'eleva _ apuesta bajista'],
  en=['share sale', 'stock offering', 'secondary offering', 'convertible notes', 'dilution', 'sells stake',
      'cuts stake', 'short position', 'short seller', 'short sellers', 'to raise capital', 'equity raise',
      'insider selling', 'sells shares'])
R('bajistas', 'Apuestas bajistas contra el valor', -1, 0.7, 'libre',
  es=['bajistas elevan', 'los bajistas', 'apuesta contra', 'apuestan contra', 'apuesta bajista',
      'apuestas bajistas', 'ataque bajista', 'fondos bajistas', 'posiciones bajistas', 'cortos contra',
      'se ponen cortos'],
  en=['short sellers', 'short seller', 'short interest', 'bets against', 'betting against', 'short report'])
R('regulatorio_negativo', 'Rechazo o revés regulatorio', -1, 0.7, 'libre',
  es=['impuesto a', 'impuestazo', 'gravamen', 'nuevo impuesto', 'sube el impuesto', 'tasa a', 'tope a',
      'limite a', 'recorte de la retribucion', 'intervencion del gobierno', 'intervencion del estado',
      'intervencion del regulador'],
  en=['windfall tax', 'new tax on', 'tax on', 'price cap', 'crackdown on'])
R('recompra', 'Recompra de acciones o entrada de inversores', 1, 0.7, 'libre',
  es=['recompra de acciones', 'programa de recompra', 'recomprara', 'recompra', 'amortiza acciones',
      'amortizara acciones', 'eleva _ participacion', 'aumenta _ participacion', 'entra en _ capital',
      'toma _ participacion', 'compra un _ % de', 'aflora un', 'refuerza _ posicion', 'compra acciones',
      'consejeros compran', 'toma un _ %', 'supera el _ % de'],
  en=['buyback', 'share repurchase', 'repurchase program', 'raises stake', 'takes stake', 'builds stake',
      'insider buying', 'boosts stake', 'buys shares'])
R('insolvencia', 'Problemas graves de deuda', -1, 1.0, 'libre', horizonte=5,
  es=['concurso de acreedores', 'preconcurso', 'quiebra', 'suspension de pagos', 'impago', 'impagos',
      'reestructuracion de deuda', 'reestructurar _ deuda', 'no puede pagar', 'rescate', 'al borde de la quiebra', 'al borde del concurso',
      'al borde del preconcurso', 'al borde del colapso', 'al borde del abismo', 'al borde de la bancarrota',
      'al borde de la liquidacion', 'al borde de la insolvencia',
      'causa de disolucion', 'liquidacion'],
  en=['bankruptcy', 'chapter 11', 'insolvency', 'default', 'going concern', 'debt restructuring', 'bailout'])
R('indice_entra', 'Entrada en un índice', 1, 0.7, 'libre',
  es=['entra en el ibex', 'entrara en el ibex', 'se incorpora al ibex', 'entrada en el ibex',
      'candidata al ibex', 'vuelve al ibex', 'debuta en el ibex', 'incorporacion al ibex'],
  en=['joins s&p 500', 'added to the s&p 500', 'added to the nasdaq 100', 'to join the s&p 500',
      'joins nasdaq 100', 'to join nasdaq 100'])
R('indice_sale', 'Salida de un índice', -1, 0.7, 'libre',
  es=['sale del ibex', 'saldra del ibex', 'expulsada del ibex', 'salida del ibex', 'abandona el ibex',
      'fuera del ibex'],
  en=['removed from the s&p 500', 'dropped from the s&p 500', 'removed from the nasdaq 100'])
R('directiva', 'Cambio en la dirección', 0, 0.4, 'libre',
  es=['dimite', 'dimision', 'destituye', 'destituido', 'cesa a', 'cese de', 'nombra consejero delegado',
      'nuevo consejero delegado', 'nueva consejera delegada', 'nuevo ceo', 'nueva ceo', 'relevo en',
      'nuevo presidente', 'nueva presidenta', 'sale el', 'deja la presidencia'],
  en=['ceo resigns', 'steps down', 'ousted', 'names new ceo', 'new ceo', 'ceo to leave', 'ceo departs',
      'fires ceo'])
R('negocio', 'Acuerdo, inversión o lanzamiento', 1, 0.4, 'sujeto',
  es=['lanza', 'presenta su', 'acuerdo con', 'alianza con', 'se alia con', 'firma _ acuerdo',
      'acuerdo estrategico', 'desembarca en', 'abre _ fabrica', 'invertira', 'inversion de _ millones',
      'compra la', 'compra el', 'adquiere', 'cierra _ compra', 'completa _ compra', 'sale a bolsa',
      'salida a bolsa', 'saca a bolsa', 'salir a bolsa', 'vende _ por _ millones', 'desinvierte',
      'refinancia', 'refinanciacion de'],
  en=['launches', 'unveils', 'partnership', 'expands into', 'to invest', 'invests', 'opens new', 'rolls out',
      'debuts', 'announces new'])
# Movimientos que YA han ocurrido (no son previsión, pero explican el día)
R('ya_sube', 'Ya está subiendo con fuerza', 1, 0.5, 'sujeto', ya=True, horizonte=2,
  es=['se dispara', 'se disparan', 'sube un', 'suben un', 'rebota', 'escala', 'vuela en bolsa',
      'lidera las subidas', 'lidera el ibex', 'maximos historicos', 'maximo historico', 'maximos',
      'se revaloriza', 'repunta', 'avanza un', 'gana un _ % en bolsa', 'tira del ibex', 'la mas alcista',
      'el mas alcista', 'brilla', 'sube mas de'],
  en=['soars', 'surges', 'jumps', 'rallies', 'shares rise', 'stock rises', 'spikes', 'climbs', 'record high',
      'all time high', 'skyrockets', 'pops', 'shares jump', 'stock jumps', 'shares surge', 'stock surges',
      'shares soar', 'stock soars', 'rose', 'jumped', 'surged', 'soared', 'rallied', 'climbed', 'rally',
      'jump', 'surge', 'soar'])
R('ya_sube', 'Ya está subiendo con fuerza', 1, 0.5, 'objeto', ya=True, horizonte=2,
  es=['impulsa _ acciones de', 'dispara _ acciones de', 'dispara a', 'impulsa a', 'catapulta a', 'da alas a',
      'hace volar a'],
  en=['lifts shares of', 'boosts shares of'])
R('ya_baja', 'Ya está cayendo con fuerza', -1, 0.5, 'sujeto', ya=True, horizonte=2,
  es=['se desploma', 'se desploman', 'se hunde', 'se hunden', 'cae un', 'caen un', 'pierde un _ % en bolsa',
      'lidera las caidas', 'minimos', 'se deja un', 'retrocede un', 'baja un', 'lastra al ibex', 'farolillo rojo',
      'la mas bajista', 'el mas bajista', 'castigo en bolsa', 'cae mas de', 'se derrumba'],
  en=['plunges', 'tumbles', 'sinks', 'slumps', 'shares fall', 'stock falls', 'stock drops', 'shares drop',
      'slides', 'craters', 'shares tumble', 'stock tumbles', 'shares plunge', 'stock plunges',
      'shares sink', 'stock sinks', 'sell off', 'selloff', 'fell', 'dropped', 'plunged', 'tumbled', 'slumped',
      'sank', 'slid', 'erase _ gains', 'erases _ gains', 'wipes out', 'shares dive', 'stock dives', 'fall',
      'drop', 'plunge', 'tumble', 'sink', 'slide'])
R('ya_baja', 'Ya está cayendo con fuerza', -1, 0.5, 'objeto', ya=True, horizonte=2,
  es=['hunde a', 'tumba a', 'desploma a', 'castiga a', 'lastra a', 'hunde _ acciones de', 'tumba _ acciones de'],
  en=['drags down', 'weighs on', 'hits shares of'])

# Conectores que señalan al perdedor: la empresa que viene justo después.
PERDEDOR = ['frente a', 'en detrimento de', 'se impone a', 'arrebata a', 'gana a', 'por delante de', 'bate a',
            'supera a', 'deja fuera a', 'excluye a', 'descarta a', 'deja sin', 'over', 'beats', 'beating',
            'ahead of', 'instead of', 'en lugar de', 'y no a', 'en vez de', 'en sustitucion de', 'sustituye a',
            'reemplaza a', 'releva a', 'sustituira a', 'replaces', 'replacing']

# Marcas que piden algunas reglas (campo 'con'). 'analista': casas de análisis, bancos de
# inversión y palabras del oficio. La marca no vale si es el nombre de la propia empresa
# de la que se habla ("el presidente del Sabadell ve potencial en la acción").
MARCAS = {
    'analista': ['analistas', 'analista', 'expertos', 'broker', 'brokers', 'consenso', 'recomendacion',
                 'recomendaciones', 'precio objetivo', 'firma de analisis', 'casa de analisis',
                 'casas de analisis', 'banco de inversion', 'bancos de inversion', 'las firmas', 'gestoras',
                 'jpmorgan', 'jp morgan', 'goldman', 'morgan stanley', 'citi', 'citigroup', 'ubs', 'barclays',
                 'deutsche', 'bofa', 'bank of america', 'hsbc', 'jefferies', 'berenberg', 'kepler', 'bernstein',
                 'alantra', 'oddo', 'exane', 'bnp', 'societe generale', 'rbc', 'bestinver', 'gaesco',
                 'intermoney', 'mirabaud', 'xtb', 'credit suisse', 'renta 4', 'bankinter', 'alphavalue',
                 'morningstar', 'moody', 'fitch', 'singular bank', 'norbolsa', 'mediobanca', 'stifel',
                 'natixis', 'santander cib', 'caixabank bpi', 'sabadell analisis'],
}

# Palabras que dejan el hecho en "posible": todavía no ha pasado. En el histórico el precio
# reacciona igual a lo posible que a lo firme (OPA: +0,85 % frente a +0,77 % el día de la
# noticia), así que no se le quita fuerza: solo se avisa de que no está confirmado.
# 'may' solo cuenta en minúscula (el verbo, no el mes).
CONDICIONAL = ['podria', 'podrian', 'estudia', 'estudian', 'sopesa', 'sopesan', 'baraja', 'barajan', 'plantea',
               'plantean', 'tantea', 'tantean', 'explora', 'exploran', 'negocia', 'negocian', 'rumor',
               'rumores', 'posible', 'posibles', 'eventual', 'quiere', 'quieren', 'pretende', 'pretenden',
               'aspira', 'could', 'might', 'may', 'mulls', 'mulling', 'considers', 'considering', 'weighs',
               'weighing', 'explores', 'exploring', 'reportedly', 'rumored', 'rumoured', 'rumors', 'possible',
               'potential', 'wants', 'eyes', 'eyeing']

# Lectura de los factores macro: palabras que no cuentan como distancia, palabras que
# separan dos ideas del titular y negaciones que anulan la frase que viene detrás.
MACRO = {
    'relleno': ['el', 'la', 'los', 'las', 'de', 'un', 'una', 'su', 'sus', 'precio', 'precios', 'barril', 'the',
                'of', 'a', 'an', 'price', 'prices', 'its'],
    'corte': ['y', 'e', 'o', 'ni', 'pero', 'mientras', 'aunque', 'pese', 'tras', 'por', 'con', 'ante', 'que',
              'cuando', 'and', 'but', 'while', 'as', 'after', 'amid', 'despite', 'on', 'over', 'with', 'by',
              'because'],
    'negacion': ['no', 'sin', 'ni', 'descarta', 'descartan', 'aleja', 'alejan', 'frena', 'frenan', 'enfria',
                 'enfrian', 'retrasa', 'retrasan', 'aplaza', 'aplazan', 'not', 'without', 'rules', 'ruled',
                 'delays', 'delay', 'unlikely'],
}

# Titulares que no son noticia de la empresa aunque la nombren.
RUIDO = ['convocatoria de junta', 'operaciones efectuadas a el amparo', 'transacciones sobre acciones propias',
         'contrato de liquidez', 'contratos de liquidez', 'derechos de voto', 'horoscopo', 'loteria', 'quiniela', 'receta', 'programacion tv', 'el tiempo', 'santoral',
         'crucigrama', 'sudoku', 'oferta de empleo', 'ofertas de empleo', 'black friday ofertas', 'cupon',
         'codigo descuento', 'como ver', 'donde ver', 'horario y donde', 'alineaciones']


# Palabras sueltas para dar un tono a los titulares sin hecho reconocido.
TONO = {
    'es': {
        'pos': ['sube', 'suben', 'subida', 'dispara', 'disparan', 'record', 'beneficio', 'beneficios', 'gana',
                'ganan', 'mejora', 'mejoran', 'eleva', 'elevan', 'crece', 'crecen', 'crecimiento', 'aumenta',
                'alza', 'alcista', 'repunta', 'rebota', 'comprar', 'sobreponderar', 'recompra', 'supera',
                'superan', 'adjudica', 'contrato', 'acuerdo', 'adquiere', 'maximos', 'revaloriza', 'optimismo',
                'impulsa', 'lidera', 'potencial', 'exito', 'refuerza', 'avanza'],
        'neg': ['cae', 'caen', 'caida', 'desploma', 'desploman', 'hunde', 'hunden', 'perdida', 'perdidas',
                'pierde', 'pierden', 'recorta', 'recortan', 'rebaja', 'rebajan', 'baja', 'bajista', 'multa',
                'sancion', 'investigacion', 'demanda', 'litigio', 'despidos', 'deuda', 'advierte', 'alerta',
                'infraponderar', 'vender', 'minimos', 'desplome', 'crisis', 'quiebra', 'concurso', 'decepciona',
                'peor', 'riesgo', 'retrasa', 'suspende', 'dimite', 'huelga', 'fraude', 'accidente', 'cierra'],
    },
    'en': {
        'pos': ['surge', 'surges', 'soar', 'soars', 'jump', 'jumps', 'rally', 'rallies', 'beat', 'beats',
                'record', 'upgrade', 'upgraded', 'upgrades', 'raises', 'raised', 'growth', 'strong', 'profit',
                'gain', 'gains', 'outperform', 'bullish', 'partnership', 'deal', 'wins', 'approval', 'approved',
                'expands', 'boost', 'boosts', 'buyback', 'higher', 'climbs', 'rises'],
        'neg': ['fall', 'falls', 'drop', 'drops', 'plunge', 'plunges', 'slump', 'slumps', 'tumble', 'tumbles',
                'miss', 'misses', 'downgrade', 'downgraded', 'cut', 'cuts', 'loss', 'losses', 'lawsuit', 'sued',
                'probe', 'investigation', 'fined', 'recall', 'layoffs', 'weak', 'warning', 'warns',
                'underperform', 'bearish', 'decline', 'declines', 'sinks', 'crash', 'antitrust', 'ban', 'lower',
                'slides', 'selloff', 'bubble', 'fraud', 'delay', 'delays', 'suspends', 'halts'],
    },
}


def como_dict() -> dict:
    d = {'version': 1, 'empresas': EMPRESAS, 'temas': TEMAS, 'factores': FACTORES, 'reglas': REGLAS,
         'perdedor': PERDEDOR, 'ruido': RUIDO, 'tono': TONO, 'marcas': MARCAS, 'condicional': CONDICIONAL,
         'macro': MACRO}
    # Qué hizo la bolsa española tras cada tipo de noticia (estudio.py), si ya está medido
    import os
    ruta = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'historico_noticias.json')
    if os.path.exists(ruta):
        d['historico'] = {k: v for k, v in json.load(open(ruta, encoding='utf-8')).items() if k != 'mencion'}
    return d


if __name__ == '__main__':
    d = como_dict()
    print(len(EMPRESAS), 'empresas,', len(TEMAS), 'temas,', len(FACTORES), 'factores,', len(REGLAS), 'reglas,',
          sum(len(r['es']) + len(r['en']) for r in REGLAS), 'frases')
    json.dump(d, open('./conocimiento.json', 'w', encoding='utf-8'),
              ensure_ascii=False, indent=1)
