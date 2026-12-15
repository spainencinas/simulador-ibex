"""Experimento 3: con los avisos del experimento 1, ¿se habría ganado dinero?
Distintas formas de comprar y vender, por liquidez y por año, con comisiones."""
import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd

nombre = sys.argv[1] if len(sys.argv) > 1 else 'es'
col = sys.argv[2] if len(sys.argv) > 2 else 'e_arb'
k = int(sys.argv[3]) if len(sys.argv) > 3 else 1
s = pd.read_pickle(f'./exp1_{nombre}.pkl')
COSTE = 0.003  # ida y vuelta: 0,1 % + 0,05 % por compra y por venta

s['tramo_liq'] = pd.cut(s.liq20, [0, 2e5, 2e6, 1e12], labels=['<200 mil', '200 mil-2 M', '>2 M'])


def operaciones(top: pd.DataFrame) -> pd.DataFrame:
    c, atr = top.c, top.atr
    r = pd.DataFrame(index=top.index)
    r['cierre→apertura'] = top.o1 / c - 1
    r['cierre→cierre'] = top.c1 / c - 1
    r['cierre→cierre3'] = top.c3 / c - 1
    r['apertura→cierre'] = top.c1 / top.o1 - 1
    r['apertura→cierre3'] = top.c3 / top.o1 - 1
    r['apertura→cierre5'] = top.c5 / top.o1 - 1
    # orden limitada a cierre − 0,25 ATR: se ejecuta si el mínimo llega; si abre por debajo, a la apertura
    lim = c - 0.25 * atr
    ej = top.l1 <= lim
    precio = np.minimum(lim, top.o1)
    r['limitada→cierre'] = np.where(ej, top.c1 / precio - 1, np.nan)
    r['limitada→cierre3'] = np.where(ej, top.c3 / precio - 1, np.nan)
    # orden limitada al cierre de hoy
    ej0 = top.l1 <= c
    p0 = np.minimum(c, top.o1)
    r['lim.cierre→cierre'] = np.where(ej0, top.c1 / p0 - 1, np.nan)
    # compra si supera el cierre + 1 %: entra cuando arranca
    disp = c * 1.01
    ejs = top.h1 >= disp
    ps = np.maximum(disp, top.o1)
    r['si supera +1%→cierre'] = np.where(ejs, top.c1 / ps - 1, np.nan)
    r['si supera +1%→cierre3'] = np.where(ejs, top.c3 / ps - 1, np.nan)
    return r


def informe(top: pd.DataFrame, titulo: str):
    r = operaciones(top)
    filas = []
    for nombre_op in r.columns:
        x = r[nombre_op].dropna()
        x = x[np.isfinite(x)]
        if len(x) == 0:
            continue
        neto = x - COSTE
        filas.append({'forma de operar': nombre_op, 'ops': len(x), 'ejec%': len(x) / len(r) * 100,
                      'bruto%': x.mean() * 100, 'neto%': neto.mean() * 100, 'mediana%': x.median() * 100,
                      'aciertos%': (neto > 0).mean() * 100,
                      't': neto.mean() / (neto.std() / np.sqrt(len(neto)))})
    print(f'-- {titulo} ({len(top)} avisos; sube≥3 % {top.up.mean():.1%}, cae≥3 % {top.dn.mean():.1%})')
    print(pd.DataFrame(filas).round(2).to_string(index=False))


orden = s.sort_values(['fecha', col], ascending=[True, False])
top = orden.groupby('fecha').head(k)
print(f'=== {nombre}: los {k} valores con más puntuación ({col}) de cada día, {s.anio.min()}-{s.anio.max()}')
informe(top, 'Todos')
for tr, d in top.groupby('tramo_liq', observed=True):
    informe(d, f'Liquidez {tr} al día')
# Solo eligiendo entre valores líquidos
for minimo, nom in ((2e6, 'solo valores con más de 2 M al día'), (2e5, 'solo valores con más de 200 mil al día')):
    liq = s[s.liq20 >= minimo].sort_values(['fecha', col], ascending=[True, False]).groupby('fecha').head(k)
    informe(liq, f'Eligiendo {nom}')
    pa = liq.assign(cc=liq.c1 / liq.c - 1 - COSTE, ca=liq.o1 / liq.c - 1 - COSTE, ac=liq.c1 / liq.o1 - 1 - COSTE)
    g = pa.groupby('anio').agg(n=('cc', 'size'), cierre_apertura=('ca', 'mean'), cierre_cierre=('cc', 'mean'),
                              apertura_cierre=('ac', 'mean'), sube3=('up', 'mean'), cae3=('dn', 'mean'))
    print((g * [1, 100, 100, 100, 100, 100]).round(2).to_string())
