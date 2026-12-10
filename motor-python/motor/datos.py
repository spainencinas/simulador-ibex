"""
Descarga y almacenamiento de datos de mercado.

- Precios diarios (apertura, máximo, mínimo, cierre, volumen) ajustados por
  splits y dividendos.
- Dividendos pagados por cada empresa.

Todo se guarda en una base de datos SQLite local (datos/mercado.db). Más adelante,
cuando montemos el servidor, se cambiará por PostgreSQL sin tocar el resto del código.
"""

from __future__ import annotations

import sqlite3
import time
from contextlib import closing

import pandas as pd

from . import config


# ---------------------------------------------------------------------------
# Base de datos
# ---------------------------------------------------------------------------
ESQUEMA = """
CREATE TABLE IF NOT EXISTS valores (
    simbolo TEXT PRIMARY KEY,
    nombre  TEXT,
    mercado TEXT
);
CREATE TABLE IF NOT EXISTS precios (
    simbolo  TEXT,
    fecha    TEXT,
    apertura REAL,
    maximo   REAL,
    minimo   REAL,
    cierre   REAL,
    volumen  REAL,
    PRIMARY KEY (simbolo, fecha)
);
CREATE TABLE IF NOT EXISTS dividendos (
    simbolo TEXT,
    fecha   TEXT,          -- fecha ex-dividendo
    importe REAL,          -- euros brutos por acción
    PRIMARY KEY (simbolo, fecha)
);
"""


def conectar() -> sqlite3.Connection:
    con = sqlite3.connect(config.RUTA_BD)
    con.executescript(ESQUEMA)
    return con


def todos_los_valores(incluir_continuo: bool = True) -> dict[str, tuple[str, str]]:
    """Devuelve {simbolo: (nombre, mercado)}."""
    valores = {s: (n, "Índice") for s, n in config.INDICE.items()}
    valores.update({s: (n, "IBEX 35") for s, n in config.IBEX35.items()})
    if incluir_continuo:
        valores.update({s: (n, "Continuo") for s, n in config.MERCADO_CONTINUO.items()})
    return valores


# ---------------------------------------------------------------------------
# Descarga
# ---------------------------------------------------------------------------
def _ultima_fecha(con: sqlite3.Connection, simbolo: str) -> str | None:
    fila = con.execute(
        "SELECT MAX(fecha) FROM precios WHERE simbolo = ?", (simbolo,)
    ).fetchone()
    return fila[0] if fila else None


def descargar_valor(simbolo: str, con: sqlite3.Connection, completo: bool = False) -> int:
    """Descarga (o actualiza) un valor. Devuelve el número de días guardados."""
    import yfinance as yf

    ticker = yf.Ticker(simbolo)
    ultima = None if completo else _ultima_fecha(con, simbolo)

    if ultima:
        # Volvemos 5 días atrás por si Yahoo ha corregido algún dato reciente
        desde = (pd.Timestamp(ultima) - pd.Timedelta(days=5)).strftime("%Y-%m-%d")
        hist = ticker.history(start=desde, auto_adjust=True, actions=True)
    else:
        hist = ticker.history(start=config.FECHA_INICIO, auto_adjust=True, actions=True)

    if hist.empty:
        return 0

    hist.index = pd.to_datetime(hist.index).tz_localize(None)
    precios = pd.DataFrame({
        "simbolo": simbolo,
        "fecha": hist.index.strftime("%Y-%m-%d"),
        "apertura": hist["Open"].values,
        "maximo": hist["High"].values,
        "minimo": hist["Low"].values,
        "cierre": hist["Close"].values,
        "volumen": hist["Volume"].values,
    }).dropna(subset=["cierre"])

    con.executemany(
        "INSERT OR REPLACE INTO precios VALUES (?,?,?,?,?,?,?)",
        precios.itertuples(index=False, name=None),
    )

    if "Dividends" in hist.columns:
        divs = hist.loc[hist["Dividends"] > 0, "Dividends"]
        con.executemany(
            "INSERT OR REPLACE INTO dividendos VALUES (?,?,?)",
            [(simbolo, f.strftime("%Y-%m-%d"), float(v)) for f, v in divs.items()],
        )

    con.commit()
    return len(precios)


def descargar_todo(completo: bool = False, incluir_continuo: bool = True) -> None:
    """Descarga o actualiza todos los valores configurados."""
    valores = todos_los_valores(incluir_continuo)
    with closing(conectar()) as con:
        con.executemany(
            "INSERT OR REPLACE INTO valores VALUES (?,?,?)",
            [(s, n, m) for s, (n, m) in valores.items()],
        )
        con.commit()

        for i, (simbolo, (nombre, _)) in enumerate(valores.items(), 1):
            try:
                n = descargar_valor(simbolo, con, completo)
                print(f"[{i:>2}/{len(valores)}] {nombre:<25} {n:>6} días")
            except Exception as e:  # un fallo en un valor no debe parar el resto
                print(f"[{i:>2}/{len(valores)}] {nombre:<25} ERROR: {e}")
            time.sleep(0.5)  # no saturar a Yahoo


# ---------------------------------------------------------------------------
# Lectura
# ---------------------------------------------------------------------------
def cargar_precios(simbolo: str, con: sqlite3.Connection | None = None) -> pd.DataFrame:
    """Devuelve los precios de un valor con la fecha como índice."""
    propia = con is None
    con = con or conectar()
    try:
        df = pd.read_sql_query(
            "SELECT fecha, apertura, maximo, minimo, cierre, volumen "
            "FROM precios WHERE simbolo = ? ORDER BY fecha",
            con, params=(simbolo,), parse_dates=["fecha"],
        )
    finally:
        if propia:
            con.close()
    return df.set_index("fecha")


def cargar_dividendos(simbolo: str, con: sqlite3.Connection | None = None) -> pd.DataFrame:
    propia = con is None
    con = con or conectar()
    try:
        df = pd.read_sql_query(
            "SELECT fecha, importe FROM dividendos WHERE simbolo = ? ORDER BY fecha",
            con, params=(simbolo,), parse_dates=["fecha"],
        )
    finally:
        if propia:
            con.close()
    return df


def resumen_bd() -> pd.DataFrame:
    with closing(conectar()) as con:
        return pd.read_sql_query(
            """SELECT v.nombre, p.simbolo, COUNT(*) AS dias,
                      MIN(p.fecha) AS desde, MAX(p.fecha) AS hasta
               FROM precios p LEFT JOIN valores v ON v.simbolo = p.simbolo
               GROUP BY p.simbolo ORDER BY desde""",
            con,
        )
