"""Referencia en Python del repaso de escenarios (lo mismo que lib/analisis/escenarios.dart)."""
import numpy as np, sys
sys.path.insert(0, '/home/claude/trabajo/salidas')
from sim import serie

GUERRA = [20010911, 20030320, 20220224, 20231007, 20250613, 20260228]
GOBIERNO = {'espana': [20040314, 20111120, 20180601, 20261129],
            'eeuu': [20001107, 20081104, 20161108, 20201103, 20241105]}
VENTANA = 20

def dias(a, b):
    import datetime as dt
    f = lambda x: dt.date(x // 10000, x // 100 % 100, x % 100)
    return (f(b) - f(a)).days

def cargar(s):
    d = serie(s)
    return d[(d.c > 0) & (d.o > 0)].reset_index(drop=True)

def medibles(d, umbral, puntos=False, caida=False):
    f, c = d.f.values, d.c.values
    out, i, n = [], VENTANA, len(c)
    while i < n:
        cambio = c[i] - c[i - VENTANA] if puntos else (c[i] / c[i - VENTANA] - 1) * 100
        if (cambio <= -umbral) if caida else (cambio >= umbral):
            out.append((int(f[i - VENTANA]), int(f[i]))); i += VENTANA
        else:
            i += 1
    cambio = c[-1] - c[-1 - VENTANA] if puntos else (c[-1] / c[-1 - VENTANA] - 1) * 100
    return out, bool((cambio <= -umbral) if caida else (cambio >= umbral))

def tramo(d, ini, fin):
    f = d.f.values
    a = np.searchsorted(f, ini, side='right') - 1
    b = np.searchsorted(f, fin, side='right') - 1
    if a < 0 or b <= a or dias(int(f[a]), ini) > 10 or dias(int(f[b]), fin) > 10: return None
    return a, b

def tramo_fechado(d, dia):
    f = d.f.values
    a = np.searchsorted(f, dia, side='left') - 1      # último cierre anterior al suceso
    b = a + VENTANA
    if a < 0 or b > len(f) - 1 or dias(int(f[a]), dia) > 10: return None
    return a, b

def resultado(d, ab):
    a, b = ab
    q = d.c.values[b] / d.c.values[a]
    if q > 3 or q < 1 / 3: return None
    return (q - 1) * 100, (d.l.values[a + 1:b + 1].min() / d.c.values[a] - 1) * 100

def repasar(simbolo, stop_pct, S):
    mercado = 'espana' if simbolo.endswith('.MC') else 'eeuu'
    d = cargar(simbolo); ind = S['^IBEX' if mercado == 'espana' else '^NDX']
    out = []
    def acumula(clave, pares):
        rs, ris, ms = [], [], []
        for tv, ti in pares:
            if tv is None or ti is None: continue
            x = resultado(d, tv); y = resultado(ind, ti)
            if x is None or y is None: continue
            rs.append(x[0]); ms.append(x[1]); ris.append(y[0])
        if rs:
            rs, ms, ris = map(np.array, (rs, ms, ris))
            out.append((clave, len(rs), rs.mean(), ris.mean(), int((rs > 0).sum()), rs.min(), int((ms <= -stop_pct).sum())))
        else:
            out.append((clave, 0, 0, 0, 0, 0, 0))
    acumula('guerra', [(tramo_fechado(d, x), tramo_fechado(ind, x)) for x in GUERRA])
    acumula('gobierno', [(tramo_fechado(d, x), tramo_fechado(ind, x)) for x in GOBIERNO[mercado]])
    for clave, s, umbral, kw in (('petroleo', 'BZ=F', 15, {}), ('bolsa', None, 10, dict(caida=True)),
                                 ('tipos', '^TNX', 0.5, dict(puntos=True))):
        base = ind if s is None else S[s]
        eps, en_marcha = medibles(base, umbral, **kw)
        acumula(clave + (' (en marcha)' if en_marcha else ''), [(tramo(d, a, b), tramo(ind, a, b)) for a, b in eps])
    return out

if __name__ == '__main__':
    S = {s: cargar(s) for s in ('^IBEX', '^NDX', 'BZ=F', '^TNX')}
    for s, stop in (('REP.MC', 4.5), ('IAG.MC', 5.0), ('SAN.MC', 4.5), ('ITX.MC', 4.0), ('NVDA', 6.0), ('AAPL', 4.0)):
        print(s, f'(stop −{stop} %)')
        for clave, n, media, indice, sube, peor, toca in repasar(s, stop, S):
            print(f'   {clave:22s} n {n:2d} · media {media:+6.2f} % · índice {indice:+6.2f} % · sube {sube:2d} · peor {peor:+6.1f} % · toca el stop {toca:2d}')
