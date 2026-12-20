from sim import *
M = {n: Mercado(n) for n in ('espana', 'eeuu')}
c = dict(fuerte='ritmo', movil=1, margenR=3.0, prorroga=1, fuertePr='ganando')
cands = [
    ('base (0.7.6)', {}),
    ('F1 móvil 3R + sigue si gana, tope 120', dict(**c)),
    ('F2 = F1 + 0,75 desde 4R', dict(ritmo2=0.75, desde2=4.0, **c)),
    ('F3 = F1 + 0,75 desde 3R', dict(ritmo2=0.75, desde2=3.0, **c)),
    ('F4 = F1 + 0,6 desde 1R', dict(ritmo=0.6, **c)),
    ('F5 = F1 con tope 180', dict(tope=180, **c)),
    ('F6 = F2 con tope 180', dict(ritmo2=0.75, desde2=4.0, tope=180, **c)),
    ('F7 = F1 + 0,75 desde 2R', dict(ritmo2=0.75, desde2=2.0, **c)),
    ('F8 = F1 + 0,75 desde 1R', dict(ritmo=0.75, **c)),
]
for n, m in M.items():
    base = m.medir()
    print(f'\n== candidatas · {n} ==')
    res = {}
    for nombre, kw in cands:
        res[nombre] = m.medir(**kw)
        print(linea(nombre, resumen(res[nombre], base, m.mitad)))
    # por años
    anio = m.sen.compra.values // 10000
    f2 = res['F2 = F1 + 0,75 desde 4R']
    print('  año   n     base    F2     dif')
    mejores = 0; total = 0
    for a in sorted(set(anio)):
        k = anio == a
        b = np.nanmean(base.r.values[k]); x = np.nanmean(f2.r.values[k])
        total += 1; mejores += x > b
        print(f'  {a} {k.sum():5d}  {b:+.2f}  {x:+.2f}  {x - b:+.2f}')
    print(f'  F2 mejor que la base en {mejores} de {total} años')
    # por forma de entrada
    for forma in ('L', 'M'):
        k = m.sen.forma.values == forma
        print(f'  entrada {forma}: n {k.sum()}  base {np.nanmean(base.r.values[k]):+.2f}  F2 {np.nanmean(f2.r.values[k]):+.2f}')
    # reparto de resultados de F2 frente a la base
    for nombre, r in (('base', base), ('F2', f2)):
        q = np.nanpercentile(r.r.values, [1, 5, 25, 50, 75, 95, 99])
        print(f'  {nombre}: percentiles 1/5/25/50/75/95/99 = ' + ' '.join(f'{x:+.1f}' for x in q),
              f' peor {np.nanmin(r.r.values):+.1f} mejor {np.nanmax(r.r.values):+.1f}',
              f' ses máx {r.ses.max()}  >40 ses: {(r.ses > 40).mean() * 100:.1f} %')
    # ¿cuánto aportan las mejores operaciones?
    for nombre, r in (('base', base), ('F2', f2)):
        x = np.sort(r.r.values[~np.isnan(r.r.values)])[::-1]
        top = int(len(x) * 0.01)
        print(f'  {nombre}: suma {x.sum():.0f}; el 1 % mejor aporta {x[:top].sum():.0f}; sin él la media sería {x[top:].mean():+.2f}')
