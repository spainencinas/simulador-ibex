from sim import *
M = {n: Mercado(n) for n in ('espana', 'eeuu')}
mov = dict(fuerte='ritmo', movil=1, margenR=3.0, objPaso=0.5, prorroga=1, fuertePr='ganando', tope=120)
for n, m in M.items():
    base = m.medir(**mov)
    print(f'\n== {n}: aceleración del stop (diferencia con no acelerar) ==')
    g = (m.sen.objetivo.values * 0)  # placeholder
    for d2 in (3.0, 4.0, 5.0, 6.0, 8.0):
        for r2 in (0.75, 1.0):
            r = m.medir(ritmo2=r2, desde2=d2, **mov)
            d = resumen(r, base, m.mitad)
            print(f"  desde {d2:g}R a {r2:g}: {d['media']:+.2f} ({d['dif']:+.3f} ± {d['dif_err']:.3f})  mitades {d['m1']:+.2f} {d['m2']:+.2f}  ses {d['ses']:.1f}")
    # ¿cuántas operaciones llegan a cerrar por encima de 4R, 5R, 6R?
    r = m.medir(**mov)
    s = m.sen
    R = (s.entrada.values - s.stop.values) / s.entrada.values * 100
    print('  riesgo medio por operación (R): %.2f %% (mediana %.2f)' % (R.mean(), np.median(R)))
    print('  ganan más de 4R: %.1f %%; más de 6R: %.1f %%' % ((r.r.values > 4 * R).mean() * 100, (r.r.values > 6 * R).mean() * 100))
