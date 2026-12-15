"""Estudio de sucesos: qué hizo cada valor alrededor y después de cada tipo de
noticia (titulares de prensa 2019-2026 entendidos con el mismo vigilante que
lleva la app). Todo frente al IBEX 35."""
from __future__ import annotations

import json
import sys

sys.path.insert(0, '.')
import numpy as np
import pandas as pd

import cargar
import vigilante

ARCHIVO = './titulares.tsv'
COSTE = 0.3  # % ida y vuelta

v = vigilante.cargar()
ibex = cargar.limpiar(cargar.serie('^IBEX')).set_index('fecha')
_series: dict[str, pd.DataFrame] = {}


def precios(s: str) -> pd.DataFrame | None:
    if s not in _series:
        try:
            d = cargar.limpiar(cargar.serie(s))
            d['liq20'] = (d.c * d.v).rolling(20).mean()
            d['ix'] = ibex.c.reindex(d.fecha).ffill().to_numpy()
            _series[s] = d
        except Exception:  # noqa
            _series[s] = None
    return _series[s]


def leer() -> pd.DataFrame:
    filas = []
    for l in open(ARCHIVO, encoding='utf-8'):
        p = l.rstrip('\n').split('\t')
        if len(p) == 4 and p[3]:
            filas.append(p)
    t = pd.DataFrame(filas, columns=['consulta', 'fecha', 'fuente', 'titulo'])
    t['ts'] = pd.to_datetime(t.fecha, format='%Y-%m-%d %H:%M', utc=True)
    # Google da casi siempre solo el día (medianoche de California = 07:00 u 08:00 UTC)
    t['solo_dia'] = t.ts.dt.strftime('%H:%M').isin(['07:00', '08:00'])
    local = t.ts.dt.tz_convert('Europe/Madrid')
    dia = local.dt.tz_localize(None).dt.normalize()
    tarde = (~t.solo_dia) & ((local.dt.hour * 60 + local.dt.minute) > 17 * 60 + 35)
    # sesión en cuyo cierre ya se conoce la noticia (si salió tras el cierre, la siguiente)
    t['dia'] = np.where(t.solo_dia, t.ts.dt.tz_localize(None).dt.normalize(), dia + pd.to_timedelta(tarde.astype(int), 'D'))
    t['dia'] = pd.to_datetime(t['dia'])
    return t.drop_duplicates(['titulo']).reset_index(drop=True)


def sucesos(t: pd.DataFrame) -> pd.DataFrame:
    out = []
    for fila in t.itertuples(index=False):
        for h in v.analizar(fila.titulo, '', 'es', False):
            if h['via'] != 'empresa' or not h['simbolo'].endswith('.MC'):
                continue
            out.append((h['simbolo'], h['tipo'], h['signo'], h['ya'], fila.dia, fila.fuente, fila.titulo, fila.solo_dia))
    e = pd.DataFrame(out, columns=['simbolo', 'tipo', 'signo', 'ya', 'dia', 'fuente', 'titulo', 'solo_dia'])
    return e


def medir(e: pd.DataFrame) -> pd.DataFrame:
    filas = []
    for (s, tipo), g in e.groupby(['simbolo', 'tipo']):
        d = precios(s)
        if d is None or len(d) < 300:
            continue
        fechas = d.fecha.to_numpy()
        c, o, ix, liq = d.c.to_numpy(), d.o.to_numpy(), d.ix.to_numpy(), d.liq20.to_numpy()
        ultimo = -100
        for dia, gg in g.sort_values('dia').groupby('dia'):
            i = int(np.searchsorted(fechas, np.datetime64(dia), side='left'))
            if i >= len(fechas) or (fechas[i] - np.datetime64(dia)) > np.timedelta64(4, 'D'):
                continue
            if i - ultimo <= 5:      # la misma historia repetida en días seguidos: cuenta una vez
                continue
            if i < 3 or i + 11 >= len(c):
                continue
            ultimo = i

            def exc(a, b, pa=c, pb=c):
                return (pb[b] / pa[a] - 1) * 100 - (ix[b] / ix[a] - 1) * 100

            saltos = np.abs(c[i - 2:i + 11] / c[i - 3:i + 10] - 1)
            if np.nanmax(saltos) > 0.5 or not np.isfinite(liq[i - 1]):
                continue
            filas.append({
                'simbolo': s, 'tipo': tipo, 'signo': int(gg.signo.iloc[0]), 'ya': bool(gg.ya.any()),
                'dia': dia, 'medios': gg.fuente.nunique(), 'titulo': gg.titulo.iloc[0],
                'liq': liq[i - 1],
                'previo': exc(i - 2, i - 1), 'r0': exc(i - 1, i), 'r1': exc(i, i + 1),
                'reaccion': exc(i - 1, i + 1),
                'deriva3': exc(i + 1, i + 4), 'deriva5': exc(i + 1, i + 6), 'deriva10': exc(i + 1, i + 11),
                # comprar en la apertura del día siguiente a la noticia y vender 3 sesiones después
                'apertura3': (c[i + 3] / o[i + 1] - 1) * 100 - (ix[i + 3] / ix[i] - 1) * 100,
                'desde_cierre3': exc(i, i + 3),
            })
    return pd.DataFrame(filas)


def resumen(m: pd.DataFrame, por=('tipo',), minimo=25) -> pd.DataFrame:
    filas = []
    for clave, g in m.groupby(list(por)):
        if len(g) < minimo:
            continue
        s = int(np.sign(g.signo.iloc[0])) or 1
        d3 = g.deriva3
        filas.append({
            **dict(zip(por, clave if isinstance(clave, tuple) else (clave,))),
            'casos': len(g), 'signo': int(g.signo.iloc[0]),
            'día antes': g.previo.mean(), 'día noticia': g.r0.mean(), 'día sig.': g.r1.mean(),
            'reacción 2d': g.reaccion.mean(),
            'deriva 3d': d3.mean(), 'deriva 5d': g.deriva5.mean(), 'deriva 10d': g.deriva10.mean(),
            'a favor 3d %': (d3 * s > 0).mean() * 100,
            't deriva3': d3.mean() / (d3.std() / np.sqrt(len(g))) if d3.std() > 0 else 0,
            'compra apertura 3d': g.apertura3.mean(),
            'mediana deriva3': d3.median(),
        })
    return pd.DataFrame(filas).sort_values('casos', ascending=False)


if __name__ == '__main__':
    t = leer()
    print(f'{len(t)} titulares distintos de {t.consulta.nunique()} empresas, '
          f'{t.dia.min().date()} a {t.dia.max().date()}; con hora exacta {100 - t.solo_dia.mean() * 100:.0f} %')
    e = sucesos(t)
    print(f'{len(e)} menciones de empresa; con hecho reconocido {(e.tipo != "mencion").sum()}')
    print(e.tipo.value_counts().head(30).to_string())
    m = medir(e)
    m.to_pickle('./sucesos.pkl')
    pd.set_option('display.width', 250)
    print(f'\n{len(m)} sucesos medidos (uno por valor, tipo y semana)')
    print(resumen(m).round(2).to_string(index=False))
    print('\n-- Solo valores con más de 500.000 € negociados al día')
    print(resumen(m[m.liq >= 5e5]).round(2).to_string(index=False))
    print('\n-- Contado por 2 o más medios')
    print(resumen(m[m.medios >= 2]).round(2).to_string(index=False))
    r = resumen(m, minimo=40)
    hist = {f.tipo: {'casos': int(f.casos), 'reaccion': round(float(f['reacción 2d']), 2),
                     'deriva3': round(float(f['deriva 3d']), 2), 'favor3': round(float(f['a favor 3d %']), 0),
                     'apertura3': round(float(f['compra apertura 3d']), 2)}
            for f in r.itertuples(index=False) if False} if False else {}
    for _, f in r.iterrows():
        hist[f['tipo']] = {'casos': int(f['casos']), 'reaccion': round(float(f['reacción 2d']), 2),
                           'deriva3': round(float(f['deriva 3d']), 2), 'favor3': round(float(f['a favor 3d %']), 0),
                           'apertura3': round(float(f['compra apertura 3d']), 2)}
    json.dump(hist, open('./historico_noticias.json', 'w'), ensure_ascii=False, indent=1)
    print('\nguardado historico_noticias.json con', len(hist), 'tipos')
