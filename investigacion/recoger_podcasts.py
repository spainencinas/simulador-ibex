"""Reúne los episodios (fecha, título y notas) de los podcasts de bolsa e inversión
más escuchados en España y en Estados Unidos, a partir de sus canales RSS públicos,
para medir qué hizo la bolsa después de que un podcast hablara de un valor.

Lo ejecuta GitHub con "[podcasts]" en el mensaje del commit. Los títulos y las notas
de los episodios salen cifrados; en claro solo queda una tabla con cifras por podcast
(episodios, fechas, tamaño de las notas, si publican transcripción).

Uso: recoger_podcasts.py <segundos> <carpeta de salida>
"""
from __future__ import annotations

import concurrent.futures as cf
import gzip
import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime

LIMITE_SEG = float(sys.argv[1]) if len(sys.argv) > 1 else 2400
SALIDA = sys.argv[2] if len(sys.argv) > 2 else 'podcasts'
CABECERAS = {
    'User-Agent': 'SimuladorIBEX/0.7 (lector de podcasts; github.com/spainencinas/simulador-ibex)',
    'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml, application/json, */*',
    'Accept-Encoding': 'gzip',
}
MAX_BYTES = 70 * 1024 * 1024
MAX_EPISODIOS = 8000
MAX_NOTAS = 1500
T0 = time.time()

# Géneros de Apple Podcasts: Inversión y Noticias de negocios
GENEROS = {'1412': 'Inversión', '1490': 'Noticias de negocios'}
PAISES = {'es': 'España', 'us': 'Estados Unidos'}
BUSQUEDAS = {
    'es': ['bolsa', 'invertir en bolsa', 'mercados financieros', 'inversión', 'value investing',
           'trading bolsa', 'análisis bursátil', 'ibex', 'economía mercados', 'consultorio de bolsa'],
    'us': ['stock market', 'investing stocks', 'wall street', 'nasdaq', 'stock picks',
           'market news daily', 'earnings call', 'tech stocks', 'trading stocks', 'markets daily'],
}
# Los que se piden por su nombre (id de Apple Podcasts), aunque no salgan en las listas
A_MANO = {'es': ['1458527661'], 'us': []}


def pedir(url: str, limite: int = MAX_BYTES, espera: float = 40) -> bytes | None:
    for intento in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=CABECERAS), timeout=espera) as r:
                datos = r.read(limite + 1)
                if r.headers.get('Content-Encoding', '').lower() == 'gzip' or datos[:2] == b'\x1f\x8b':
                    try:
                        datos = gzip.decompress(datos)
                    except Exception:  # noqa: BLE001  (cortado por el límite)
                        datos = gzip.GzipFile(fileobj=__import__('io').BytesIO(datos)).read(limite)
                return datos[:limite]
        except Exception as e:  # noqa: BLE001
            codigo = getattr(e, 'code', None)
            if codigo in (401, 403, 404, 410):
                return None
            time.sleep(4 * (intento + 1) if codigo not in (429, 503) else 30 * (intento + 1))
    return None


def pedir_json(url: str):
    datos = pedir(url, limite=8 * 1024 * 1024)
    if not datos:
        return None
    try:
        return json.loads(datos.decode('utf-8', 'replace'))
    except Exception:  # noqa: BLE001
        return None


def candidatos() -> dict[str, dict]:
    """Podcasts de las listas de Apple y de las búsquedas: id -> datos."""
    vistos: dict[str, dict] = {}

    def apuntar(pid: str, pais: str, origen: str, puesto: int):
        d = vistos.setdefault(pid, {'id': pid, 'pais': pais, 'origen': origen, 'puesto': puesto})
        if origen.startswith('lista') and not d['origen'].startswith('lista'):
            d.update(origen=origen, puesto=puesto)

    for pais in PAISES:
        for pid in A_MANO[pais]:
            apuntar(pid, pais, 'a mano', 0)
        for gid in GENEROS:
            j = pedir_json(f'https://itunes.apple.com/{pais}/rss/toppodcasts/limit=100/genre={gid}/json')
            entradas = ((j or {}).get('feed') or {}).get('entry') or []
            if isinstance(entradas, dict):
                entradas = [entradas]
            print(f'lista {pais} {GENEROS[gid]}: {len(entradas)}', flush=True)
            for k, e in enumerate(entradas):
                pid = (((e.get('id') or {}).get('attributes') or {}).get('im:id'))
                if pid:
                    apuntar(str(pid), pais, f'lista {GENEROS[gid]}', k + 1)
            time.sleep(3.5)
        for termino in BUSQUEDAS[pais]:
            j = pedir_json('https://itunes.apple.com/search?media=podcast&entity=podcast&limit=40'
                           f'&country={pais.upper()}&term={urllib.parse.quote(termino)}')
            res = (j or {}).get('results') or []
            print(f'búsqueda {pais} «{termino}»: {len(res)}', flush=True)
            for k, r in enumerate(res):
                if r.get('collectionId'):
                    apuntar(str(r['collectionId']), pais, 'búsqueda', k + 1)
            time.sleep(3.5)
    # Datos de cada uno (canal RSS, nombre, género)
    ids = list(vistos)
    for i in range(0, len(ids), 150):
        j = pedir_json('https://itunes.apple.com/lookup?entity=podcast&id=' + ','.join(ids[i:i + 150]))
        for r in (j or {}).get('results') or []:
            d = vistos.get(str(r.get('collectionId')))
            if d is None:
                continue
            d.update(nombre=r.get('collectionName') or '', autor=r.get('artistName') or '',
                     canal=r.get('feedUrl') or '', genero=r.get('primaryGenreName') or '',
                     generos=','.join(r.get('genres') or []), episodios_apple=r.get('trackCount') or 0)
        time.sleep(3.5)
    return {k: v for k, v in vistos.items() if v.get('canal')}


_ETIQUETA = re.compile(r'<[^>]*>')
_BLANCOS = re.compile(r'\s+')


def limpio(s: str | None) -> str:
    if not s:
        return ''
    t = _ETIQUETA.sub(' ', s)
    t = html.unescape(html.unescape(t))
    return _BLANCOS.sub(' ', t).strip()


def local(etiqueta: str) -> str:
    return etiqueta.rsplit('}', 1)[-1].lower()


def segundos(d: str) -> int:
    d = (d or '').strip()
    if not d:
        return 0
    try:
        partes = [float(x) for x in d.split(':')]
    except ValueError:
        return 0
    s = 0.0
    for p in partes:
        s = s * 60 + p
    return int(s)


def fecha(s: str) -> datetime | None:
    s = (s or '').strip()
    if not s:
        return None
    try:
        d = parsedate_to_datetime(s)
    except Exception:  # noqa: BLE001
        try:
            d = datetime.fromisoformat(s.replace('Z', '+00:00'))
        except Exception:  # noqa: BLE001
            return None
    if d.tzinfo is None:
        d = d.replace(tzinfo=timezone.utc)
    return d.astimezone(timezone.utc)


def leer_canal(datos: bytes) -> tuple[dict, list[dict]]:
    """Datos del canal y sus episodios (del más nuevo al más viejo, como vengan)."""
    canal: dict = {'titulo': '', 'idioma': '', 'categoria': '', 'transcripciones': 0}
    episodios: list[dict] = []
    try:
        raiz = ET.fromstring(datos)
    except ET.ParseError:
        # Canal mal formado: se intenta con lo que haya hasta el último episodio completo
        corte = datos.rfind(b'</item>')
        if corte < 0:
            return canal, episodios
        try:
            raiz = ET.fromstring(datos[:corte + 7] + b'</channel></rss>')
        except ET.ParseError:
            return canal, episodios
    ch = next((e for e in raiz.iter() if local(e.tag) == 'channel'), raiz)
    for h in ch:
        n = local(h.tag)
        if n == 'title' and not canal['titulo']:
            canal['titulo'] = limpio(h.text)
        elif n == 'language' and not canal['idioma']:
            canal['idioma'] = (h.text or '').strip().lower()
        elif n == 'category' and not canal['categoria']:
            canal['categoria'] = h.get('text') or limpio(h.text)
    for it in ch.iter():
        if local(it.tag) != 'item':
            continue
        ep = {'titulo': '', 'notas': '', 'fecha': None, 'duracion': 0, 'transcripcion': '', 'audio': 0}
        textos = []
        for h in it:
            n = local(h.tag)
            if n == 'title' and not ep['titulo']:
                ep['titulo'] = limpio(h.text)
            elif n in ('description', 'encoded', 'summary', 'subtitle'):
                textos.append(limpio(h.text))
            elif n == 'pubdate':
                ep['fecha'] = fecha(h.text or '')
            elif n == 'duration':
                ep['duracion'] = segundos(h.text or '')
            elif n == 'enclosure':
                try:
                    ep['audio'] = int(h.get('length') or 0)
                except ValueError:
                    pass
            elif n == 'transcript' and not ep['transcripcion']:
                ep['transcripcion'] = (h.get('type') or 'sí').strip()
        ep['notas'] = max(textos, key=len) if textos else ''
        if ep['titulo'] and ep['fecha'] is not None:
            episodios.append(ep)
            if ep['transcripcion']:
                canal['transcripciones'] += 1
        if len(episodios) >= MAX_EPISODIOS:
            break
    return canal, episodios


def mediana(xs: list[int]) -> int:
    xs = sorted(xs)
    return xs[len(xs) // 2] if xs else 0


def recoger(d: dict) -> dict:
    if time.time() - T0 > LIMITE_SEG:
        return {**d, 'estado': 'sin tiempo', 'episodios': []}
    datos = pedir(d['canal'])
    if not datos:
        return {**d, 'estado': 'no responde', 'episodios': []}
    canal, eps = leer_canal(datos)
    return {**d, 'estado': 'ok' if eps else 'sin episodios', 'bytes': len(datos), 'canal_datos': canal,
            'episodios': eps}


def main():
    os.makedirs(SALIDA, exist_ok=True)
    cand = candidatos()
    print(f'CANDIDATOS con canal: {len(cand)} ({time.time() - T0:.0f} s)', flush=True)
    orden = sorted(cand.values(), key=lambda d: (0 if d['origen'] == 'a mano' else 1 if d['origen'].startswith('lista') else 2,
                                                 d['puesto']))
    resultados = []
    with cf.ThreadPoolExecutor(max_workers=8) as pool:
        for k, r in enumerate(pool.map(recoger, orden)):
            resultados.append(r)
            if (k + 1) % 50 == 0:
                print(f'  {k + 1} canales leídos ({time.time() - T0:.0f} s)', flush=True)

    hoy = datetime.now(timezone.utc)
    n_ep = 0
    with open(os.path.join(SALIDA, 'episodios.tsv'), 'w', encoding='utf-8') as f, \
            open(os.path.join(SALIDA, 'canales.tsv'), 'w', encoding='utf-8') as g:
        g.write('id\tpais\torigen\tpuesto\tidioma\tgenero\tepisodios\tprimero\tultimo\tultimos30\t'
                'notas_mediana\tduracion_mediana\ttranscripciones\tbytes\testado\tnombre\tautor\tcanal\n')
        for r in resultados:
            eps = r['episodios']
            canal = r.get('canal_datos') or {}
            fechas = [e['fecha'] for e in eps]
            g.write('\t'.join(str(x) for x in [
                r['id'], r['pais'], r['origen'], r['puesto'], canal.get('idioma', ''), r.get('genero', ''),
                len(eps), min(fechas).date().isoformat() if fechas else '',
                max(fechas).date().isoformat() if fechas else '',
                sum(1 for x in fechas if (hoy - x).days <= 30),
                mediana([len(e['notas']) for e in eps]), mediana([e['duracion'] for e in eps if e['duracion']]),
                canal.get('transcripciones', 0), r.get('bytes', 0), r['estado'],
                (r.get('nombre') or '').replace('\t', ' '), (r.get('autor') or '').replace('\t', ' '),
                r['canal']]) + '\n')
            for e in eps:
                f.write('\t'.join([r['id'], e['fecha'].strftime('%Y-%m-%dT%H:%M:%SZ'), str(e['duracion']),
                                   e['transcripcion'], e['titulo'].replace('\t', ' '),
                                   e['notas'][:MAX_NOTAS].replace('\t', ' ')]) + '\n')
                n_ep += 1
    ok = [r for r in resultados if r['estado'] == 'ok']
    print(f'CANALES: {len(resultados)} pedidos, {len(ok)} leídos · EPISODIOS: {n_ep} · {time.time() - T0:.0f} s')
    for pais in PAISES:
        fechas = [e['fecha'] for r in ok if r['pais'] == pais for e in r['episodios']]
        if fechas:
            print(f'{PAISES[pais]}: {sum(1 for r in ok if r["pais"] == pais)} canales, {len(fechas)} episodios, '
                  f'del {min(fechas).date()} al {max(fechas).date()}')
            por_anio: dict[int, int] = {}
            for x in fechas:
                por_anio[x.year] = por_anio.get(x.year, 0) + 1
            print('  por año: ' + ' '.join(f'{a}:{n}' for a, n in sorted(por_anio.items())))
    fallos: dict[str, int] = {}
    for r in resultados:
        if r['estado'] != 'ok':
            fallos[r['estado']] = fallos.get(r['estado'], 0) + 1
    print(f'FALLOS: {fallos}')


if __name__ == '__main__':
    main()
