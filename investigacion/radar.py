"""Modelo del radar tal y como irá en la app: pocos rasgos, tramos fijos y una
regresión logística entrenada por lotes en orden cronológico (repetible igual
en Dart). Mide además cuánto conviene «olvidar» lo antiguo."""
from __future__ import annotations

import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd
from sklearn.metrics import roc_auc_score

from modelo import cargar_tabla

# rasgo -> cortes fijos (un tramo más que cortes, y otro para "sin dato")
CORTES: dict[str, list[float]] = {
    'atrp': [0.012, 0.017, 0.022, 0.028, 0.035, 0.045, 0.06],
    'frec_up250': [0.01, 0.03, 0.06, 0.10, 0.15],
    'frec_dn250': [0.01, 0.03, 0.06, 0.10, 0.15],
    'frec_mov20': [0.025, 0.075, 0.175, 0.30],
    'r1n': [-1.5, -0.7, -0.25, 0.25, 0.7, 1.5],
    'rango_atr': [0.5, 0.8, 1.2, 1.8],
    'compresion': [0.6, 0.8, 1.0, 1.3, 1.7],
    'volrel': [0.5, 0.8, 1.3, 2.0, 3.5],
    'dist_max250': [-0.5, -0.3, -0.15, -0.05],
    'r5': [-1.0, -0.4, 0.4, 1.0],
    'clv': [0.2, 0.5, 0.8],
    'cita': [0.5, 1.5],
    'ix_atrp': [0.008, 0.011, 0.015, 0.02],
    'mk_mov5': [0.04, 0.07, 0.11, 0.17, 0.25],
    'dow': [0.5, 1.5, 2.5, 3.5],
    'liq20': [1e5, 1e6, 1e7],
    'rsi14': [30, 45, 55, 70],
    'dist_mm200': [-0.15, -0.05, 0.05, 0.15],
}
RASGOS = list(CORTES)


def preparar(t: pd.DataFrame) -> pd.DataFrame:
    t = t.copy()
    t['frec_mov20'] = t.frec_up20 + t.frec_dn20
    # proporción de valores del mercado con movimiento fuerte (media de 5 sesiones)
    dia = t.groupby('fecha').agg(m=('mk_up3', 'first'), d=('mk_dn3', 'first')).sort_index()
    mov5 = (dia.m + dia.d).rolling(5, min_periods=1).mean()
    t['mk_mov5'] = t.fecha.map(mov5)
    return t


def tramos(t: pd.DataFrame) -> tuple[np.ndarray, int]:
    """Matriz de índices de peso activos (una columna por rasgo)."""
    cols = []
    base = 0
    for r in RASGOS:
        x = t[r].to_numpy(dtype=float)
        c = np.array(CORTES[r])
        b = np.searchsorted(c, x, side='right')
        b = np.where(np.isfinite(x), b, len(c) + 1)
        cols.append(base + b)
        base += len(c) + 2
    return np.stack(cols, axis=1), base


def entrenar(idx: np.ndarray, y: np.ndarray, w: np.ndarray, n_pesos: int, epocas: int = 6, lote: int = 4000,
             tasa: float = 0.3, l2: float = 1e-4) -> tuple[np.ndarray, float]:
    """Regresión logística por lotes en orden cronológico con Adagrad."""
    base = float(np.clip(np.sum(w * y) / np.sum(w), 1e-4, 1 - 1e-4))
    sesgo = np.log(base / (1 - base))
    pesos = np.zeros(n_pesos)
    g2 = np.full(n_pesos, 1e-8)
    g2s = 1e-8
    n = len(y)
    for _ in range(epocas):
        for a in range(0, n, lote):
            ib = idx[a:a + lote]
            z = sesgo + pesos[ib].sum(axis=1)
            p = 1 / (1 + np.exp(-z))
            e = (p - y[a:a + lote]) * w[a:a + lote]
            sw = w[a:a + lote].sum()
            if sw <= 0:
                continue
            g = np.zeros(n_pesos)
            np.add.at(g, ib, e[:, None])
            g = g / sw + l2 * pesos
            gs = e.sum() / sw
            g2 += g * g
            g2s += gs * gs
            pesos -= tasa * g / np.sqrt(g2)
            sesgo -= tasa * gs / np.sqrt(g2s)
    return pesos, sesgo


def predecir(idx, pesos, sesgo):
    return 1 / (1 + np.exp(-(sesgo + pesos[idx].sum(axis=1))))


def recorrido(t: pd.DataFrame, vida: float | None, desde: int = 2008, **kw) -> pd.DataFrame:
    idx, n_pesos = tramos(t)
    y_up, y_dn = t.up.to_numpy(float), t.dn.to_numpy(float)
    anio = t.anio.to_numpy()
    fecha = t.fecha.to_numpy()
    out = []
    for a in range(desde, int(anio.max()) + 1):
        tr = anio < a
        te = anio == a
        if tr.sum() < 20000 or te.sum() == 0:
            continue
        if vida:
            edad = (np.datetime64(f'{a}-01-01') - fecha[tr]) / np.timedelta64(1, 'D') / 365.25
            w = np.power(0.5, edad / vida)
        else:
            w = np.ones(tr.sum())
        pu, su = entrenar(idx[tr], y_up[tr], w, n_pesos, **kw)
        pd_, sd = entrenar(idx[tr], y_dn[tr], w, n_pesos, **kw)
        s = t.loc[te, ['fecha', 'simbolo', 'anio', 'up', 'dn', 'y1', 'toca', 'intra1', 'hueco1', 'liq20']].copy()
        s['p_up'] = predecir(idx[te], pu, su)
        s['p_dn'] = predecir(idx[te], pd_, sd)
        out.append(s)
    return pd.concat(out, ignore_index=True)


def medir(s: pd.DataFrame, nombre: str) -> dict:
    top = s.sort_values(['fecha', 'p_up'], ascending=[True, False]).groupby('fecha').head(3)
    ll = -(s.up * np.log(s.p_up) + (1 - s.up) * np.log(1 - s.p_up)).mean()
    alto = s[s.p_up >= 0.20]
    return {'modelo': nombre, 'AUC sube': roc_auc_score(s.up, s.p_up), 'AUC cae': roc_auc_score(s.dn, s.p_dn),
            'logloss': ll, 'top3 sube%': top.up.mean() * 100, 'top3 cae%': top.dn.mean() * 100,
            'top3 media%': top.y1.mean() * 100, 'top3 intra%': top.intra1.mean() * 100,
            'p>=20%: n': len(alto), 'aciertan%': alto.up.mean() * 100 if len(alto) else np.nan,
            'previsto%': alto.p_up.mean() * 100 if len(alto) else np.nan}


if __name__ == '__main__':
    nombre = sys.argv[1] if len(sys.argv) > 1 else 'es'
    t = preparar(cargar_tabla(nombre))
    print(f'== {nombre}: {len(t)} filas; tasa base sube {t.up.mean():.2%} cae {t.dn.mean():.2%}')
    filas = []
    guardado = None
    for vida in (None, 8, 4, 2, 1):
        s = recorrido(t, vida)
        filas.append(medir(s, f'vida media {vida or "infinita"}'))
        if vida == 4:
            guardado = s
    print(pd.DataFrame(filas).round(4).to_string(index=False))
    # calibración del modelo con vida media 4
    s = guardado
    s['decil'] = pd.qcut(s.p_up, 10, labels=False, duplicates='drop')
    cal = s.groupby('decil').agg(n=('up', 'size'), previsto=('p_up', 'mean'), real=('up', 'mean'),
                                 cae=('dn', 'mean'), media=('y1', 'mean'))
    print((cal * [1, 100, 100, 100, 100]).round(2).to_string())
    pa = s.groupby('anio').apply(lambda d: pd.Series({
        'AUC': roc_auc_score(d.up, d.p_up),
        'top3 sube%': d.sort_values(['fecha', 'p_up'], ascending=[True, False]).groupby('fecha').head(3).up.mean() * 100,
        'base%': d.up.mean() * 100}))
    print(pa.round(3).T.to_string())
    s.to_pickle(f'./radar_{nombre}.pkl')
