"""¿Las recomendaciones "flojas" (alaba a, apuesta por, ve potencial…) dicen algo cuando el
titular no nombra a ningún analista? ¿Y las noticias en condicional (podría, estudia…)?

La primera pregunta se midió con las reglas de la versión 0.7.1 (commit 708cd7f), que daban
por recomendación cualquiera de esas frases. Resultado: sin analista nombrado, +0,02 % el
día de la noticia (22 casos). Desde la 0.7.2 esas frases solo cuentan si el titular nombra
a un analista, así que con las reglas actuales el grupo "sin analista" sale vacío.

La segunda sigue valiendo: OPA en condicional +0,85 % el día de la noticia (58 casos) frente
a +0,77 % en firme (246 casos). Lo posible mueve el precio igual que lo firme."""
import sys
sys.path.insert(0, '.')
import numpy as np
import pandas as pd
import estudio
import vigilante

v = estudio.v
ANALISTAS = [vigilante.Patron(x) for x in '''analistas analista expertos broker brokers consenso recomendacion
recomendaciones jpmorgan goldman citi citigroup ubs barclays deutsche bofa hsbc jefferies berenberg kepler
bernstein alantra oddo exane bnp rbc bestinver gaesco intermoney mirabaud xtb moody fitch'''.split()] + [
    vigilante.Patron(x) for x in ['jp morgan', 'morgan stanley', 'bank of america', 'renta 4', 'societe generale',
                                  'precio objetivo', 'firma de analisis', 'casa de analisis', 'casas de analisis',
                                  'credit suisse', 'banco de inversion', 'gestoras', 'las firmas']]
COND = set('''podria podrian estudia estudian sopesa sopesan baraja barajan plantea plantean negocia negocian
explora exploran tantea tantean rumor rumores posible eventual prepara preparan ultima ultiman busca buscan
aspira opta optan quiere quieren pretende planea planean valora valoran analiza analizan'''.split())
FUERTES_OK = None

t = estudio.leer()
filas = []
for fila in t.itertuples(index=False):
    may = vigilante.palabras(fila.titulo)
    minus = [w.lower() for w in may]
    hs = [h for h in v.analizar(fila.titulo, '', 'es', False) if h['via'] == 'empresa' and h['simbolo'].endswith('.MC')]
    if not hs:
        continue
    fr = v.frases(may, minus, 'es')
    analista = any(p.aparece(may, minus) for p in ANALISTAS)
    cond = bool(COND & set(minus))
    for h in hs:
        frases = [' '.join(minus[i:f]) for r, i, f in fr if r['tipo'] == h['tipo']]
        filas.append((h['simbolo'], h['tipo'], h['signo'], h['ya'], fila.dia, fila.fuente, fila.titulo, fila.solo_dia,
                      analista, cond, '|'.join(frases)))
e = pd.DataFrame(filas, columns=['simbolo', 'tipo', 'signo', 'ya', 'dia', 'fuente', 'titulo', 'solo_dia', 'analista', 'cond', 'frases'])
e.to_pickle('./exp_recom_sucesos.pkl')
pd.set_option('display.width', 250); pd.set_option('display.max_colwidth', 120)

def mide(sub, etiqueta):
    m = estudio.medir(sub)
    if len(m) == 0:
        print(f'{etiqueta}: sin casos'); return
    for tipo, g in m.groupby('tipo'):
        if len(g) < 12:
            continue
        se = g.r0.std() / np.sqrt(len(g))
        print(f'{etiqueta:34s} {tipo:22s} casos {len(g):4d}  día noticia {g.r0.mean():+.2f} (t {g.r0.mean()/se:+.1f})  '
              f'reacción 2d {g.reaccion.mean():+.2f}  deriva 3d {g.deriva3.mean():+.2f}')

rec = e[e.tipo.isin(['recomendacion_mejora', 'recomendacion_rebaja'])]
print('recomendaciones:', len(rec), ' con analista nombrado:', int(rec.analista.sum()))
mide(rec[rec.analista], 'con analista')
mide(rec[~rec.analista], 'sin analista')
print('\nFrases más frecuentes SIN analista:')
print(rec[~rec.analista].groupby(['tipo', 'frases']).size().sort_values(ascending=False).head(40).to_string())
print('\nFrases más frecuentes CON analista:')
print(rec[rec.analista].groupby(['tipo', 'frases']).size().sort_values(ascending=False).head(30).to_string())
print('\n== Condicional (podría, estudia, negocia…) frente a hecho firme')
for tipo in ['opa', 'compra_empresa', 'contrato_ganado', 'negocio', 'recompra', 'dividendo']:
    sub = e[e.tipo == tipo]
    if len(sub) == 0:
        continue
    mide(sub[sub.cond], 'condicional')
    mide(sub[~sub.cond], 'firme')
print('\nEjemplos de recomendación sin analista:')
print(rec[~rec.analista].sample(25, random_state=3)[['simbolo', 'frases', 'titulo']].to_string(index=False))
