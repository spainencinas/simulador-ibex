"""De cada episodio recogido saca qué empresas de las que sigue la app se nombran en el
título y en las notas (quitando antes el texto que el podcast repite en todos sus
episodios: enlaces a redes, avisos legales, patrocinios). Deja los sucesos en
menciones.pkl. Uso (desde investigacion/): python3 menciones_podcasts.py"""
from __future__ import annotations

import collections
import multiprocessing as mp
import pickle
import re
import sys
import time
import unicodedata

sys.path.insert(0, '.')
import pandas as pd

import vigilante

DIR = 'podcasts'  # episodios.tsv y canales.tsv (rama podcasts-output, descifrados): no se guardan en el repositorio
_V = None
_ANCLAS = None
_PREFIJOS = ()

_CORTE = re.compile(r'https?://\S+|www\.\S+|(?<=[.!?…:;])\s+|\s[|•·►▶➡👉✅🔴🟢🎙🎧📈📊📩📌⭐✨–—-]{1,3}\s|\s{2,}')
_PAL = re.compile(r'[a-z0-9]+')
# Nombres de empresas que en un podcast casi siempre son la plataforma donde se escucha
# o un enlace («en Apple Podcasts», «síguenos en Instagram», «el libro en Amazon»)
_PLATAFORMAS = re.compile(
    r'\b(apple\s+(podcasts?|music|tv|store|books|watch)|google\s+(podcasts?|play|maps|news|forms|drive|meet)|'
    r'amazon\s+(music|prime|audible|alexa|kindle)|itunes|youtube(\s+music)?|instagram|facebook|whatsapp)\b', re.I)



def norm(s: str) -> str:
    s = unicodedata.normalize('NFD', s.lower())
    return ''.join(ch for ch in s if unicodedata.category(ch) != 'Mn')


def segmentos(notas: str) -> list[str]:
    return [x.strip() for x in _CORTE.split(notas) if x and len(x.strip()) > 2]


def clave(seg: str) -> str:
    return re.sub(r'\d+', '#', norm(seg))[:90]


def preparar():
    global _V, _ANCLAS, _PREFIJOS
    if _V is None:
        _V = vigilante.cargar()
        exactas, prefijos = set(), set()
        for _, p, _, _ in _V.alias:
            tipo, w = p.partes[0]
            (prefijos if tipo == 1 else exactas).add(norm(w))
        _ANCLAS = exactas
        _PREFIJOS = tuple(sorted(prefijos))


def empresas_en(texto: str, contexto: str) -> list[str]:
    if not texto:
        return []
    toks = set(_PAL.findall(norm(texto)))
    if not (toks & _ANCLAS) and not (_PREFIJOS and any(t.startswith(_PREFIJOS) for t in toks)):
        return []
    may = vigilante.palabras(texto)
    minus = [w.lower() for w in may]
    mayc = vigilante.palabras(contexto)
    minusc = [w.lower() for w in mayc]
    return sorted({s for s, _, _ in _V.empresas(may, minus, mayc, minusc, economica=True)})


def de_un_canal(args):
    pid, filas = args
    preparar()
    n = len(filas)
    # Texto repetido: segmentos de las notas que salen en muchos episodios del canal
    cuenta = collections.Counter()
    partes = []
    for _, _, _, _, titulo, notas in filas:
        segs = segmentos(notas)
        partes.append(segs)
        for k in {clave(s) for s in segs}:
            cuenta[k] += 1
    limite = max(3, int(0.04 * n))
    out = []
    quitados = total = 0
    for (pid_, t, dur, trans, titulo, notas), segs in zip(filas, partes):
        limpias = [s for s in segs if cuenta[clave(s)] < limite]
        total += len(segs)
        quitados += len(segs) - len(limpias)
        texto_notas = _PLATAFORMAS.sub(' ', '. '.join(limpias))
        titulo = _PLATAFORMAS.sub(' ', titulo)
        en_titulo = empresas_en(titulo, titulo + '. ' + texto_notas)
        en_notas = empresas_en(texto_notas, titulo + '. ' + texto_notas)
        todas = sorted(set(en_titulo) | set(en_notas))
        tono = 0
        if todas:
            minus = [w.lower() for w in vigilante.palabras(titulo)]
            tono = _V.tono(minus, 'es') or _V.tono(minus, 'en')
        out.append((pid, t, dur, bool(trans), len(titulo), len(texto_notas), en_titulo, en_notas, tono))
    return pid, out, quitados, total


def main():
    t0 = time.time()
    canales = pd.read_csv(f'{DIR}/canales.tsv', sep='\t', dtype=str, keep_default_na=False)
    idioma = dict(zip(canales.id, canales.idioma.str[:2]))
    por_canal: dict[str, list] = collections.defaultdict(list)
    with open(f'{DIR}/episodios.tsv', encoding='utf-8') as f:
        for linea in f:
            c = linea.rstrip('\n').split('\t')
            if len(c) < 6 or idioma.get(c[0]) not in ('es', 'en'):
                continue
            por_canal[c[0]].append((c[0], c[1], int(c[2] or 0), c[3], c[4], c[5]))
    print(f'canales es/en: {len(por_canal)} · episodios: {sum(map(len, por_canal.values()))} ({time.time() - t0:.0f} s)', flush=True)
    filas = []
    quit_ = tot = 0
    with mp.Pool(2) as pool:
        for k, (pid, out, q, t) in enumerate(pool.imap_unordered(de_un_canal, por_canal.items(), chunksize=4)):
            filas.extend(out)
            quit_ += q
            tot += t
            if (k + 1) % 100 == 0:
                print(f'  {k + 1} canales ({time.time() - t0:.0f} s)', flush=True)
    df = pd.DataFrame(filas, columns=['id', 't', 'dur', 'trans', 'ltit', 'lnotas', 'en_titulo', 'en_notas', 'tono'])
    df['t'] = pd.to_datetime(df.t, utc=True, errors='coerce')
    df = df[df.t.notna() & (df.t > '2000-01-01')].reset_index(drop=True)
    df.to_pickle(f'{DIR}/menciones.pkl')
    con = df[(df.en_titulo.str.len() > 0) | (df.en_notas.str.len() > 0)]
    print(f'episodios: {len(df)} · con alguna empresa seguida: {len(con)} ({100 * len(con) / len(df):.1f} %) · '
          f'en el título: {(df.en_titulo.str.len() > 0).sum()} · segmentos repetidos quitados: {100 * quit_ / max(1, tot):.0f} % · '
          f'{time.time() - t0:.0f} s')


if __name__ == '__main__':
    main()
