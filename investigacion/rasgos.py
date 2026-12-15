"""Construye la tabla de investigación: una fila por valor y día con lo que
se sabía al cierre de ese día (rasgos) y lo que pasó después (etiquetas).

Todas las definiciones son sencillas (medias simples) para poder repetirlas
exactamente en la app.
"""
from __future__ import annotations

import sys
import numpy as np
import pandas as pd

import cargar

SUBIDA = 0.03


def _roll(x: pd.Series, n: int, f: str, minp: int | None = None) -> pd.Series:
    return getattr(x.rolling(n, min_periods=minp or n), f)()


def rasgos_valor(df: pd.DataFrame, div: pd.DataFrame) -> pd.DataFrame:
    df = cargar.limpiar(df)
    o, h, l, c, v = df.o, df.h, df.l, df.c, df.v
    n = len(df)
    r = pd.DataFrame({'fecha': df.fecha, 'o': o, 'h': h, 'l': l, 'c': c, 'v': v})
    c1 = c.shift(1)
    ret1 = c / c1 - 1
    tr = pd.concat([h - l, (h - c1).abs(), (l - c1).abs()], axis=1).max(axis=1)
    tr.iloc[0] = (h - l).iloc[0]
    atr14 = _roll(tr, 14, 'mean')
    atrp = atr14 / c
    r['ret1'] = ret1
    r['atrp'] = atrp
    r['atr'] = atr14
    # --- volatilidad
    r['compresion'] = _roll(tr, 5, 'mean') / _roll(tr, 50, 'mean')
    r['rango_atr'] = (h - l) / atr14
    rango = h - l
    r['nr7'] = (rango <= _roll(rango, 7, 'min') + 1e-12).astype(float)
    ma20 = _roll(c, 20, 'mean')
    bb = 4 * _roll(c, 20, 'std') / ma20
    r['bb_rel'] = bb / _roll(bb, 120, 'median')
    r['vol20_60'] = _roll(ret1, 20, 'std') / _roll(ret1, 60, 'std')
    # --- impulso (en unidades de volatilidad)
    for k in (3, 5, 10, 20, 60, 120, 250):
        r[f'r{k}'] = (c / c.shift(k) - 1) / (atrp * np.sqrt(k))
    r['r1n'] = ret1 / atrp.shift(1)
    r['r2n'] = ret1.shift(1) / atrp.shift(2)
    mx20, mn20 = _roll(h, 20, 'max'), _roll(l, 20, 'min')
    mx250, mn250 = _roll(h, 250, 'max'), _roll(l, 250, 'min')
    r['dist_max20'] = (c / mx20 - 1) / atrp
    r['dist_min20'] = (c / mn20 - 1) / atrp
    r['dist_max250'] = c / mx250 - 1
    r['dist_min250'] = c / mn250 - 1
    r['pos250'] = (c - mn250) / (mx250 - mn250).replace(0, np.nan)
    sube = ret1.clip(lower=0)
    baja = (-ret1).clip(lower=0)
    for k in (2, 14):
        g, p = _roll(sube, k, 'mean'), _roll(baja, k, 'mean')
        r[f'rsi{k}'] = 100 * g / (g + p).replace(0, np.nan)
        r[f'rsi{k}'] = r[f'rsi{k}'].fillna(50)
    mm14, mm50, mm200 = _roll(c, 14, 'mean'), _roll(c, 50, 'mean'), _roll(c, 200, 'mean')
    r['dist_mm14'] = (c / mm14 - 1) / atrp
    r['dist_mm50'] = (c / mm50 - 1) / atrp
    r['dist_mm200'] = c / mm200 - 1
    r['pend_mm200'] = mm200 / mm200.shift(20) - 1
    r['mm50_200'] = mm50 / mm200 - 1
    # --- volumen
    vmed20 = _roll(v.shift(1), 20, 'mean')
    r['volrel'] = v / vmed20.replace(0, np.nan)
    r['vol5_60'] = _roll(v, 5, 'mean') / _roll(v, 60, 'mean').replace(0, np.nan)
    signo = np.sign(ret1.fillna(0))
    r['acum20'] = _roll(v * signo, 20, 'sum') / _roll(v, 20, 'sum').replace(0, np.nan)
    r['liq20'] = _roll(c * v, 20, 'mean')
    r['sin_vol20'] = _roll((v <= 0).astype(float), 20, 'mean')
    # --- vela de hoy
    ancho = (h - l)
    r['clv'] = ((c - l) / ancho.replace(0, np.nan)).fillna(0.5)
    r['cuerpo'] = ((c - o) / ancho.replace(0, np.nan)).fillna(0.0)
    r['hueco'] = (o / c1 - 1) / atrp.shift(1)
    s = np.sign(ret1.fillna(0).to_numpy())
    racha = np.zeros(n)
    for i in range(1, n):
        if s[i] == 0:
            racha[i] = 0
        elif s[i] == np.sign(racha[i - 1]):
            racha[i] = racha[i - 1] + s[i]
        else:
            racha[i] = s[i]
    r['racha'] = racha
    # --- costumbre del propio valor
    up3 = (ret1 >= SUBIDA).astype(float)
    dn3 = (ret1 <= -SUBIDA).astype(float)
    r['frec_up250'] = _roll(up3, 250, 'mean')
    r['frec_dn250'] = _roll(dn3, 250, 'mean')
    r['frec_up60'] = _roll(up3, 60, 'mean')
    r['frec_up20'] = _roll(up3, 20, 'mean')
    r['frec_dn20'] = _roll(dn3, 20, 'mean')
    r['max_ret20'] = _roll(ret1, 20, 'max') / atrp
    r['min_ret20'] = _roll(ret1, 20, 'min') / atrp
    r['up3_hoy'] = up3
    r['dn3_hoy'] = dn3
    # --- posible cita fija (resultados): movimiento anormal hace ~1 trimestre o ~1 año
    anormal = ((ret1.abs() > 2.5 * atrp.shift(1)) | (r['volrel'] > 3)).astype(float)
    cita = np.zeros(n)
    a = anormal.to_numpy()
    for d in (61, 62, 63, 64, 65, 66, 125, 126, 127, 128, 250, 251, 252, 253, 254):
        cita[d - 1:] += a[:n - d + 1] if d > 1 else a
    # cita[t] cuenta anormales en t+1-d: ¿mañana "toca"?
    r['cita'] = np.minimum(cita, 3)
    # --- estacionalidad: qué hizo este valor en las 5 sesiones siguientes a
    #     esta misma fecha en años anteriores
    f5 = (c.shift(-5) / c - 1).to_numpy()
    f1 = (c.shift(-1) / c - 1).to_numpy()
    fechas = df.fecha.to_numpy()
    est5 = np.full(n, np.nan)
    est5pos = np.full(n, np.nan)
    est1 = np.full(n, np.nan)
    for k in range(1, 11):
        pass
    idxs = []
    for k in range(1, 11):
        objetivo = fechas - np.timedelta64(365 * k + k // 4, 'D')
        j = np.searchsorted(fechas, objetivo, side='right') - 1
        ok = (j >= 0) & ((objetivo - fechas[np.clip(j, 0, n - 1)]) <= np.timedelta64(6, 'D'))
        idxs.append(np.where(ok, j, -1))
    idxs = np.array(idxs)  # 10 x n
    v5 = np.where(idxs >= 0, f5[np.clip(idxs, 0, n - 1)], np.nan)
    v1 = np.where(idxs >= 0, f1[np.clip(idxs, 0, n - 1)], np.nan)
    cuenta = np.sum(~np.isnan(v5), axis=0)
    with np.errstate(invalid='ignore', divide='ignore'):
        est5 = np.where(cuenta >= 5, np.nanmean(v5, axis=0), np.nan)
        est5pos = np.where(cuenta >= 5, np.nanmean(v5 > 0, axis=0) * 10 / np.maximum(cuenta, 1) * (cuenta / 10), np.nan)
        est1 = np.where(cuenta >= 5, np.nanmean(v1, axis=0), np.nan)
    pos = np.nansum(v5 > 0, axis=0)
    r['est5'] = est5 / (atrp.to_numpy() * np.sqrt(5))
    r['est5pos'] = np.where(cuenta >= 5, pos / np.maximum(cuenta, 1), np.nan)
    r['est_n'] = cuenta
    # --- dividendo estimado: aniversario de un ex-dividendo del año pasado en los próximos 15 días
    prox = np.full(n, 99.0)
    if len(div):
        ex = div.fecha.to_numpy()
        aniv = np.sort(ex + np.timedelta64(365, 'D'))
        j = np.searchsorted(aniv, fechas, side='right')  # primer aniversario > fecha
        ok = j < len(aniv)
        dias = (aniv[np.clip(j, 0, len(aniv) - 1)] - fechas) / np.timedelta64(1, 'D')
        # solo cuenta si ese ex-dividendo original ya era conocido (ocurrió hace <= 365 días)
        prox = np.where(ok, dias, 99.0)
    r['div_dias'] = np.minimum(prox, 99)
    # --- calendario (de la sesión siguiente)
    sig = df.fecha.shift(-1)
    r['dias_sig'] = (sig - df.fecha).dt.days
    r['dow'] = df.fecha.dt.dayofweek
    r['mes'] = df.fecha.dt.month
    r['dia_mes'] = df.fecha.dt.day
    # --- etiquetas: lo que pasó después
    for k in range(1, 6):
        r[f'o{k}'] = o.shift(-k)
        r[f'h{k}'] = h.shift(-k)
        r[f'l{k}'] = l.shift(-k)
        r[f'c{k}'] = c.shift(-k)
    r['v1'] = v.shift(-1)
    r['y1'] = c.shift(-1) / c - 1
    r['salto30'] = _roll(((ret1 > 0.5) | (ret1 < -0.5)).astype(float), 30, 'max')
    r['i'] = np.arange(n)
    return r


def construir(grupos: list[str]) -> pd.DataFrame:
    val = cargar.valores()
    partes = []
    for _, fila in val[val.grupo.isin(grupos)].iterrows():
        s = fila.simbolo
        df = cargar.serie(s)
        if len(df) < 300:
            continue
        r = rasgos_valor(df, cargar.dividendos(s))
        r['simbolo'] = s
        r['grupo'] = fila.grupo
        partes.append(r)
    t = pd.concat(partes, ignore_index=True)
    return t


def contexto(t: pd.DataFrame, indice: str, extra: dict[str, str]) -> pd.DataFrame:
    """Añade el índice de su bolsa y lo que hizo el conjunto del mercado ese día."""
    ix = cargar.limpiar(cargar.serie(indice))
    c = ix.c
    tr = pd.concat([ix.h - ix.l, (ix.h - c.shift(1)).abs(), (ix.l - c.shift(1)).abs()], axis=1).max(axis=1)
    atrp = _roll(tr, 14, 'mean') / c
    m = pd.DataFrame({
        'fecha': ix.fecha,
        'ix_r1': (c / c.shift(1) - 1) / atrp.shift(1),
        'ix_r5': (c / c.shift(5) - 1) / (atrp * np.sqrt(5)),
        'ix_r20': (c / c.shift(20) - 1) / (atrp * np.sqrt(20)),
        'ix_mm200': c / _roll(c, 200, 'mean') - 1,
        'ix_atrp': atrp,
        'ix_comp': _roll(tr, 5, 'mean') / _roll(tr, 50, 'mean'),
    })
    for nombre, simb in extra.items():
        e = cargar.limpiar(cargar.serie(simb))
        e = pd.DataFrame({'fecha': e.fecha, nombre: e.c, nombre + '_r1': e.c / e.c.shift(1) - 1})
        m = pd.merge_asof(m.sort_values('fecha'), e.sort_values('fecha'), on='fecha',
                          direction='backward', tolerance=pd.Timedelta(days=5))
    t = t.merge(m, on='fecha', how='left')
    # Amplitud del mercado: solo con valores negociables y sin datos imposibles
    ok = ((t.liq20 >= 20000) & t.ret1.notna() & (t.ret1.abs() <= 0.5) & (t.c >= 0.20)
          & (t.v > 0) & (t.i >= 260))
    b = t[ok].copy()
    b['y1v'] = b.y1.where((b.y1.abs() <= 0.5) & (b.dias_sig <= 7))
    b['intra1v'] = (b.c1 / b.o1 - 1).where((b.y1.abs() <= 0.5) & (b.dias_sig <= 7))
    g = b.groupby('fecha')
    amp = pd.DataFrame({
        'mk_n': g.ret1.size(),
        'mk_ret1': g.ret1.mean(),
        'mk_med1': g.ret1.median(),
        'mk_sube': g.ret1.apply(lambda x: (x > 0).mean()),
        'mk_up3': g.up3_hoy.mean(),
        'mk_dn3': g.dn3_hoy.mean(),
        'mk_sobre50': g.dist_mm50.apply(lambda x: (x > 0).mean()),
        'mk_y1': g.y1v.mean(),
        'mk_intra1': g.intra1v.mean(),
    }).reset_index()
    amp['mk_up3_5'] = amp.mk_up3.rolling(5, min_periods=5).mean()
    amp['mk_ret5'] = amp.mk_ret1.rolling(5, min_periods=5).sum()
    t = t.merge(amp, on='fecha', how='left')
    t['rel1'] = (t.ret1 - t.mk_ret1) / t.atrp
    t['rango_dia'] = t.groupby('fecha').ret1.rank(pct=True)
    return t


def elegible(t: pd.DataFrame, liq_min: float = 20000.0) -> pd.Series:
    return ((t.i >= 260) & (t.c >= 0.20) & (t.liq20 >= liq_min) & (t.v > 0)
            & (t.salto30 == 0) & t.atrp.notna() & t.y1.notna() & (t.dias_sig <= 7)
            & (t.y1.abs() <= 0.5) & (t.sin_vol20 <= 0.2) & t.mk_n.notna() & (t.mk_n >= 5))


if __name__ == '__main__':
    for nombre, grupos, indice, extra in (
            ('es', ['ibex35', 'continuo'], '^IBEX', {'vix': '^VIX'}),
            ('us', ['nasdaq'], '^NDX', {'vix': '^VIX'})):
        t = construir(grupos)
        t = contexto(t, indice, extra)
        t['ok'] = elegible(t)
        t.to_pickle(f'./tabla_{nombre}.pkl')
        e = t[t.ok]
        print(nombre, 'filas', len(t), 'elegibles', len(e), 'valores', e.simbolo.nunique(),
              'desde', e.fecha.min().date(), 'hasta', e.fecha.max().date())
        print('  subida>=3%: {:.2%}  caída<=-3%: {:.2%}  media y1 {:.3%}'.format(
            (e.y1 >= SUBIDA).mean(), (e.y1 <= -SUBIDA).mean(), e.y1.mean()))
        por = e.groupby(e.fecha.dt.year).agg(n=('y1', 'size'), up=('y1', lambda x: (x >= SUBIDA).mean()),
                                            dn=('y1', lambda x: (x <= -SUBIDA).mean()), med=('y1', 'mean'))
        print(por.round(4).to_string())
