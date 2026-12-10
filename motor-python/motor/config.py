"""
Configuración general del simulador.

Los símbolos usan el formato de Yahoo Finance para la Bolsa de Madrid (sufijo .MC).
La composición del IBEX 35 cambia en las revisiones trimestrales del Comité Asesor
Técnico: revisa la lista de vez en cuando y añade o quita valores aquí.
"""

from pathlib import Path

# Carpeta donde se guarda la base de datos
CARPETA_DATOS = Path(__file__).resolve().parent.parent / "datos"
CARPETA_DATOS.mkdir(exist_ok=True)
RUTA_BD = CARPETA_DATOS / "mercado.db"

# Índice de referencia
INDICE = {"^IBEX": "IBEX 35"}

# Valores del IBEX 35 (revisar tras cada revisión trimestral del índice)
IBEX35 = {
    "ANA.MC": "Acciona",
    "ANE.MC": "Acciona Energía",
    "ACX.MC": "Acerinox",
    "ACS.MC": "ACS",
    "AENA.MC": "Aena",
    "AMS.MC": "Amadeus",
    "MTS.MC": "ArcelorMittal",
    "SAB.MC": "Banco Sabadell",
    "SAN.MC": "Banco Santander",
    "BKT.MC": "Bankinter",
    "BBVA.MC": "BBVA",
    "CABK.MC": "CaixaBank",
    "CLNX.MC": "Cellnex",
    "ENG.MC": "Enagás",
    "ELE.MC": "Endesa",
    "FER.MC": "Ferrovial",
    "FDR.MC": "Fluidra",
    "GRF.MC": "Grifols",
    "IAG.MC": "IAG",
    "IBE.MC": "Iberdrola",
    "IDR.MC": "Indra",
    "ITX.MC": "Inditex",
    "COL.MC": "Inmobiliaria Colonial",
    "LOG.MC": "Logista",
    "MAP.MC": "Mapfre",
    "MRL.MC": "Merlin Properties",
    "NTGY.MC": "Naturgy",
    "PUIG.MC": "Puig",
    "RED.MC": "Redeia",
    "REP.MC": "Repsol",
    "ROVI.MC": "Laboratorios Rovi",
    "SCYR.MC": "Sacyr",
    "SLR.MC": "Solaria",
    "TEF.MC": "Telefónica",
    "UNI.MC": "Unicaja",
}

# Resto del mercado continuo español (misma lista que la app)
MERCADO_CONTINUO = {
    "ADZ.MC": "Adolfo Domínguez",
    "AEDAS.MC": "Aedas Homes",
    "AIR.MC": "Airbus",
    "AI.MC": "Airtificial",
    "ALNT.MC": "Alantra",
    "ALM.MC": "Almirall",
    "AMP.MC": "Amper",
    "EAT.MC": "AmRest",
    "APAM.MC": "Aperam",
    "ARM.MC": "Árima",
    "ART.MC": "Arteche",
    "A3M.MC": "Atresmedia",
    "ATRY.MC": "Atrys Health",
    "ADX.MC": "Audax Renovables",
    "AZK.MC": "Azkoyen",
    "BKY.MC": "Berkeley Energía",
    "RIO.MC": "Bodegas Riojanas",
    "CAF.MC": "CAF",
    "CMO.MC": "Cementos Molins",
    "CEV.MC": "CEVASA",
    "CIE.MC": "CIE Automotive",
    "CIRSA.MC": "Cirsa",
    "CBAV.MC": "Clínica Baviera",
    "CCEP.MC": "Coca-Cola Europacific",
    "COX.MC": "Cox",
    "OLE.MC": "Deoleo",
    "DESA.MC": "DESA",
    "DIA.MC": "DIA",
    "DIGI.MC": "Digi",
    "MDF.MC": "Duro Felguera",
    "EBRO.MC": "Ebro Foods",
    "ENER.MC": "Ecoener",
    "EDR.MC": "eDreams Odigeo",
    "ENO.MC": "Elecnor",
    "ENC.MC": "Ence",
    "FAE.MC": "Faes Farma",
    "FCC.MC": "FCC",
    "GALQ.MC": "GAM",
    "GEST.MC": "Gestamp",
    "DOM.MC": "Global Dominion",
    "GRE.MC": "Grenergy",
    "GRF-P.MC": "Grifols B",
    "GSJ.MC": "Grupo San José",
    "EZE.MC": "Ezentis",
    "HBX.MC": "HBX Group",
    "IBG.MC": "Iberpapel",
    "IDX.MC": "Indexa Capital",
    "IMC.MC": "Inmocemento",
    "ISUR.MC": "Insur",
    "ISE.MC": "Innovative Solutions Ecosystem",
    "IZER.MC": "Izertis",
    "RJF.MC": "Reig Jofré",
    "LIB.MC": "Libertas 7",
    "LDA.MC": "Línea Directa",
    "LGT.MC": "Lingotes Especiales",
    "MEL.MC": "Meliá Hotels",
    "MVC.MC": "Metrovacesa",
    "MFEA.MC": "MFE-MediaForEurope",
    "MCM.MC": "Miquel y Costas",
    "MTB.MC": "Montebalito",
    "NTH.MC": "Naturhouse",
    "HOME.MC": "Neinor Homes",
    "NXT.MC": "Nextil",
    "NEA.MC": "Nicolás Correa",
    "NYE.MC": "Nyesa",
    "OHLA.MC": "OHLA",
    "ORY.MC": "Oryzon Genomics",
    "PVA.MC": "Pescanova",
    "PHM.MC": "PharmaMar",
    "PRM.MC": "Prim",
    "PRS.MC": "Prisa",
    "PSG.MC": "Prosegur",
    "CASH.MC": "Prosegur Cash",
    "RLIA.MC": "Realia",
    "R4.MC": "Renta 4",
    "REN.MC": "Renta Corporación",
    "SOL.MC": "Soltec",
    "SQRL.MC": "Squirrel Media",
    "TLGO.MC": "Talgo",
    "TRE.MC": "Técnicas Reunidas",
    "TSK.MC": "TSK",
    "TUB.MC": "Tubacex",
    "UBS.MC": "Urbas",
    "VID.MC": "Vidrala",
    "VIS.MC": "Viscofan",
    "VOC.MC": "Vocento",
}

# Fecha desde la que descargar el histórico (Yahoo da lo que tenga disponible)
FECHA_INICIO = "1990-01-01"

# ---------------------------------------------------------------------------
# Parámetros del simulador
# ---------------------------------------------------------------------------
CAPITAL_INICIAL = 100_000.0      # capital ficticio total
IMPORTE_POR_OPERACION = 10_000.0 # cuánto invierte en cada operación
MAX_OPERACIONES_ABIERTAS = 5
COMISION_PORCENTAJE = 0.001      # 0,10 % por compra y por venta
DESLIZAMIENTO = 0.0005           # 0,05 % de diferencia con el precio teórico

# Gestión del riesgo
MULTIPLICADOR_ATR_STOP = 2.0     # stop loss = entrada - 2 x ATR
RATIO_BENEFICIO_RIESGO = 2.0     # objetivo = entrada + 2 x (entrada - stop)
DIAS_MAXIMOS_OPERACION = 20      # si no llega a stop ni objetivo, vende al cabo de N sesiones
STOP_A_ENTRADA = True            # al ganar 1 vez el riesgo, sube el stop al precio de entrada
