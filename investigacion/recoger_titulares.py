"""Reúne titulares antiguos de las empresas españolas (Google Noticias, por
fechas) para medir qué hizo la bolsa después de cada tipo de noticia.
Lo ejecuta GitHub con "[titulares]" en el mensaje del commit; el resultado
sale cifrado. Va despacio a propósito y se detiene si Google pide parar."""
import json
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import date
from email.utils import parsedate_to_datetime

CONOCIMIENTO = json.load(open('investigacion/conocimiento.json', encoding='utf-8'))
IBEX = set('ANA ANE ACX ACS AENA AMS MTS SAB SAN BKT BBVA CABK CLNX ENG ELE FER FDR GRF IAG IBE IDR ITX COL LOG '
           'MAP MRL NTGY PUIG RED REP ROVI SCYR SLR TEF UNI'.split())
HECHOS = ('(contrato OR adjudica OR pedido OR OPA OR resultados OR beneficio OR pérdidas OR multa OR '
          '"precio objetivo" OR dividendo OR ampliación OR acuerdo OR compra)')
CABECERAS = {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
                           'Chrome/124.0 Mobile Safari/537.36'}
DESDE, HASTA = int(sys.argv[1]) if len(sys.argv) > 1 else 2019, 2026
LIMITE_SEG = float(sys.argv[2]) if len(sys.argv) > 2 else 6000
SALIDA = sys.argv[3] if len(sys.argv) > 3 else 'titulares.tsv'


def ventanas(mensual: bool):
    out = []
    for a in range(DESDE, HASTA + 1):
        pasos = range(1, 13) if mensual else (1, 4, 7, 10)
        for m in pasos:
            fin_m = m + (1 if mensual else 3)
            ini = date(a, m, 1)
            fin = date(a + (1 if fin_m > 12 else 0), fin_m - 12 if fin_m > 12 else fin_m, 1)
            if ini > date.today():
                continue
            out.append((ini.isoformat(), fin.isoformat()))
    return out


def pedir(consulta: str):
    url = ('https://news.google.com/rss/search?q=' + urllib.parse.quote(consulta) + '&hl=es&gl=ES&ceid=ES:es')
    for intento in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=CABECERAS), timeout=30) as r:
                return r.read()
        except Exception as e:  # noqa
            codigo = getattr(e, 'code', None)
            print(f'  aviso ({codigo or e}) intento {intento + 1}: {consulta[:60]}', flush=True)
            if codigo in (429, 503):
                time.sleep(90 * (intento + 1))
            else:
                time.sleep(5)
    return None


def main():
    t0 = time.time()
    n_pet = n_tit = fallos = 0
    with open(SALIDA, 'w', encoding='utf-8') as f:
        empresas = [(s, e) for s, e in CONOCIMIENTO['empresas'].items() if s.endswith('.MC') and s != 'GRF-P.MC']
        # primero las pequeñas (pocas peticiones) y al final las del IBEX
        empresas.sort(key=lambda x: x[0].split('.')[0] in IBEX)
        for s, e in empresas:
            es_ibex = s.split('.')[0] in IBEX
            base = e.get('consulta') or '"' + e['alias'][0].lstrip('?!') + '"'
            consulta_base = f'{base} {HECHOS}' if es_ibex else base
            antes = n_tit
            for ini, fin in ventanas(mensual=es_ibex):
                if time.time() - t0 > LIMITE_SEG:
                    print('TIEMPO AGOTADO en', s, flush=True)
                    print(f'PETICIONES {n_pet} TITULARES {n_tit} FALLOS {fallos}')
                    return
                cuerpo = pedir(f'{consulta_base} after:{ini} before:{fin}')
                n_pet += 1
                if cuerpo is None:
                    fallos += 1
                    if fallos >= 12:
                        print('DEMASIADOS FALLOS: paro', flush=True)
                        print(f'PETICIONES {n_pet} TITULARES {n_tit} FALLOS {fallos}')
                        return
                    continue
                try:
                    raiz = ET.fromstring(cuerpo)
                except ET.ParseError:
                    fallos += 1
                    continue
                for it in raiz.iter('item'):
                    titulo = (it.findtext('title') or '').replace('\t', ' ').replace('\n', ' ').strip()
                    fuente = (it.findtext('source') or '').replace('\t', ' ').strip()
                    if fuente and titulo.endswith(' - ' + fuente):
                        titulo = titulo[:-len(fuente) - 3]
                    try:
                        d = parsedate_to_datetime(it.findtext('pubDate') or '').strftime('%Y-%m-%d %H:%M')
                    except Exception:  # noqa
                        d = ''
                    if titulo and d:
                        f.write(f'{s}\t{d}\t{fuente}\t{titulo}\n')
                        n_tit += 1
                time.sleep(0.35)
            print(f'{s}: {n_tit - antes} titulares ({n_pet} peticiones, {int(time.time() - t0)} s)', flush=True)
    print(f'PETICIONES {n_pet} TITULARES {n_tit} FALLOS {fallos}')


if __name__ == '__main__':
    main()
