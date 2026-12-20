"""Prototipo del repaso de escenarios: episodios medibles (petróleo, bolsa, tipos, euro) y
qué hizo cada valor mientras tanto."""
import numpy as np, pandas as pd, sys
sys.path.insert(0, '/home/claude/trabajo/salidas')
from sim import serie

def cargar(s):
    d = serie(s)
    d = d[(d.c > 0)].reset_index(drop=True)
    return d

def episodios(f, c, ventana, umbral, modo='pct', arriba=True):
    """Ventanas de `ventana` sesiones, sin solaparse, en las que la serie cambia al menos
    `umbral` (en % o en puntos). Devuelve [(fecha_ini, fecha_fin, cambio)]."""
    out = []
    i = ventana
    n = len(c)
    while i < n:
        cambio = (c[i] / c[i - ventana] - 1) * 100 if modo == 'pct' else c[i] - c[i - ventana]
        if (cambio >= umbral) if arriba else (cambio <= -umbral):
            # alarga hasta el máximo del movimiento dentro de las 10 sesiones siguientes? no: fijo
            out.append((int(f[i - ventana]), int(f[i]), float(cambio)))
            i += ventana
        else:
            i += 1
    return out

def en_ventana(d, f0, f1):
    """Resultado del valor entre el cierre de la última sesión <= f0 y el de la última <= f1,
    y su peor mínimo en medio (ambos en % sobre el cierre inicial)."""
    f = d.f.values
    a = np.searchsorted(f, f0, side='right') - 1
    b = np.searchsorted(f, f1, side='right') - 1
    if a < 0 or b <= a or f0 - f[a] > 10 or f1 - f[b] > 10:   # sin datos alrededor
        return None
    c0 = d.c.values[a]
    return ((d.c.values[b] / c0 - 1) * 100, (d.l.values[a + 1:b + 1].min() / c0 - 1) * 100)

if __name__ == '__main__':
    brent = cargar('BZ=F'); tnx = cargar('^TNX'); eur = cargar('EURUSD=X'); vix = cargar('^VIX')
    ibex = cargar('^IBEX'); ndx = cargar('^NDX')
    E = {
        'petróleo +15 % en 20 ses': episodios(brent.f.values, brent.c.values, 20, 15),
        'petróleo +20 % en 20 ses': episodios(brent.f.values, brent.c.values, 20, 20),
        'petróleo −15 % en 20 ses': episodios(brent.f.values, brent.c.values, 20, 15, arriba=False),
        'IBEX −10 % en 20 ses': episodios(ibex.f.values, ibex.c.values, 20, 10, arriba=False),
        'Nasdaq −10 % en 20 ses': episodios(ndx.f.values, ndx.c.values, 20, 10, arriba=False),
        'tipos EE. UU. +0,5 pt en 20 ses': episodios(tnx.f.values, tnx.c.values, 20, 0.5, modo='pt'),
        'tipos EE. UU. −0,5 pt en 20 ses': episodios(tnx.f.values, tnx.c.values, 20, 0.5, modo='pt', arriba=False),
        'euro +4 % en 20 ses': episodios(eur.f.values, eur.c.values, 20, 4),
        'euro −4 % en 20 ses': episodios(eur.f.values, eur.c.values, 20, 4, arriba=False),
    }
    for k, v in E.items():
        desde2005 = [x for x in v if x[0] >= 20050101]
        print(f'{k}: {len(v)} episodios ({len(desde2005)} desde 2005); últimos: ' +
              ', '.join(f'{a}-{b} ({c:+.1f})' for a, b, c in v[-4:]))
    valores = ['REP.MC', 'IAG.MC', 'SAN.MC', 'BBVA.MC', 'IBE.MC', 'ITX.MC', 'TEF.MC', 'AENA.MC', 'ACS.MC',
               'ELE.MC', 'CABK.MC', 'NVDA', 'AAPL', 'MSFT', 'TSLA', 'COST']
    for nombre in ['petróleo +15 % en 20 ses', 'IBEX −10 % en 20 ses', 'tipos EE. UU. +0,5 pt en 20 ses',
                   'Nasdaq −10 % en 20 ses', 'euro +4 % en 20 ses']:
        print(f'\n== {nombre} ==')
        for s in valores:
            d = cargar(s)
            ind = ibex if s.endswith('.MC') else ndx
            rs, ms, ri = [], [], []
            for f0, f1, _ in E[nombre]:
                x = en_ventana(d, f0, f1); y = en_ventana(ind, f0, f1)
                if x is None or y is None: continue
                rs.append(x[0]); ms.append(x[1]); ri.append(y[0])
            if len(rs) < 3:
                print(f'  {s:8s} sin episodios suficientes ({len(rs)})'); continue
            rs, ms, ri = map(np.array, (rs, ms, ri))
            print(f'  {s:8s} n {len(rs):2d}  valor {rs.mean():+6.2f} % (± {rs.std() / np.sqrt(len(rs)):.2f})  índice {ri.mean():+6.2f} %  '
                  f'frente al índice {np.mean(rs - ri):+6.2f} (± {np.std(rs - ri) / np.sqrt(len(rs)):.2f})  sube {(rs > 0).mean() * 100:3.0f} %  '
                  f'peor {rs.min():+6.1f}  mínimo medio {ms.mean():+6.2f}  toca −5 %: {(ms <= -5).mean() * 100:3.0f} %')
