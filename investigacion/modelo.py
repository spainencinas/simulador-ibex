"""Herramientas de la investigación: tramos, modelos y validación año a año."""
from __future__ import annotations

import warnings
import numpy as np
import pandas as pd
from scipy import sparse
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import HistGradientBoostingClassifier, HistGradientBoostingRegressor
from sklearn.metrics import roc_auc_score

warnings.filterwarnings('ignore')

SUBIDA = 0.03

RASGOS = [
    'atrp', 'compresion', 'rango_atr', 'nr7', 'bb_rel', 'vol20_60',
    'r1n', 'r2n', 'r3', 'r5', 'r10', 'r20', 'r60', 'r120', 'r250',
    'dist_max20', 'dist_min20', 'dist_max250', 'dist_min250', 'pos250',
    'rsi2', 'rsi14', 'dist_mm14', 'dist_mm50', 'dist_mm200', 'pend_mm200', 'mm50_200',
    'volrel', 'vol5_60', 'acum20', 'liq20', 'clv', 'cuerpo', 'hueco', 'racha',
    'frec_up250', 'frec_dn250', 'frec_up60', 'frec_up20', 'frec_dn20', 'max_ret20', 'min_ret20',
    'up3_hoy', 'dn3_hoy', 'cita', 'est5', 'est5pos', 'div_dias', 'dow', 'mes',
    'ix_r1', 'ix_r5', 'ix_r20', 'ix_mm200', 'ix_atrp', 'ix_comp', 'vix', 'vix_r1',
    'mk_ret1', 'mk_sube', 'mk_up3', 'mk_dn3', 'mk_sobre50', 'mk_up3_5', 'mk_ret5',
    'rel1', 'rango_dia',
]


def cargar_tabla(nombre: str) -> pd.DataFrame:
    t = pd.read_pickle(f'./tabla_{nombre}.pkl')
    t = t[t.ok].copy()
    t['anio'] = t.fecha.dt.year
    t['up'] = (t.y1 >= SUBIDA).astype(int)
    t['dn'] = (t.y1 <= -SUBIDA).astype(int)
    t['toca'] = (t.h1 / t.c - 1 >= SUBIDA).astype(int)
    t['hueco1'] = t.o1 / t.c - 1
    t['intra1'] = t.c1 / t.o1 - 1
    t['exc'] = t.y1 - t.mk_y1
    t['exc_intra'] = t.intra1 - t.mk_intra1
    return t.sort_values(['fecha', 'simbolo']).reset_index(drop=True)


class Tramos:
    """Convierte cada rasgo en tramos (por cuantiles del entrenamiento)."""

    def __init__(self, rasgos: list[str], n: int = 8):
        self.rasgos, self.n = rasgos, n
        self.cortes: dict[str, np.ndarray] = {}

    def ajustar(self, t: pd.DataFrame):
        q = np.linspace(0, 1, self.n + 1)[1:-1]
        for r in self.rasgos:
            x = t[r].to_numpy(dtype=float)
            x = x[np.isfinite(x)]
            c = np.unique(np.quantile(x, q)) if len(x) else np.array([])
            self.cortes[r] = c
        return self

    def transformar(self, t: pd.DataFrame) -> sparse.csr_matrix:
        filas, cols = [], []
        base = 0
        n = len(t)
        self.nombres = []
        for r in self.rasgos:
            x = t[r].to_numpy(dtype=float)
            c = self.cortes[r]
            b = np.searchsorted(c, x, side='right')
            b = np.where(np.isfinite(x), b, len(c) + 1)  # último tramo = sin dato
            filas.append(np.arange(n))
            cols.append(base + b)
            for k in range(len(c) + 2):
                self.nombres.append((r, k))
            base += len(c) + 2
        f = np.concatenate(filas)
        cc = np.concatenate(cols)
        return sparse.csr_matrix((np.ones(len(f), dtype=np.float32), (f, cc)), shape=(n, base))


def pesos_recencia(t: pd.DataFrame, hasta: pd.Timestamp, vida_media: float | None) -> np.ndarray:
    if not vida_media:
        return np.ones(len(t))
    edad = (hasta - t.fecha).dt.days.to_numpy() / 365.25
    return np.power(0.5, edad / vida_media)


def logistica(Xtr, ytr, w, C=0.05):
    m = LogisticRegression(C=C, max_iter=300, solver='lbfgs')
    m.fit(Xtr, ytr, sample_weight=w)
    return m


def arboles(Xtr, ytr, w, **kw):
    p = dict(max_iter=150, learning_rate=0.06, max_leaf_nodes=15, min_samples_leaf=200,
             l2_regularization=1.0, random_state=1)
    p.update(kw)
    m = HistGradientBoostingClassifier(**p)
    m.fit(Xtr, ytr, sample_weight=w)
    return m


def recorrer(t: pd.DataFrame, anios: list[int], ajustar, min_anios: int = 5, ventana: int | None = None):
    """Validación año a año: para cada año se entrena solo con los anteriores.
    `ajustar(entrenamiento, prueba, fin)` devuelve un dict de columnas de puntuación."""
    salidas = []
    for a in anios:
        tr = t[t.anio < a]
        if ventana:
            tr = tr[tr.anio >= a - ventana]
        te = t[t.anio == a]
        if tr.anio.nunique() < min_anios or len(te) == 0:
            continue
        # la última sesión del entrenamiento conoce su resultado al día siguiente: sin fuga
        fin = pd.Timestamp(year=a, month=1, day=1)
        cols = ajustar(tr, te, fin)
        s = te[['fecha', 'simbolo', 'anio', 'grupo', 'y1', 'up', 'dn', 'toca', 'hueco1', 'intra1',
                'mk_y1', 'mk_intra1', 'exc', 'exc_intra', 'atrp', 'liq20', 'c', 'atr', 'o1', 'h1', 'l1', 'c1', 'o2', 'h2', 'l2', 'c2',
                'o3', 'h3', 'l3', 'c3', 'o4', 'h4', 'l4', 'c4', 'o5', 'h5', 'l5', 'c5']].copy()
        for k, v in cols.items():
            s[k] = v
        salidas.append(s)
    return pd.concat(salidas, ignore_index=True)


def resumen_top(s: pd.DataFrame, col: str, k: int = 3, etiqueta: str = '') -> dict:
    """Los k valores con más puntuación de cada día."""
    orden = s.sort_values(['fecha', col], ascending=[True, False])
    top = orden.groupby('fecha').head(k)
    return {
        'modelo': etiqueta or col, 'k': k, 'avisos': len(top),
        'sube3': top.up.mean() * 100, 'cae3': top.dn.mean() * 100, 'toca3': top.toca.mean() * 100,
        'media': top.y1.mean() * 100, 'exceso': (top.y1 - top.mk_y1).mean() * 100,
        'hueco': top.hueco1.mean() * 100, 'intra': top.intra1.mean() * 100,
        'exc_intra': top.exc_intra.mean() * 100,
        'mediana': top.y1.median() * 100,
    }


def auc(s: pd.DataFrame, col: str, y: str = 'up') -> float:
    return roc_auc_score(s[y], s[col])


def tabla(filas: list[dict], dec: int = 2) -> str:
    df = pd.DataFrame(filas)
    return df.round(dec).to_string(index=False)
