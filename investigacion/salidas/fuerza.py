from sim import *
M = {n: Mercado(n) for n in ('espana', 'eeuu')}
ahora = dict(fuerte='ritmo', movil=1, margenR=3.0, objPaso=0.5, prorroga=1, fuertePr='ganando', tope=120, ritmo2=0.75, desde2=4.0)
for n, m in M.items():
    base = m.medir(**ahora); b = resumen(base)
    print(f"\n== {n}: ahora media {b['media']:+.3f} ses {b['ses']:.1f} por sesión {b['porses']:+.4f} aciertos {b['aciertos']:.0f}")
    filas = []
    for modo, nom in ((1,'tiempo'),(2,'bajo14'),(3,'parado'),(4,'bajo14yparado'),(5,'bajo14oparado')):
        for desde in (5, 8, 10, 15, 20):
            for g in (0.0, 0.5, 1.0, 99.0):
                for k in ((8, 12, 16) if modo in (3,4,5) else (0,)):
                    r = m.medir(sfModo=modo, sfDesde=desde, sfG=g, sfK=k, **ahora)
                    d = resumen(r, base, m.mitad)
                    ok = ~np.isnan(r.r.values)
                    filas.append((d['porses'], nom, desde, g, k, d['media'], d['dif'], d['dif_err'], d['ses'], d['m1'], d['m2'], (r.tipo.values[ok]==3).mean()*100, d['aciertos']))
    filas.sort(reverse=True)
    print(' mejores por rentabilidad por sesión:')
    for f in filas[:12]:
        print("  %-14s desde %2d g<%4.1f k %2d: media %+.3f (dif %+.3f ± %.3f) ses %.1f por ses %+.4f mitades %+.2f %+.2f  vendidas así %.0f%% aciertos %.0f" % (f[1],f[2],f[3],f[4],f[5],f[6],f[7],f[8],f[0],f[9],f[10],f[11],f[12]))
    filas.sort(key=lambda f:-f[5])
    print(' mejores por media por operación:')
    for f in filas[:6]:
        print("  %-14s desde %2d g<%4.1f k %2d: media %+.3f (dif %+.3f ± %.3f) ses %.1f por ses %+.4f mitades %+.2f %+.2f  vendidas así %.0f%%" % (f[1],f[2],f[3],f[4],f[5],f[6],f[7],f[8],f[0],f[9],f[10],f[11]))
