"""
Indicadores técnicos.

Todos se calculan solo con datos del pasado (nada mira al futuro), para que el
backtest sea honesto.
"""

from __future__ import annotations

import numpy as np
import pandas as pd


def media_movil(serie: pd.Series, dias: int) -> pd.Series:
    return serie.rolling(dias, min_periods=dias).mean()


def media_exponencial(serie: pd.Series, dias: int) -> pd.Series:
    return serie.ewm(span=dias, adjust=False, min_periods=dias).mean()


def rsi(serie: pd.Series, dias: int = 14) -> pd.Series:
    """Índice de fuerza relativa (método de Wilder)."""
    delta = serie.diff()
    subidas = delta.clip(lower=0)
    bajadas = -delta.clip(upper=0)
    media_sub = subidas.ewm(alpha=1 / dias, adjust=False, min_periods=dias).mean()
    media_baj = bajadas.ewm(alpha=1 / dias, adjust=False, min_periods=dias).mean()
    rs = media_sub / media_baj.replace(0, np.nan)
    return (100 - 100 / (1 + rs)).fillna(100)


def macd(serie: pd.Series, rapida: int = 12, lenta: int = 26, senal: int = 9):
    linea = media_exponencial(serie, rapida) - media_exponencial(serie, lenta)
    linea_senal = linea.ewm(span=senal, adjust=False).mean()
    return linea, linea_senal, linea - linea_senal


def atr(df: pd.DataFrame, dias: int = 14) -> pd.Series:
    """Rango verdadero medio: mide cuánto se mueve el valor cada día."""
    cierre_ant = df["cierre"].shift(1)
    rango = pd.concat([
        df["maximo"] - df["minimo"],
        (df["maximo"] - cierre_ant).abs(),
        (df["minimo"] - cierre_ant).abs(),
    ], axis=1).max(axis=1)
    return rango.ewm(alpha=1 / dias, adjust=False, min_periods=dias).mean()


def bollinger(serie: pd.Series, dias: int = 20, desviaciones: float = 2.0):
    media = media_movil(serie, dias)
    desv = serie.rolling(dias, min_periods=dias).std()
    return media + desviaciones * desv, media, media - desviaciones * desv


def calcular_todos(df: pd.DataFrame) -> pd.DataFrame:
    """Añade al DataFrame de precios todas las columnas de indicadores."""
    df = df.copy()
    c = df["cierre"]

    df["mm14"] = media_movil(c, 14)
    df["mm50"] = media_movil(c, 50)
    df["mm200"] = media_movil(c, 200)
    df["rsi14"] = rsi(c, 14)
    df["macd"], df["macd_senal"], df["macd_hist"] = macd(c)
    df["atr14"] = atr(df, 14)
    df["boll_sup"], df["boll_media"], df["boll_inf"] = bollinger(c)

    df["vol_medio20"] = media_movil(df["volumen"], 20)
    df["vol_relativo"] = df["volumen"] / df["vol_medio20"].replace(0, np.nan)

    # Pendiente de la media de 200 en las últimas 20 sesiones (tendencia de fondo)
    df["pendiente_mm200"] = df["mm200"].pct_change(20)

    # Distancia del precio a cada media, en %
    df["dist_mm14"] = c / df["mm14"] - 1
    df["dist_mm200"] = c / df["mm200"] - 1

    # Rentabilidad de los últimos 5 y 20 días (impulso)
    df["rent_5d"] = c.pct_change(5)
    df["rent_20d"] = c.pct_change(20)

    # Cruces: la media de 14 cruza por encima/debajo de la de 50
    arriba = df["mm14"] > df["mm50"]
    df["cruce_alcista"] = arriba & ~arriba.shift(1, fill_value=False)
    df["cruce_bajista"] = ~arriba & arriba.shift(1, fill_value=False)
    return df
