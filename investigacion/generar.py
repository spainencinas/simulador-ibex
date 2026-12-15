"""Genera, a partir de conocimiento.py: el JSON de la investigación, el archivo
Dart que lleva la app y los ejemplos con los que se comprueba que la app
entiende los titulares exactamente igual que la investigación."""
import json
import os
import random
import sys

sys.path.insert(0, '.')
import conocimiento
import vigilante

REPO = '..'
d = conocimiento.como_dict()
texto = json.dumps(d, ensure_ascii=False, separators=(',', ':'))
assert "'''" not in texto
json.dump(d, open('./conocimiento.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
json.dump(d, open(f'{REPO}/investigacion/conocimiento.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
with open(f'{REPO}/app/lib/noticias/conocimiento_datos.dart', 'w', encoding='utf-8') as f:
    f.write('/// GENERADO por investigacion/generar.py a partir de conocimiento.py. No editar a mano.\n')
    f.write('///\n/// Mapa de empresas, sectores, factores y reglas con el que el vigilante\n')
    f.write('/// entiende los titulares.\nlibrary;\n\n')
    f.write("const String conocimientoJson = r'''" + texto + "''';\n")

v = vigilante.Vigilante(d)


def vocabulario(d: dict) -> tuple[set, list]:
    """Palabras (y comienzos de palabra) que el vigilante tiene en cuenta."""
    frases = []
    for e in d['empresas'].values():
        frases += [a.lstrip('?!') for a in e['alias']] + e.get('contexto', []) + e.get('excluye', [])
    for t in d['temas']:
        frases += t['palabras']
    for f in d['factores']:
        frases += f['palabras'] + f['sube'] + f['baja']
    for r in d['reglas']:
        frases += r['es'] + r['en']
    frases += d['perdedor'] + d['ruido']
    for marcas in d.get('marcas', {}).values():
        frases += marcas
    palabras, prefijos = set(), []
    for fr in frases:
        for w in fr.split():
            w = vigilante._sin_acentos(w)
            if w == '_':
                continue
            if w.endswith('*') and len(w) > 1:
                prefijos.append(w[:-1].lower())
            else:
                palabras.add(w.lower())
    for idioma in d['tono'].values():
        palabras |= set(idioma['pos']) | set(idioma['neg'])
    palabras |= vigilante._ANULA_ANTES | vigilante._AGENTE | {'al', 'del', 'a', 'de', 'el'}
    return palabras, sorted(set(prefijos))


VOCAB, PREFIJOS = vocabulario(d)


def esqueleto(titulo: str) -> str:
    """El titular con todas las palabras que el vigilante no mira cambiadas por «x».
    Se entiende exactamente igual, pero ya no es el texto del periódico."""
    out, actual = [], []

    def cerrar():
        if not actual:
            return
        w = ''.join(actual)
        actual.clear()
        plano = vigilante._sin_acentos(w).lower()
        if plano in VOCAB or any(plano.startswith(p) for p in PREFIJOS):
            out.append(w)
        else:
            out.append('x')

    for ch in titulo:
        if vigilante._ACENTOS.get(ch, ch) in vigilante._VALIDOS:
            actual.append(ch)
        else:
            cerrar()
            out.append(ch)
    cerrar()
    return ''.join(out)


ejemplos = []
manual = [l.rstrip('\n').split('\t') for l in open('./ejemplos.tsv', encoding='utf-8') if l.strip()]
for fila in manual:
    idioma, eco, titulo = fila[0], fila[1] == '1', fila[2]
    ejemplos.append({'t': titulo, 'r': fila[3] if len(fila) > 3 else '', 'i': idioma, 'e': eco})
propios = len(ejemplos)

# Titulares reales de prensa: solo en esqueleto, y solo si se entienden igual que el original
reales = [l.rstrip('\n').split('\t') for l in open('./reales.tsv', encoding='utf-8') if l.strip()]
arch = './titulares.tsv'
if os.path.exists(arch):
    rng = random.Random(11)
    lineas = open(arch, encoding='utf-8').read().split('\n')
    for l in rng.sample(lineas, min(1500, len(lineas))):
        p = l.split('\t')
        if len(p) == 4 and p[3]:
            reales.append(['es', '1' if rng.random() < 0.3 else '0', p[3]])
distintos = 0
vistos = set()
for idioma, eco, titulo in (r[:3] for r in reales):
    eco = eco == '1'
    esq = esqueleto(titulo)
    if esq in vistos:
        continue
    vistos.add(esq)
    a, b = v.analizar(titulo, '', idioma, eco), v.analizar(esq, '', idioma, eco)
    if a != b:
        distintos += 1
        continue
    ejemplos.append({'t': esq, 'r': '', 'i': idioma, 'e': eco})
for e in ejemplos:
    e['h'] = v.analizar(e['t'], e['r'], e['i'], e['e'])
# Con hecho reconocido van todos; de los demás, una parte
rng = random.Random(5)
ejemplos = ejemplos[:propios] + [e for e in ejemplos[propios:]
                                 if any(h['tipo'] != 'mencion' for h in e['h']) or rng.random() < 0.25]


def reducir(titulo: str, idioma: str, eco: bool) -> str:
    """Cambia por «x» también las palabras que el vigilante conoce pero que no influyen en lo
    que entiende de este titular: solo quedan las que, si faltan, cambian el resultado."""
    trozos, actual = [], []
    for ch in titulo:
        if vigilante._ACENTOS.get(ch, ch) in vigilante._VALIDOS:
            actual.append(ch)
        else:
            if actual:
                trozos.append([''.join(actual), True])
                actual = []
            trozos.append([ch, False])
    if actual:
        trozos.append([''.join(actual), True])
    base = v.analizar(titulo, '', idioma, eco)
    for t in trozos:
        if not t[1] or t[0] == 'x':
            continue
        guardada, t[0] = t[0], 'x'
        if v.analizar(''.join(x[0] for x in trozos), '', idioma, eco) != base:
            t[0] = guardada
    return ''.join(x[0] for x in trozos)


reducidos, vistos = [], set()
for e in ejemplos[propios:]:
    e['t'] = reducir(e['t'], e['i'], e['e'])
    clave = (e['t'], e['i'], e['e'])
    if clave in vistos or not e['h']:
        continue
    vistos.add(clave)
    assert v.analizar(e['t'], e['r'], e['i'], e['e']) == e['h']
    reducidos.append(e)
ejemplos = ejemplos[:propios] + reducidos
os.makedirs(f'{REPO}/app/test/datos', exist_ok=True)
json.dump(ejemplos, open(f'{REPO}/app/test/datos/titulares_oro.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
con = sum(1 for e in ejemplos if any(h['tipo'] != 'mencion' for h in e['h']))
print(len(texto), 'caracteres de conocimiento;', len(ejemplos), 'ejemplos (', propios, 'propios),', con,
      'con algún hecho;', distintos, 'esqueletos descartados por no entenderse igual')
