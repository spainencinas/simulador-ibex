"""Vigilante de noticias (gemelo en Python del que lleva la app): entiende un
titular con reglas y el mapa de empresas de conocimiento.json.

La lógica es deliberadamente simple para poder repetirla idéntica en Dart.
"""
from __future__ import annotations

import json
import os

_ACENTOS = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
    'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c',
    'Á': 'A', 'À': 'A', 'Ä': 'A', 'Â': 'A', 'Ã': 'A', 'É': 'E', 'È': 'E', 'Ë': 'E', 'Ê': 'E',
    'Í': 'I', 'Ì': 'I', 'Ï': 'I', 'Î': 'I', 'Ó': 'O', 'Ò': 'O', 'Ö': 'O', 'Ô': 'O', 'Õ': 'O',
    'Ú': 'U', 'Ù': 'U', 'Ü': 'U', 'Û': 'U', 'Ñ': 'N', 'Ç': 'C',
}
_CONTRACCIONES = {'al': ['a', 'el'], 'del': ['de', 'el']}
_VALIDOS = set('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789&')


def palabras(texto: str) -> list[str]:
    """Palabras del texto sin acentos (conserva las mayúsculas)."""
    out = []
    actual = []
    for ch in texto:
        ch = _ACENTOS.get(ch, ch)
        if ch in _VALIDOS:
            actual.append(ch)
        else:
            if actual:
                out.append(''.join(actual))
                actual = []
            if ch == '%':
                out.append('%')
    if actual:
        out.append(''.join(actual))
    # "al" = "a el", "del" = "de el": así las frases de las reglas valen para ambas formas
    final = []
    for w in out:
        if w in _CONTRACCIONES:
            final += _CONTRACCIONES[w]
        else:
            final.append(w)
    return final


class Patron:
    """Frase de una regla: palabras, prefijos ("adjudic*") y huecos ("_")."""
    __slots__ = ('partes', 'texto')

    def __init__(self, frase: str):
        self.texto = frase
        self.partes = []
        for p in frase.split():
            if p in _CONTRACCIONES:
                # igual que en el texto: "al" = "a el", "del" = "de el"
                self.partes += [(0, w) for w in _CONTRACCIONES[p]]
            elif p == '_':
                self.partes.append((2, ''))
            elif p.endswith('*') and len(p) > 1:
                self.partes.append((1, _sin_acentos(p[:-1])))
            else:
                self.partes.append((0, _sin_acentos(p)))

    def casar(self, may: list[str], minus: list[str], i: int, k: int = 0) -> int:
        """Si la frase casa empezando en la palabra i, devuelve dónde acaba; si no, -1."""
        n = len(minus)
        while k < len(self.partes):
            tipo, w = self.partes[k]
            if tipo == 2:
                for salto in range(0, 5):
                    f = self.casar(may, minus, i + salto, k + 1)
                    if f >= 0:
                        return f
                return -1
            if i >= n:
                return -1
            sensible = w != w.lower()
            t = may[i] if sensible else minus[i]
            if tipo == 0:
                if t != w:
                    return -1
            else:
                if not t.startswith(w):
                    return -1
            i += 1
            k += 1
        return i

    def buscar(self, may: list[str], minus: list[str]) -> list[tuple[int, int]]:
        r = []
        for i in range(len(minus)):
            f = self.casar(may, minus, i)
            if f > i:
                r.append((i, f))
        return r

    def aparece(self, may, minus) -> bool:
        for i in range(len(minus)):
            if self.casar(may, minus, i) > i:
                return True
        return False


def _sin_acentos(s: str) -> str:
    return ''.join(_ACENTOS.get(ch, ch) for ch in s)


# Hechos que valen para todo un sector aunque no se nombre a ninguna empresa, si el sector
# no dice otra cosa: solo los impuestos y vetos (el signo None es el de la regla)
_SECTOR_POR_DEFECTO = {'regulatorio_negativo': None}
# Tipos de hecho que anulan una compra o fusión del mismo titular
_VETOS = {'regulatorio_negativo', 'operacion_frustrada'}
_DE_CONTRATO = {'contrato_ganado', 'contrato_pendiente', 'contrato_perdido'}
# Palabra justo antes del nombre que indica que no se habla de la empresa
_ANULA_ANTES = {'ex', 'former', 'exjefe', 'exconsejero', 'exdirectivo', 'expresidente', 'exceo'}
# Hechos que ya son de por sí "pendientes": no hace falta avisar de que no están confirmados
_SIEMPRE_PENDIENTE = {'contrato_pendiente'}
# La empresa que va detrás de "por"/"by" es quien hace la acción, no quien la recibe
_AGENTE = {'por', 'by'}
# Distancia máxima (en palabras) entre la empresa y la frase, según la clase de regla
_ALCANCE = {'sujeto': 8, 'objeto': 4, 'libre': 5}
# Un veto ("prohíbe", "bloquea"…) manda sobre estas operaciones del mismo titular
_VETABLES = {'opa', 'compra_empresa', 'negocio'}


class Vigilante:
    def __init__(self, conocimiento: dict):
        self.c = conocimiento
        self.alias = []  # (simbolo, Patron, n_palabras, fuerte)
        self.contexto = {}
        self.excluye = {}
        for simbolo, e in conocimiento['empresas'].items():
            tiene_contexto = bool(e.get('contexto'))
            for a in e['alias']:
                fuerte = None
                if a.startswith('?'):
                    a, fuerte = a[1:], False
                elif a.startswith('!'):
                    a, fuerte = a[1:], True
                p = Patron(a)
                if fuerte is None:
                    fuerte = len(p.partes) > 1 or not tiene_contexto
                self.alias.append((simbolo, p, len(p.partes), fuerte))
            self.contexto[simbolo] = [Patron(x) for x in e.get('contexto', [])]
            self.excluye[simbolo] = [Patron(x) for x in e.get('excluye', [])]
        self.alias.sort(key=lambda x: -x[2])  # los alias largos primero (orden estable)
        self.temas = [(t, [Patron(x) for x in t['palabras']]) for t in conocimiento['temas']]
        self.temas_de = {}
        for t in conocimiento['temas']:
            for s in t['valores']:
                self.temas_de.setdefault(s, []).append(t)
        self.factores = [(f, [Patron(x) for x in f['palabras']], [Patron(x) for x in f['sube']],
                          [Patron(x) for x in f['baja']]) for f in conocimiento['factores']]
        self.reglas = []
        for r in conocimiento['reglas']:
            self.reglas.append((r, [Patron(x) for x in r['es']], [Patron(x) for x in r['en']]))
        self.perdedor = [Patron(x) for x in conocimiento['perdedor']]
        self.ruido = [Patron(x) for x in conocimiento['ruido']]
        self.marcas = {k: [Patron(x) for x in v] for k, v in conocimiento.get('marcas', {}).items()}
        self.condicional = set(conocimiento.get('condicional', []))
        macro = conocimiento.get('macro', {})
        self.macro_relleno = set(macro.get('relleno', []))
        self.macro_corte = set(macro.get('corte', []))
        self.macro_no = set(macro.get('negacion', []))

    # -- empresas nombradas
    def empresas(self, may, minus, may_ctx=None, minus_ctx=None, economica=False) -> list[tuple[str, int, int]]:
        """Empresas nombradas en el titular: (símbolo, inicio, fin). [ctx] = titular + resumen.
        [economica]: el titular viene de una sección de bolsa o empresas, donde un
        nombre ambiguo (Santander, Colonial…) casi siempre es la empresa."""
        if may_ctx is None:
            may_ctx, minus_ctx = may, minus
        ocupada = [False] * len(minus)
        halladas = []
        for simbolo, p, _, fuerte in self.alias:
            for (i, f) in p.buscar(may, minus):
                if any(ocupada[i:f]):
                    continue
                for k in range(i, f):
                    ocupada[k] = True
                halladas.append((simbolo, i, f, fuerte))
        out = []
        for simbolo, i, f, fuerte in sorted(halladas, key=lambda x: x[1]):
            if i > 0 and minus[i - 1] in _ANULA_ANTES:
                continue  # "ex-Google", "former Apple…": no es noticia de la empresa
            if any(p.aparece(may_ctx, minus_ctx) for p in self.excluye[simbolo]):
                continue
            if not fuerte and not economica and not any(
                    p.aparece(may_ctx, minus_ctx) for p in self.contexto[simbolo]):
                continue
            out.append((simbolo, i, f))
        return out

    # -- frases de hechos
    def marcas_en(self, may, minus) -> dict:
        """Dónde aparece cada grupo de marcas (analistas…) en el titular."""
        return {k: [par for p in pats for par in p.buscar(may, minus)] for k, pats in self.marcas.items()}

    def frases(self, may, minus, idioma: str, marcas: dict | None = None) -> list[tuple[dict, int, int]]:
        if marcas is None:
            marcas = self.marcas_en(may, minus)
        todas = []
        for n, (r, es, en) in enumerate(self.reglas):
            if r.get('con') and not marcas.get(r['con']):
                continue  # la regla pide una marca (un analista…) y el titular no la trae
            for p in (en if idioma == 'en' else es):
                for (i, f) in p.buscar(may, minus):
                    todas.append((r, i, f, n))
        # Si dos frases se pisan, vale la más larga (y a igualdad, la de más peso y la primera regla)
        todas.sort(key=lambda x: (-(x[2] - x[1]), -x[0]['peso'], x[3], x[1]))
        ocupada = [False] * len(minus)
        out = []
        for r, i, f, n in todas:
            if any(ocupada[i:f]):
                continue
            for k in range(i, f):
                ocupada[k] = True
            out.append((r, i, f))
        out.sort(key=lambda x: x[1])
        return out

    def condicional_en(self, may, minus, desde: int, hasta: int) -> bool:
        """¿Hay un "podría", "estudia", "could"… entre [desde] y [hasta]?"""
        for k in range(max(0, desde), hasta):
            w = minus[k]
            if w in self.condicional and not (w == 'may' and may[k] != 'may'):
                return True
        return False

    def tono(self, minus: list[str], idioma: str) -> int:
        t = self.c['tono']['en' if idioma == 'en' else 'es']
        conj = set(minus)
        p = sum(1 for w in t['pos'] if w in conj)
        n = sum(1 for w in t['neg'] if w in conj)
        return 1 if p > n else (-1 if n > p else 0)

    def analizar(self, titulo: str, resumen: str = '', idioma: str = 'es', economica: bool = False) -> list[dict]:
        """Hechos que afectan a valores, según el titular. Cada uno:
        simbolo, tipo, nombre, signo, via (empresa | rival | sector | macro), fuerza, ya, de."""
        may = palabras(titulo)
        minus = [w.lower() for w in may]
        if not minus or len(minus) > 60:
            return []
        if resumen:
            may_ctx = may + palabras(resumen)[:80]
            minus_ctx = [w.lower() for w in may_ctx]
        else:
            may_ctx, minus_ctx = may, minus
        if any(p.aparece(may, minus) for p in self.ruido):
            return []
        emp = self.empresas(may, minus, may_ctx, minus_ctx, economica)
        marcas = self.marcas_en(may, minus)
        fr = self.frases(may, minus, idioma, marcas)
        perd = []
        for p in self.perdedor:
            perd.extend(p.buscar(may, minus))
        hay_contrato = any(r['tipo'] in _DE_CONTRATO for r, _, _ in fr)
        veto = next((r for r, _, _ in fr if r['tipo'] in _VETOS), None)
        # "EMPRESA: texto…" (comunicados, titulares con dos puntos): toda la frase habla de ella
        cabecera = len(palabras(titulo.split(':')[0])) if ':' in titulo else 0
        # Para cada frase, las empresas que hacen de sujeto (justo antes) o de objeto (justo
        # después), con las que van encadenadas: "Repsol, Telefónica y Solaria suben"
        sujetos = [_cadena(emp, pi, True) if r['clase'] == 'sujeto' else None for r, pi, pf in fr]
        objetos = [_cadena(emp, pf, False) if r['clase'] == 'objeto' else None for r, pi, pf in fr]
        out: dict[str, dict] = {}

        def poner(simbolo, tipo, nombre, signo, via, fuerza, ya=False, de='', posible=False):
            previo = out.get(simbolo)
            orden = {'empresa': 3, 'rival': 2, 'sector': 1, 'macro': 0}
            f = int(fuerza * 1000 + 0.5) / 1000
            if previo is None or (orden[via], f) > (orden[previo['via']], previo['fuerza']):
                out[simbolo] = {'simbolo': simbolo, 'tipo': tipo, 'nombre': nombre, 'signo': signo,
                                'via': via, 'fuerza': f, 'ya': ya, 'de': de, 'posible': posible}

        unico = len({s for s, _, _ in emp}) == 1
        for ke, (simbolo, i, f) in enumerate(emp):
            # ¿viene justo detrás de "frente a", "en detrimento de"…? Es quien pierde
            es_perdedor = any(0 <= i - pf <= 2 for (_, pf) in perd)
            encabeza = unico and i == 0 and 0 < cabecera <= f + 3
            mejor = None      # (clave, tipo, nombre, signo, peso, posible)
            mejor_ya = None
            for kx, (r, pi, pf) in enumerate(fr):
                tipo, nombre, signo = r['tipo'], r['nombre'], r['signo']
                clase = r['clase']
                if r.get('con') and not any(mf <= i or mi >= f for mi, mf in marcas[r['con']]):
                    continue  # la única marca es el nombre de la propia empresa
                if clase == 'sujeto':
                    if pi >= f:
                        # la empresa va antes de la frase: tiene que ser su sujeto
                        if not encabeza and ke not in sujetos[kx]:
                            continue
                        d = pi - f
                    else:
                        if not unico:
                            continue
                        d = max(i - pf, 0)
                        if d > _ALCANCE[clase]:
                            continue
                elif clase == 'objeto':
                    if pf <= i:
                        if ke not in objetos[kx]:
                            continue
                        d = i - pf
                        if i > pf and minus[i - 1] in _AGENTE:
                            # "la compra de X por Telefónica": Telefónica es quien compra (pero en
                            # "oferta por Logista" el "por" es de la frase y Logista es la comprada)
                            if not r.get('antes'):
                                continue
                            tipo, nombre, signo = r['antes']['tipo'], r['antes']['nombre'], r['antes']['signo']
                    elif pi >= f and r.get('antes'):
                        # La empresa va antes de la frase: es quien compra, no la comprada
                        d = pi - f
                        if d > _ALCANCE[clase]:
                            continue
                        tipo, nombre, signo = r['antes']['tipo'], r['antes']['nombre'], r['antes']['signo']
                    else:
                        continue
                else:
                    d = pi - f if pi >= f else (i - pf if pf <= i else 0)
                    if d > (40 if encabeza else _ALCANCE[clase]):
                        continue
                clave = (d, -r['peso'])
                # "podría", "estudia"… justo antes de la frase (sin saltar otra frase): no es firme
                previa = max((qf for _, _, qf in fr if qf <= pi), default=0)
                posible = (not r['ya'] and tipo not in _SIEMPRE_PENDIENTE
                           and self.condicional_en(may, minus, max(pi - 6, previa), pf))
                cand = (clave, tipo, nombre, signo, r['peso'], posible)
                if r['ya']:
                    if mejor_ya is None or clave < mejor_ya[0]:
                        mejor_ya = cand
                elif mejor is None or clave < mejor[0]:
                    mejor = cand
            # Un "se dispara tras adjudicarse…" es un contrato que ya se ha movido
            ya = mejor_ya is not None
            if mejor is None:
                mejor = mejor_ya
            elif ya and mejor_ya[3] != 0 and mejor[3] != mejor_ya[3] and mejor_ya[0][0] < mejor[0][0]:
                # El precio ya dice lo contrario que la regla y está más cerca: manda el precio
                mejor = (mejor[0], mejor[1], mejor[2], mejor_ya[3], mejor[4], mejor[5])
            if mejor is not None and veto is not None and mejor[1] in _VETABLES:
                mejor = (mejor[0], veto['tipo'], veto['nombre'], -1, veto['peso'], False)
            if es_perdedor and (hay_contrato or mejor is not None):
                if hay_contrato:
                    poner(simbolo, 'contrato_perdido', 'Contrato perdido o anulado', -1, 'empresa', 1.0)
                else:
                    _, tipo, nombre, signo, peso, posible = mejor
                    if signo > 0:
                        poner(simbolo, tipo + '_rival', nombre + ' (para un rival)', -1, 'empresa', peso * 0.7, ya,
                              '', posible)
                    else:
                        poner(simbolo, tipo, nombre, signo, 'empresa', peso, ya, '', posible)
                continue
            if mejor is None:
                # Sin hecho reconocido: queda como mención, con el tono de las palabras
                tono = self.tono(minus, idioma)
                poner(simbolo, 'mencion', 'Se habla de la empresa', tono, 'empresa', 0.2)
                continue
            _, tipo, nombre, signo, peso, posible = mejor
            poner(simbolo, tipo, nombre, signo, 'empresa', peso, ya, '', posible)

        # Efecto sobre los rivales del mismo sector
        directos = list(out.values())
        nombrados = {s for s, _, _ in emp}
        for h in directos:
            regla = next((r for r, _, _ in fr if r['tipo'] == h['tipo']), None)
            ef = regla['rivales'] if regla else 0
            if ef == 0:
                continue
            for t in self.temas_de.get(h['simbolo'], []):
                if t['relacion'] != 'rivales':
                    continue
                for rival in t['valores']:
                    if rival in nombrados or rival in out:
                        continue
                    poner(rival, h['tipo'] + '_rival', h['nombre'] + ' (de un rival)', h['signo'] * ef,
                          'rival', h['fuerza'] * 0.5, False, h['simbolo'], h['posible'])

        # Hechos de todo un sector sin nombrar a ninguna empresa: solo los que cada sector
        # admite, y con la frase del hecho pegada a la palabra del sector
        if not emp and fr:
            for t, pats in self.temas:
                donde = [par for p in pats for par in p.buscar(may, minus)]
                if not donde:
                    continue
                admite = t.get('sector', _SECTOR_POR_DEFECTO)
                r = None
                for regla, pi, pf in fr:
                    if regla['tipo'] not in admite:
                        continue
                    if min(max(pi - tf, ti - pf, 0) for ti, tf in donde) > 5:
                        continue
                    if r is None or regla['peso'] > r['peso']:
                        r = regla
                if r is None:
                    continue
                signo = admite[r['tipo']]
                if signo is None:
                    signo = r['signo']
                for s in t['valores']:
                    poner(s, r['tipo'] + '_sector', r['nombre'] + ' en su sector', signo, 'sector',
                          r['peso'] * 0.4, False, t['id'])

        # Factores macro (tipos, petróleo, aranceles): la palabra del factor y, pegada a ella,
        # la frase que dice hacia dónde va. Manda la más cercana; un "no", "sin" o "descarta"
        # justo antes la anula, y no se salta un "y", "con", "mientras"… ("el petróleo al alza
        # y la inflación a la baja" habla de dos cosas distintas).
        for fac, pal, sube, baja in self.factores:
            donde = [par for p in pal for par in p.buscar(may, minus)]
            if not donde:
                continue

            def distancia(pats):
                mejor = None
                for p in pats:
                    for pi, pf in p.buscar(may, minus):
                        if any(w in self.macro_no for w in minus[max(0, pi - 2):pi]):
                            continue
                        for ti, tf in donde:
                            if pi < tf and ti < pf:
                                d = 0          # se pisan: "bajada de tipos"
                            else:
                                detras = pi >= tf
                                entre = minus[tf:pi] if detras else minus[pf:ti]
                                if any(w in self.macro_corte for w in entre):
                                    continue
                                d = sum(1 for w in entre if w not in self.macro_relleno)
                                if d > (3 if detras else 2):
                                    continue
                            if mejor is None or d < mejor:
                                mejor = d
                return mejor

            d_up, d_dn = distancia(sube), distancia(baja)
            if d_up == d_dn:
                continue  # ni sube ni baja, o las dos cosas igual de cerca
            sentido = 1 if d_dn is None or (d_up is not None and d_up < d_dn) else -1
            for s, e in fac['efecto'].items():
                if s in out:
                    continue
                poner(s, f"macro_{fac['id']}_{'sube' if sentido > 0 else 'baja'}",
                      f"{fac['nombre']}: {'al alza' if sentido > 0 else 'a la baja'}", e * sentido, 'macro', 0.4,
                      False, fac['id'])
        return sorted(out.values(), key=lambda h: (-h['fuerza'], h['simbolo']))


def _cadena(emp, borde: int, antes: bool) -> set:
    """Empresas pegadas a una frase (antes o después de [borde]) y las encadenadas con ellas
    por comas o "y" (a 2 palabras como mucho una de otra). Índices dentro de [emp]."""
    alcance = _ALCANCE['sujeto' if antes else 'objeto']
    out = set()
    if antes:
        ks = [k for k, (_, i, f) in enumerate(emp) if f <= borde]
        ks.reverse()
        limite = None
        for k in ks:
            _, i, f = emp[k]
            if limite is None:
                if borde - f > alcance:
                    break
            elif limite - f > 2:
                break
            out.add(k)
            limite = i
    else:
        limite = None
        for k, (_, i, f) in enumerate(emp):
            if i < borde:
                continue
            if limite is None:
                if i - borde > alcance:
                    break
            elif i - limite > 2:
                break
            out.add(k)
            limite = f
    return out


def cargar() -> Vigilante:
    ruta = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'conocimiento.json')
    return Vigilante(json.load(open(ruta, encoding='utf-8')))


if __name__ == '__main__':
    v = cargar()
    pruebas = [
        ('Talgo se adjudica formalmente el \'macro contrato\' del AVE de Renfe', 'es'),
        ('CAF y Talgo se disputan el \'contrato ferroviario del siglo\' de Renfe', 'es'),
        ('La española Talgo gana el pedido de 30 trenes de alta velocidad de Renfe', 'es'),
        ('Renfe adjudica a Talgo 30 trenes AVE por 1.218 M€ frente a CAF', 'es'),
        ('Se elevan a 41 los muertos tras el descarrilamiento de dos trenes en Adamuz (Córdoba)', 'es'),
        ('JPMorgan alaba a BBVA, CaixaBank y Bankinter y descarta a Sabadell', 'es'),
        ('La sueca SJ adjudica a CAF un pedido de 300 millones en trenes regionales', 'es'),
        ('CAF apunta a un contrato de Metro Madrid por valor de 600 millones', 'es'),
        ('Talgo reduce un 59% las pérdidas y consolida una cartera de pedidos de más de 6.200 millones', 'es'),
        ('Grifols y Acerinox fichan 6 gigantes de Wall Street para salir a Bolsa en EEUU', 'es'),
        ('Santander: sale el jefe global de Tecnología del área de Consumo', 'es'),
        ('Nvidia suspende envíos a China: ¿qué esperar de la acción?', 'es'),
        ('El BCE baja los tipos de interés un cuarto de punto', 'es'),
        ('El petróleo se dispara un 6% tras el ataque', 'es'),
        ('Nvidia offers Amazon one-year payment window for AI chips, FT reports', 'en'),
        ('Trump imposes new tariffs on chips', 'en'),
        ('AMD shares jump after OpenAI deal', 'en'),
        ('La CAF sanciona a la selección de Senegal', 'es'),
        ('Indra se dispara un 8% en bolsa tras adjudicarse un contrato de Defensa', 'es'),
        ('El día que el AVE llegó a Sevilla', 'es'),
    ]
    for t, idi in pruebas:
        print('·', t)
        for h in v.analizar(t, '', idi):
            print('     ', h['simbolo'], h['tipo'], h['signo'], h['via'], h['fuerza'], h['de'])
