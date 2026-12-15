"""Carga y limpieza del histórico exportado por la app (un CSV por valor)."""
from __future__ import annotations

import os
import numpy as np
import pandas as pd

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'historico', 'datos')


def _archivo(simbolo: str) -> str:
    return ''.join(ch if ch.isalnum() else '_' for ch in simbolo)


def valores() -> pd.DataFrame:
    return pd.read_csv(os.path.join(DIR, 'valores.csv'), sep=';')


def serie(simbolo: str) -> pd.DataFrame:
    """Velas diarias de un valor: fecha (datetime), o, h, l, c, v."""
    df = pd.read_csv(os.path.join(DIR, _archivo(simbolo) + '.csv'), header=None,
                     names=['f', 'o', 'h', 'l', 'c', 'v'])
    df['fecha'] = pd.to_datetime(df['f'].astype(str), format='%Y%m%d')
    df = df.drop(columns='f').drop_duplicates('fecha').sort_values('fecha').reset_index(drop=True)
    return df


def dividendos(simbolo: str) -> pd.DataFrame:
    p = os.path.join(DIR, _archivo(simbolo) + '.div')
    if not os.path.exists(p) or os.path.getsize(p) == 0:
        return pd.DataFrame({'fecha': pd.to_datetime([]), 'importe': []})
    df = pd.read_csv(p, header=None, names=['f', 'importe'])
    df['fecha'] = pd.to_datetime(df['f'].astype(str), format='%Y%m%d')
    return df.drop(columns='f').sort_values('fecha').reset_index(drop=True)


def limpiar(df: pd.DataFrame) -> pd.DataFrame:
    """Corrige velas incoherentes (máximo < cierre, etc.)."""
    df = df.copy()
    df = df[(df.c > 0) & (df.o > 0)].reset_index(drop=True)
    hi = df[['o', 'h', 'l', 'c']].max(axis=1)
    lo = df[['o', 'h', 'l', 'c']].min(axis=1)
    df['h'] = hi
    df['l'] = lo
    return df


if __name__ == '__main__':
    v = valores()
    print(v.groupby('grupo').agg(n=('simbolo', 'count'), velas=('velas', 'sum'),
                                desde=('desde', 'min'), hasta=('hasta', 'max')))
    print(v.sort_values('velas').head(15).to_string())
