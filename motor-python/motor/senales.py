"""
Detección de oportunidades de compra.

Cada día, al cierre, se evalúan varias condiciones técnicas. Cada condición
suma o resta puntos según su PESO. Si la puntuación total supera el UMBRAL,
el valor es candidato a compra al día siguiente.

Los pesos están separados en un diccionario a propósito: en la fase de
aprendizaje automático, el simulador los irá ajustando solo según qué
condiciones acertaron y cuáles fallaron.
"""

from __future__ import annotations

import pandas as pd

from . import config

# Peso de cada condición (positivos suman, negativos restan)
PESOS = {
    "tendencia_alcista":   2.0,   # precio sobre la media de 200 y esta subiendo
    "sobre_mm14":          1.0,   # precio por encima de la media de 14
    "cruce_mm14_mm50":     1.5,   # la media de 14 ha cruzado al alza la de 50 (últimos 3 días)
    "rsi_sano":            1.0,   # RSI entre 45 y 70: fuerza sin sobrecompra
    "macd_creciente":      1.0,   # histograma MACD positivo y aumentando
    "volumen_alto":        1.0,   # volumen 20 % superior a su media
    "rebote_mm50":         1.0,   # tocó la media de 50 y rebotó
    "sobrecompra":        -2.0,   # RSI por encima de 75
    "bajo_mm200":         -3.0,   # precio por debajo de la media de 200
    "demasiado_estirado": -1.5,   # precio más de un 8 % por encima de la media de 14
}

UMBRAL = 4.5

DESCRIPCION = {
    "tendencia_alcista": "Tendencia de fondo alcista (precio sobre la media de 200 días y subiendo)",
    "sobre_mm14": "Precio por encima de la media de 14 días",
    "cruce_mm14_mm50": "La media de 14 días acaba de cruzar al alza la de 50",
    "rsi_sano": "RSI en zona de fuerza sin sobrecompra",
    "macd_creciente": "MACD positivo y ganando impulso",
    "volumen_alto": "Volumen por encima de lo normal",
    "rebote_mm50": "Rebote sobre la media de 50 días",
    "sobrecompra": "RSI en sobrecompra",
    "bajo_mm200": "Precio por debajo de la media de 200 días",
    "demasiado_estirado": "Precio muy alejado de la media de 14 días",
}


def condiciones(df: pd.DataFrame) -> pd.DataFrame:
    """Devuelve un DataFrame de verdadero/falso con cada condición por día.
    Necesita el DataFrame con los indicadores ya calculados."""
    c = df["cierre"]
    cond = pd.DataFrame(index=df.index)
    cond["tendencia_alcista"] = (c > df["mm200"]) & (df["pendiente_mm200"] > 0)
    cond["sobre_mm14"] = c > df["mm14"]
    cond["cruce_mm14_mm50"] = df["cruce_alcista"].rolling(3, min_periods=1).max().astype(bool)
    cond["rsi_sano"] = df["rsi14"].between(45, 70)
    cond["macd_creciente"] = (df["macd_hist"] > 0) & (df["macd_hist"] > df["macd_hist"].shift(1))
    cond["volumen_alto"] = df["vol_relativo"] > 1.2
    toco_mm50 = (df["minimo"] <= df["mm50"] * 1.01).rolling(3, min_periods=1).max().astype(bool)
    cond["rebote_mm50"] = toco_mm50 & (c > df["mm50"]) & (c > c.shift(1))
    cond["sobrecompra"] = df["rsi14"] > 75
    cond["bajo_mm200"] = c < df["mm200"]
    cond["demasiado_estirado"] = df["dist_mm14"] > 0.08
    # Sin media de 200 no hay historia suficiente para opinar
    cond.loc[df["mm200"].isna()] = False
    return cond


def puntuar(cond: pd.DataFrame, pesos: dict[str, float] | None = None) -> pd.Series:
    pesos = pesos or PESOS
    return sum(cond[n].astype(float) * p for n, p in pesos.items())


def plan_operacion(cierre: float, atr: float) -> dict:
    """Calcula entrada, stop loss y objetivo a partir del precio y su volatilidad."""
    entrada = cierre
    stop = entrada - config.MULTIPLICADOR_ATR_STOP * atr
    objetivo = entrada + config.RATIO_BENEFICIO_RIESGO * (entrada - stop)
    return {
        "entrada": round(entrada, 3),
        "stop": round(stop, 3),
        "objetivo": round(objetivo, 3),
        "riesgo_pct": round((entrada - stop) / entrada * 100, 2),
        "beneficio_pct": round((objetivo - entrada) / entrada * 100, 2),
    }


def motivos(fila_cond: pd.Series, pesos: dict[str, float] | None = None) -> list[str]:
    """Texto legible con las condiciones que se cumplen ese día."""
    pesos = pesos or PESOS
    return [
        f"{'+' if pesos[n] > 0 else '-'} {DESCRIPCION[n]}"
        for n in pesos if bool(fila_cond.get(n, False))
    ]
