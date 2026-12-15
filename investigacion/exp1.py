"""Experimento 1: ¿se pueden anticipar las subidas fuertes del día siguiente?
Compara: azar, solo volatilidad, regresión logística por tramos y árboles."""
import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd
from modelo import *

nombre = sys.argv[1] if len(sys.argv) > 1 else 'es'
t = cargar_tabla(nombre)
anios = list(range(2008, 2027))
VOL = ['atrp', 'frec_up250', 'frec_up60', 'frec_dn250']


def ajustar(tr, te, fin):
    w = np.ones(len(tr))
    out = {}
    # solo volatilidad
    tv = Tramos(VOL, 10).ajustar(tr)
    m = logistica(tv.transformar(tr), tr.up, w)
    out['p_vol'] = m.predict_proba(tv.transformar(te))[:, 1]
    # logística con todo
    tt = Tramos(RASGOS, 8).ajustar(tr)
    Xtr, Xte = tt.transformar(tr), tt.transformar(te)
    m = logistica(Xtr, tr.up, w)
    out['p_log'] = m.predict_proba(Xte)[:, 1]
    md = logistica(Xtr, tr.dn, w)
    out['p_log_dn'] = md.predict_proba(Xte)[:, 1]
    # árboles
    a = arboles(tr[RASGOS], tr.up, w)
    out['p_arb'] = a.predict_proba(te[RASGOS])[:, 1]
    ad = arboles(tr[RASGOS], tr.dn, w)
    out['p_arb_dn'] = ad.predict_proba(te[RASGOS])[:, 1]
    # regresión del rendimiento (recortado)
    r = HistGradientBoostingRegressor(max_iter=150, learning_rate=0.05, max_leaf_nodes=15,
                                      min_samples_leaf=300, l2_regularization=1.0, random_state=1)
    r.fit(tr[RASGOS], tr.y1.clip(-0.1, 0.1))
    out['e_arb'] = r.predict(te[RASGOS])
    return out


s = recorrer(t, anios, ajustar)
s['d_log'] = s.p_log - s.p_log_dn
s['d_arb'] = s.p_arb - s.p_arb_dn
rng = np.random.default_rng(7)
s['azar'] = rng.random(len(s))
s.to_pickle(f'./exp1_{nombre}.pkl')

print(f'== {nombre}: {len(s)} filas de prueba {s.anio.min()}-{s.anio.max()}, '
      f'tasa base subida {s.up.mean():.2%}, caída {s.dn.mean():.2%}, media {s.y1.mean():.3%}')
print('AUC subida:', {c: round(auc(s, c), 4) for c in ['p_vol', 'p_log', 'p_arb']})
print('AUC caída: ', {c: round(auc(s, c, 'dn'), 4) for c in ['p_vol', 'p_log_dn', 'p_arb_dn']})
for k in (1, 3):
    filas = [resumen_top(s, c, k) for c in ['azar', 'p_vol', 'p_log', 'p_arb', 'd_log', 'd_arb', 'e_arb']]
    print(tabla(filas))
