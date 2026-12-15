"""Experimento 2: qué situaciones preceden a una subida fuerte, tramo a tramo,
y si se repiten año tras año (patrones constantes) o solo últimamente."""
import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd
from modelo import *

nombre = sys.argv[1] if len(sys.argv) > 1 else 'es'
t = cargar_tabla(nombre)
t = t[t.anio >= 2005].copy()
base_up, base_dn = t.up.mean(), t.dn.mean()
anios = sorted(t.anio.unique())
# tasa base de cada año (para medir cada tramo contra su propio año)
ba = t.groupby('anio').agg(up=('up', 'mean'), dn=('dn', 'mean'))
recientes = [a for a in anios if a >= anios[-1] - 2]

filas = []
for r in RASGOS:
    x = t[r].to_numpy(dtype=float)
    ok = np.isfinite(x)
    if ok.sum() < 1000:
        continue
    nb = 5 if r not in ('dow', 'mes', 'nr7', 'up3_hoy', 'dn3_hoy', 'cita', 'racha') else None
    if nb:
        cortes = np.unique(np.quantile(x[ok], np.linspace(0, 1, nb + 1)[1:-1]))
        b = np.searchsorted(cortes, x, side='right')
    else:
        cortes = None
        b = np.clip(x, -4, 12)
    b = np.where(ok, b, -99)
    g = t.assign(b=b)
    g = g[g.b != -99]
    for tramo, d in g.groupby('b'):
        if len(d) < 1500:
            continue
        pa = d.groupby('anio').agg(up=('up', 'mean'), dn=('dn', 'mean'), exc=('exc', 'mean'), n=('up', 'size'))
        pa = pa[pa.n >= 40]
        if len(pa) < 8:
            continue
        lift_a = pa.up / ba.up.reindex(pa.index)
        if cortes is not None:
            lo = -np.inf if tramo == 0 else cortes[int(tramo) - 1]
            hi = np.inf if tramo >= len(cortes) else cortes[int(tramo)]
            rango = f'{lo:.3g}..{hi:.3g}'
        else:
            rango = f'={tramo:g}'
        rec = d[d.anio.isin(recientes)]
        filas.append({
            'rasgo': r, 'tramo': rango, 'n': len(d),
            'sube3': d.up.mean() * 100, 'lift': d.up.mean() / base_up,
            'cae3': d.dn.mean() * 100, 'liftdn': d.dn.mean() / base_dn,
            'media': d.y1.mean() * 100, 'exc': d.exc.mean() * 100,
            'intra': d.intra1.mean() * 100, 'exc_i': d.exc_intra.mean() * 100,
            'años_lift>1': f'{int((lift_a > 1).sum())}/{len(pa)}',
            'años_exc>0': f'{int((pa.exc > 0).sum())}/{len(pa)}',
            'frac_exc': (pa.exc > 0).mean(),
            'exc_rec': rec.exc.mean() * 100 if len(rec) > 300 else np.nan,
            'lift_rec': (rec.up.mean() / ba.up.reindex(recientes).mean()) if len(rec) > 300 else np.nan,
        })
f = pd.DataFrame(filas)
f.to_pickle(f'./exp2_{nombre}.pkl')
pd.set_option('display.width', 250)
cols = ['rasgo', 'tramo', 'n', 'sube3', 'lift', 'cae3', 'liftdn', 'media', 'exc', 'intra', 'exc_i', 'años_lift>1', 'años_exc>0', 'exc_rec', 'lift_rec']
print(f'== {nombre} desde 2005: base sube3 {base_up:.2%} cae3 {base_dn:.2%} media {t.y1.mean():.3%} filas {len(t)}')
print('-- Tramos con más subidas fuertes al día siguiente (lift)')
print(f.sort_values('lift', ascending=False).head(12)[cols].round(2).to_string(index=False))
print('-- Tramos con mejor rendimiento medio sobre el mercado (exceso), constantes')
print(f.sort_values('exc', ascending=False).head(22)[cols].round(2).to_string(index=False))
print('-- Tramos con peor exceso')
print(f.sort_values('exc').head(14)[cols].round(2).to_string(index=False))
print('-- Mejor exceso DENTRO de la sesión siguiente (de apertura a cierre)')
print(f.sort_values('exc_i', ascending=False).head(14)[cols].round(2).to_string(index=False))
print('-- Peor exceso dentro de la sesión')
print(f.sort_values('exc_i').head(8)[cols].round(2).to_string(index=False))
