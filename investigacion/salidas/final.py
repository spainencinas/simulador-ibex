from sim import *
M = {n: Mercado(n) for n in ('espana', 'eeuu')}
mov = dict(fuerte='ritmo', movil=1, margenR=3.0, objPaso=0.5, prorroga=1, fuertePr='ganando', tope=120)
V = [
    ('ahora (0.7.8)', dict(ritmo2=0.75, desde2=4.0, **mov)),
    ('antes (0.7.6-0.7.7)', {}),
    ('fijo', dict(modo='cierre', distancia=99.0, **mov)),
    ('pegado (0,75 desde 1R)', dict(ritmo=0.75, **mov)),
    ('sin acelerar (0,5 siempre)', dict(**mov)),
    ('solo objetivo móvil (sin prórroga)', dict(fuerte='ritmo', movil=1, margenR=3.0, objPaso=0.5, ritmo2=0.75, desde2=4.0)),
    ('solo prórroga (objetivo fijo 4R)', dict(prorroga=1, fuertePr='ganando', fuerte='siempre', ritmo2=0.75, desde2=4.0)),
]
for n, m in M.items():
    base = m.medir()
    print(f'\n== {n} · {m.n} operaciones ==')
    for nombre, kw in V:
        r = m.medir(**kw)
        d = resumen(r, base, m.mitad)
        print(linea(nombre, d), f" err {d['err']:.2f}")
