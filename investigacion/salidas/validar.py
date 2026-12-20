import time, numpy as np
from sim import *
for nombre in ('espana', 'eeuu'):
    t = time.time(); m = Mercado(nombre); t1 = time.time() - t
    t = time.time(); b = m.medir(); t2 = time.time() - t
    s = m.sen
    ok = ~np.isnan(b.r.values)
    dif = np.abs(b.r.values - s.r.values)
    print(nombre, 'señales', m.n, 'carga %.1fs' % t1, 'medir %.3fs' % t2, 'sin salida', (~ok).sum())
    print('  media dart %.4f  local %.4f' % (s.r.mean(), np.nanmean(b.r.values)))
    print('  iguales (<0.01): %d de %d; sesiones distintas %d; tipo distinto %d' % (
        (dif < 0.01).sum(), m.n, (b.ses.values != s.sesiones.values).sum(), (b.tipo.values != s.tipo.values).sum()))
    malas = s[(dif >= 0.01) | np.isnan(dif)]
    print(malas.head(6).to_string()); print(b[(dif >= 0.01) | np.isnan(dif)].head(6).to_string())
    print(' ', linea('base', resumen(b, mitad=m.mitad)))
