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
    "TRE.MC": "Técnicas Reunidas",
}

# Valores del mercado continuo que quieras vigilar además del IBEX
# (se irá ampliando en las siguientes fases)
MERCADO_CONTINUO = {
    "VIS.MC": "Viscofan",
    "EBRO.MC": "Ebro Foods",
    "CIE.MC": "CIE Automotive",
    "FAE.MC": "Faes Farma",
    "PHM.MC": "PharmaMar",
    "ALM.MC": "Almirall",
    "TL5.MC": "Mediaset España",
    "ENC.MC": "Ence",
    "MEL.MC": "Meliá Hotels",
    "VID.MC": "Vidrala",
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
