"""Qué hizo cada valor después de que un podcast lo nombrara (en el título o en las notas
del episodio), frente a su índice y frente a lo que ese mismo valor hacía de media ese
año. Entrada: menciones.pkl (de menciones_podcasts.py) y el histórico de precios.
Uso (desde investigacion/): python3 estudio_podcasts.py"""
from __future__ import annotations

import sys

sys.path.insert(0, '.')
import numpy as np
import pandas as pd

import cargar

DIR = 'podcasts'  # episodios.tsv y canales.tsv (rama podcasts-output, descifrados): no se guardan en el repositorio
HORIZONTES = (1, 5, 20, 60)
pd.set_option('display.width', 250)
pd.set_option('display.max_colwidth', 50)
pd.set_option('display.max_rows', 400)

_indices = {}
_series: dict[str, pd.DataFrame | None] = {}


def indice(s: str) -> pd.Series:
    k = '^IBEX' if s.endswith('.MC') else '^NDX'
    if k not in _indices:
        _indices[k] = cargar.limpiar(cargar.serie(k)).set_index('fecha').c
    return _indices[k]


def precios(s: str):
    if s not in _series:
        try:
            d = cargar.limpiar(cargar.serie(s))
            d['ix'] = indice(s).reindex(d.fecha).ffill().to_numpy()
            d = d[d.ix.notna()].reset_index(drop=True)
            # Exceso frente al índice a cada horizonte y su media por año (lo normal en ese valor)
            c, ix = d.c.to_numpy(), d.ix.to_numpy()
            # Datos rotos (saltos imposibles de un día para otro): no vale nada de lo de alrededor
            salto = np.zeros(len(d), bool)
            salto[1:] = np.abs(c[1:] / c[:-1] - 1) > 0.6
            malo = np.zeros(len(d), bool)
            for j in np.flatnonzero(salto):
                malo[max(0, j - 62):j + 62] = True
            d['malo'] = malo
            for k in HORIZONTES:
                e = np.full(len(d), np.nan)
                e[:-k] = ((c[k:] / c[:-k]) - (ix[k:] / ix[:-k])) * 100
                e[malo] = np.nan
                d[f'e{k}'] = e
            _series[s] = d
        except Exception:  # noqa: BLE001
            _series[s] = None
    return _series[s]


def sucesos() -> pd.DataFrame:
    m = pd.read_pickle(f'{DIR}/menciones.pkl')
    filas = []
    for r in m.itertuples(index=False):
        tit = set(r.en_titulo)
        todas = tit | set(r.en_notas)
        for s in todas:
            filas.append((r.id, r.t, s, s in tit, len(todas), r.tono))
    e = pd.DataFrame(filas, columns=['id', 't', 'sim', 'titulo', 'n_emp', 'tono'])
    # Sesión en cuyo cierre el episodio ya estaba publicado
    es = e.sim.str.endswith('.MC')
    local = pd.Series(pd.NaT, index=e.index, dtype='datetime64[ns]')
    tarde = pd.Series(False, index=e.index)
    for mask, zona, cierre in ((es, 'Europe/Madrid', 17 * 60 + 35), (~es, 'America/New_York', 16 * 60)):
        loc = e.t[mask].dt.tz_convert(zona)
        local[mask] = loc.dt.tz_localize(None).dt.normalize()
        tarde[mask] = (loc.dt.hour * 60 + loc.dt.minute) > cierre
    e['dia'] = local + pd.to_timedelta(tarde.astype(int), 'D')
    return e


def medir(e: pd.DataFrame) -> pd.DataFrame:
    out = []
    for s, g in e.groupby('sim'):
        d = precios(s)
        if d is None or len(d) < 260:
            continue
        fechas = d.fecha.to_numpy()
        c, ix, malo = d.c.to_numpy(), d.ix.to_numpy(), d.malo.to_numpy()
        anio = d.fecha.dt.year.to_numpy()
        base = {k: d.groupby(d.fecha.dt.year)[f'e{k}'].mean() for k in HORIZONTES}
        pos = np.searchsorted(fechas, g.dia.to_numpy().astype('datetime64[ns]'))
        for (fila, i) in zip(g.itertuples(index=False), pos):
            if i >= len(d) or i < 21 or c[i] < 0.2 or malo[i]:
                continue
            if (fechas[i] - np.datetime64(fila.dia)) > np.timedelta64(6, 'D'):
                continue  # hueco de cotización
            r = {'id': fila.id, 'sim': s, 't0': fechas[i], 'titulo': fila.titulo, 'n_emp': fila.n_emp,
                 'tono': fila.tono, 'pre20': ((c[i] / c[i - 20]) - (ix[i] / ix[i - 20])) * 100,
                 'pre1': ((c[i] / c[i - 1]) - (ix[i] / ix[i - 1])) * 100}
            for k in HORIZONTES:
                x = d[f'e{k}'].to_numpy()[i]
                r[f'e{k}'] = x
                r[f'a{k}'] = x - base[k].get(anio[i], np.nan)
            out.append(r)
    r = pd.DataFrame(out)
    r['t0'] = pd.to_datetime(r.t0)
    r = r.drop_duplicates(['id', 'sim', 't0']).reset_index(drop=True)
    # Colas recortadas al 0,5 % por cada lado para que cuatro casos extremos no decidan la media
    for col in ['pre20', 'pre1'] + [f'a{k}' for k in HORIZONTES] + [f'e{k}' for k in HORIZONTES]:
        lo, hi = r[col].quantile(0.005), r[col].quantile(0.995)
        r[col] = r[col].clip(lo, hi)
    return r


def linea(g: pd.DataFrame, col: str) -> str:
    """Media y error típico agrupando por mes (los sucesos de un mismo mes no son independientes)."""
    x = g[[col, 't0']].dropna()
    if len(x) < 5:
        return '      —      '
    media = x[col].mean()
    grupos = (x[col] - media).groupby(x.t0.dt.to_period('M')).sum()
    se = np.sqrt((grupos ** 2).sum()) / len(x)
    return f'{media:+6.2f} ±{se:4.2f}'


def tabla(r: pd.DataFrame, por, titulo: str, minimo: int = 30, orden=None, cuantos: int = 60):
    print(f'\n## {titulo}')
    filas = []
    for clave, g in r.groupby(por):
        if len(g) < minimo:
            continue
        filas.append({'grupo': clave, 'casos': len(g), 'valores': g.sim.nunique(),
                      'antes 20': linea(g, 'pre20'), 'día': linea(g, 'pre1'),
                      **{f'+{k}': linea(g, f'a{k}') for k in HORIZONTES},
                      'a favor +20': f"{100 * (g.a20.dropna() > 0).mean():.0f} %"})
    t = pd.DataFrame(filas)
    if len(t) == 0:
        print('(sin casos)')
        return
    if orden == 'casos':
        t = t.sort_values('casos', ascending=False)
    print(t.head(cuantos).to_string(index=False))


def main():
    canales = pd.read_csv(f'{DIR}/canales.tsv', sep='\t', dtype=str, keep_default_na=False)
    canales['idi'] = canales.idioma.str[:2]
    e = sucesos()
    print(f'menciones: {len(e)} (en el título: {int(e.titulo.sum())}) · canales con alguna: {e.id.nunique()}')
    r = medir(e)
    r = r.merge(canales[['id', 'nombre', 'idi', 'pais', 'origen', 'canal']], on='id', how='left')
    # El mismo canal puede estar con dos fichas distintas en Apple: cada suceso, una sola vez
    antes = len(r)
    r = r.drop_duplicates(['canal', 'sim', 't0']).reset_index(drop=True)
    print(f'repetidos por canal duplicado: {antes - len(r)}')
    r['bolsa'] = np.where(r.sim.str.endswith('.MC'), 'española', 'Nasdaq')
    r['anio'] = r.t0.dt.year
    r.to_pickle(f'{DIR}/sucesos.pkl')
    print(f'sucesos medidos: {len(r)} · del {r.t0.min().date()} al {r.t0.max().date()} · valores: {r.sim.nunique()}')
    print(r.groupby(['bolsa', 'idi']).size().to_string())
    tabla(r, ['bolsa', 'idi'], 'Por bolsa del valor e idioma del podcast (exceso sobre lo normal del valor, %)', 30)
    tabla(r, ['bolsa', 'titulo'], 'Nombrado en el título (True) o solo en las notas (False)')
    tabla(r, ['bolsa', 'tono'], 'Por tono del título (+1 palabras favorables, −1 desfavorables)')
    # Atención: cuántos podcasts distintos nombran el valor esa misma sesión
    n_pod = r.groupby(['sim', 't0']).id.transform('nunique')
    r['podcasts_dia'] = np.where(n_pod >= 5, '5+', np.where(n_pod >= 3, '3-4', np.where(n_pod == 2, '2', '1')))
    tabla(r.drop_duplicates(['sim', 't0']), ['bolsa', 'podcasts_dia'], 'Por número de podcasts que lo nombran esa sesión (un caso por valor y día)')
    tabla(r, ['bolsa', 'anio'], 'Por año', 60)
    for bolsa in ('española', 'Nasdaq'):
        tabla(r[r.bolsa == bolsa], 'nombre', f'Por podcast · bolsa {bolsa} (los de más casos)', 60, orden='casos', cuantos=45)
        tabla(r[(r.bolsa == bolsa) & r.titulo], 'nombre', f'Por podcast, nombrado en el título · bolsa {bolsa}', 40, orden='casos', cuantos=30)


if __name__ == '__main__':
    main()
