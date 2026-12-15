"""Misma comprobación que hace la app al entrenar el radar (entrena sin las
últimas 250 sesiones y prueba en ellas), para comparar cifras con Dart."""
import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd
from sklearn.metrics import roc_auc_score
import radar
from modelo import cargar_tabla

for nombre in ('es', 'us'):
    bruto = pd.read_pickle(f'./tabla_{nombre}.pkl')
    dias = np.sort(bruto.fecha.unique())
    corte = dias[len(dias) - 250]
    t = radar.preparar(cargar_tabla(nombre))
    idx, n_pesos = radar.tramos(t)
    tr = (t.fecha < corte).to_numpy()
    te = ~tr
    fecha = t.fecha.to_numpy()
    edad = (fecha[tr].max() - fecha[tr]) / np.timedelta64(1, 'D') / 365.25
    w = np.power(0.5, edad / 4.0)
    out = {}
    for y in ('up', 'dn'):
        pesos, sesgo = radar.entrenar(idx[tr], t[y].to_numpy(float)[tr], w, n_pesos)
        out[y] = radar.predecir(idx[te], pesos, sesgo)
    s = t.loc[te, ['fecha', 'simbolo', 'up', 'dn']].copy()
    s['p_up'], s['p_dn'] = out['up'], out['dn']
    top = s.sort_values(['fecha', 'p_up'], ascending=[True, False], kind='stable').groupby('fecha').head(3)
    alto = s[s.p_up >= 0.20]
    print(f"{nombre}: filas {len(t)} (prueba {te.sum()}, {s.fecha.nunique()} sesiones desde {pd.Timestamp(corte).date()}) "
          f"baseSube {s.up.mean()*100:.3f} baseCae {s.dn.mean()*100:.3f} "
          f"aucSube {roc_auc_score(s.up, s.p_up):.3f} aucCae {roc_auc_score(s.dn, s.p_dn):.3f} "
          f"avisos {len(top)} top3Sube {top.up.mean()*100:.3f} top3Cae {top.dn.mean()*100:.3f} "
          f"altos {len(alto)} altosSube {alto.up.mean()*100:.3f} altosPrevisto {alto.p_up.mean()*100:.3f}")
