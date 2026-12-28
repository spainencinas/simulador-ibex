"""Banco de pruebas local de salidas: carga históricos, señales y puntuaciones exportados
por la app y simula variantes con libseguir.so (réplica de medirSalidas)."""
import ctypes, os
import numpy as np
import pandas as pd

DATOS = '/home/claude/investigacion/historico2/datos'
RES = '/home/claude/trabajo/senales/reservado'
AQUI = os.path.dirname(os.path.abspath(__file__))
lib = ctypes.CDLL(os.path.join(AQUI, 'libseguir.so'))
PD = np.ctypeslib.ndpointer(dtype=np.float64, flags='C_CONTIGUOUS')
PI = np.ctypeslib.ndpointer(dtype=np.int32, flags='C_CONTIGUOUS')
PL = np.ctypeslib.ndpointer(dtype=np.int64, flags='C_CONTIGUOUS')
lib.medir.argtypes = [PD, PD, PD, PD, PD, PD, PL, PI, ctypes.c_int, PI, PI, PD, PD, PD, PD,
                      PD, PI, PI, PI, PD, PD]
lib.medir.restype = None

CAMPOS = ['modo', 'distancia', 'desde', 'potencia', 'factor', 'ritmo', 'paso', 'desde2', 'ritmo2',
          'conObjetivo', 'objetivoR', 'plazo', 'fuerte', 'puntosMin', 'movil', 'margenR',
          'prorroga', 'tope', 'flojo', 'flojoDesde', 'ritmoFuerte', 'maxdias', 'movilDesde',
          'objMaxR', 'fuerte2', 'fuertePr', 'objPaso', 'sfModo', 'sfDesde', 'sfG', 'sfK']
POR_DEFECTO = dict(modo=2, distancia=1.0, desde=0.0, potencia=1.0, factor=0.5, ritmo=0.5,
                   paso=0.1, desde2=2.0, ritmo2=-1.0, conObjetivo=1, objetivoR=-1.0, plazo=40,
                   fuerte=0, puntosMin=4.5, movil=0, margenR=2.0, prorroga=0, tope=120,
                   flojo=-1.0, flojoDesde=1.0, ritmoFuerte=-1.0, maxdias=5, movilDesde=-99.0,
                   objMaxR=-1.0, fuerte2=0, fuertePr=0, objPaso=-1.0, sfModo=0, sfDesde=10, sfG=99.0, sfK=10)
FUERTE = {None: 0, 'siempre': 1, 'ritmo': 2, 'maximos': 3, 'puntos': 4, 'ritmo+max': 5,
          'sobre14': 6, 'mm14sube': 7, 'protegida': 8, 'ganaR': 9, 'ganando': 10}
MODO = {'no': 0, 'cierre': 1, 'curva': 2}


def archivo(s):
    return ''.join(ch if ch.isalnum() else '_' for ch in s)


def serie(s):
    df = pd.read_csv(f'{DATOS}/{archivo(s)}.csv', header=None, names=['f', 'o', 'h', 'l', 'c', 'v'])
    return df


class Mercado:
    def __init__(self, nombre):
        self.nombre = nombre
        sen = pd.read_csv(f'{RES}/senales_{nombre}.csv')
        simbolos = sorted(sen.simbolo.unique())
        self.simbolos = simbolos
        o, h, l, c, mm, pt, ini, lon, fechas = [], [], [], [], [], [], [], [], {}
        pos = 0
        puntos = pd.read_csv(f'{RES}/puntos_{nombre}.csv')
        self.puntos_df = puntos
        por_simbolo = {s: g for s, g in puntos.groupby('simbolo')}
        self.df = {}
        for s in simbolos:
            d = serie(s)
            self.df[s] = d
            n = len(d)
            cs = d.c.values.astype(float)
            m = np.full(n, np.nan)
            if n >= 14:
                cum = np.cumsum(cs)
                m[13:] = (cum[13:] - np.concatenate(([0.0], cum[:-14]))) / 14
            p = np.full(n, np.nan)
            g = por_simbolo.get(s)
            f = d.f.values
            if g is not None:
                donde = np.searchsorted(f, g.fecha.values)
                ok = (donde < n)
                ok[ok] &= f[donde[ok]] == g.fecha.values[ok]
                p[donde[ok]] = g.puntos.values[ok]
            o.append(d.o.values.astype(float)); h.append(d.h.values.astype(float))
            l.append(d.l.values.astype(float)); c.append(cs); mm.append(m); pt.append(p)
            ini.append(pos); lon.append(n); pos += n
            fechas[s] = f
        self.o, self.h, self.l, self.c = (np.ascontiguousarray(np.concatenate(x)) for x in (o, h, l, c))
        self.mm14 = np.ascontiguousarray(np.concatenate(mm))
        self.puntos = np.ascontiguousarray(np.concatenate(pt))
        self.ini = np.array(ini, dtype=np.int64)
        self.lon = np.array(lon, dtype=np.int32)
        self.fechas = fechas
        num = {s: k for k, s in enumerate(simbolos)}
        sen['val'] = sen.simbolo.map(num).astype(np.int32)
        idx = np.empty(len(sen), dtype=np.int32)
        for s, g in sen.groupby('simbolo'):
            f = fechas[s]
            donde = np.searchsorted(f, g.compra.values)
            assert (f[donde] == g.compra.values).all(), s
            idx[g.index.values] = donde
        sen['idx'] = idx
        self.sen = sen
        self.n = len(sen)
        ind = serie('^IBEX' if nombre == 'espana' else '^NDX')
        self.ind_f = ind.f.values; self.ind_c = ind.c.values.astype(float)
        k = np.searchsorted(self.ind_f, sen.senal.values)
        self.ind_entrada = self.ind_c[np.clip(k, 0, len(ind) - 1)]
        self.mitad = (sen.compra.values >= 20160101).astype(int)

    def medir(self, **kw):
        p = dict(POR_DEFECTO)
        for k, v in kw.items():
            if k in ('fuerte', 'fuerte2', 'fuertePr'):
                v = FUERTE[v]
            if k == 'modo':
                v = MODO[v]
            if k == 'objetivo':   # objetivo=False -> sin objetivo
                k, v = 'conObjetivo', 1 if v else 0
            assert k in p, k
            p[k] = v
        pa = np.array([float(p[k]) for k in CAMPOS])
        n = self.n
        r = np.empty(n); ses = np.empty(n, dtype=np.int32); tipo = np.empty(n, dtype=np.int32)
        xs = np.empty(n, dtype=np.int32); sf = np.empty(n); of = np.empty(n)
        s = self.sen
        lib.medir(self.o, self.h, self.l, self.c, self.mm14, self.puntos, self.ini, self.lon, n,
                  np.ascontiguousarray(s.val.values), np.ascontiguousarray(s.idx.values),
                  np.ascontiguousarray(s.entrada.values), np.ascontiguousarray(s.stop.values),
                  np.ascontiguousarray(s.objetivo.values), pa, r, ses, tipo, xs, sf, of)
        # Resultado frente al índice en los mismos días (de la señal a la venta)
        fsal = np.array([self.fechas[sym][x] if x >= 0 else 0 for sym, x in zip(s.simbolo.values, xs)])
        k = np.clip(np.searchsorted(self.ind_f, fsal, side='right') - 1, 0, len(self.ind_c) - 1)
        exc = r - (self.ind_c[k] / self.ind_entrada - 1) * 100
        return pd.DataFrame({'r': r, 'ses': ses, 'tipo': tipo, 'x': xs, 'stop': sf, 'obj': of,
                             'exc': exc, 'fsal': fsal})


def resumen(res, base=None, mitad=None):
    ok = ~np.isnan(res.r.values)
    r = res.r.values[ok]
    n = len(r)
    d = dict(n=n, media=r.mean(), err=r.std() / np.sqrt(n), aciertos=(r > 0).mean() * 100,
             ses=res.ses.values[ok].mean(), porses=r.sum() / res.ses.values[ok].sum() * 100,
             pierde=r[r <= 0].mean(), gana=r[r > 0].mean(),
             stop=(res.tipo.values[ok] == 0).mean() * 100, obj=(res.tipo.values[ok] == 1).mean() * 100,
             plazo=(res.tipo.values[ok] == 2).mean() * 100)
    d['exc'] = np.nanmean(res.exc.values[ok])
    if base is not None:
        ambos = ok & ~np.isnan(base.r.values)
        dif = res.r.values[ambos] - base.r.values[ambos]
        d['dif'] = dif.mean(); d['dif_err'] = dif.std() / np.sqrt(len(dif))
    if mitad is not None:
        for m in (0, 1):
            x = res.r.values[ok & (mitad == m)]
            d[f'm{m + 1}'] = x.mean()
    return d


def linea(nombre, d):
    t = f"{nombre:<46} {d['media']:+.2f}"
    if 'dif' in d:
        t += f" ({d['dif']:+.2f} ± {d['dif_err']:.2f})"
    t += f"  índ {d['exc']:+.2f}"
    t += (f"  ac {d['aciertos']:.1f}  pier {d['pierde']:+.2f}  gana {d['gana']:+.2f}  "
          f"ses {d['ses']:.1f}  /ses {d['porses']:+.1f}  s/o/p {d['stop']:.0f}/{d['obj']:.0f}/{d['plazo']:.0f}")
    if 'm1' in d:
        t += f"  mitades {d['m1']:+.2f} {d['m2']:+.2f}"
    return t
