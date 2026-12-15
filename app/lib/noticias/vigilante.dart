/// Entiende un titular: qué empresas nombra, qué hecho cuenta (contrato, OPA,
/// resultados, sanción, accidente...) y a quién beneficia o perjudica, también
/// de rebote (competidores, sector, tipos de interés, petróleo, aranceles).
///
/// Funciona con reglas y con el mapa de empresas de `conocimiento_datos.dart`,
/// sin inteligencia artificial: acierta con lo habitual y no entiende los
/// titulares enrevesados. La lógica es idéntica a la de la investigación
/// (investigacion/vigilante.py) y se comprueba con los mismos ejemplos.
library;

import 'dart:convert';

import 'conocimiento_datos.dart';

const _acentos = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u', 'ñ': 'n', 'ç': 'c',
  'Á': 'A', 'À': 'A', 'Ä': 'A', 'Â': 'A', 'Ã': 'A', 'É': 'E', 'È': 'E', 'Ë': 'E', 'Ê': 'E',
  'Í': 'I', 'Ì': 'I', 'Ï': 'I', 'Î': 'I', 'Ó': 'O', 'Ò': 'O', 'Ö': 'O', 'Ô': 'O', 'Õ': 'O',
  'Ú': 'U', 'Ù': 'U', 'Ü': 'U', 'Û': 'U', 'Ñ': 'N', 'Ç': 'C',
};

// "al" = "a el", "del" = "de el": en el texto y en las frases de las reglas
const _contracciones = {
  'al': ['a', 'el'],
  'del': ['de', 'el'],
};

bool _valido(int c) =>
    (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a) || (c >= 0x30 && c <= 0x39) || c == 0x26;

String _sinAcentos(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    b.write(_acentos[ch] ?? ch);
  }
  return b.toString();
}

/// Palabras del texto sin acentos (conserva las mayúsculas). "al" y "del" se
/// separan en "a el" y "de el" para que las frases de las reglas valgan igual.
List<String> palabras(String texto) {
  final out = <String>[];
  final actual = StringBuffer();
  void cerrar() {
    if (actual.isEmpty) return;
    final w = actual.toString();
    actual.clear();
    final partes = _contracciones[w];
    if (partes != null) {
      out.addAll(partes);
    } else {
      out.add(w);
    }
  }

  for (final r in texto.runes) {
    final original = String.fromCharCode(r);
    final ch = _acentos[original] ?? original;
    if (ch.length == 1 && _valido(ch.codeUnitAt(0))) {
      actual.write(ch);
    } else {
      cerrar();
      if (ch == '%') out.add('%');
    }
  }
  cerrar();
  return out;
}

/// Frase de una regla: palabras, prefijos ("adjudic*") y huecos ("_" = de 0 a
/// 4 palabras). Una palabra con mayúsculas exige que el titular la escriba así.
class PatronTexto {
  final String texto;
  final List<int> _tipo = []; // 0 palabra, 1 prefijo, 2 hueco
  final List<String> _w = [];
  final List<bool> _sensible = [];

  PatronTexto(this.texto) {
    for (final p in texto.split(' ')) {
      if (p.isEmpty) continue;
      final partes = _contracciones[p];
      if (partes != null) {
        // Igual que en el texto: "al" = "a el", "del" = "de el"
        for (final w in partes) {
          _tipo.add(0);
          _w.add(w);
          _sensible.add(false);
        }
      } else if (p == '_') {
        _tipo.add(2);
        _w.add('');
        _sensible.add(false);
      } else if (p.endsWith('*') && p.length > 1) {
        final w = _sinAcentos(p.substring(0, p.length - 1));
        _tipo.add(1);
        _w.add(w);
        _sensible.add(w != w.toLowerCase());
      } else {
        final w = _sinAcentos(p);
        _tipo.add(0);
        _w.add(w);
        _sensible.add(w != w.toLowerCase());
      }
    }
  }

  int get largo => _tipo.length;

  /// Si la frase casa empezando en la palabra [i], devuelve dónde acaba; si no, -1.
  int casar(List<String> may, List<String> minus, int i, [int k = 0]) {
    final n = minus.length;
    while (k < _tipo.length) {
      final tipo = _tipo[k];
      if (tipo == 2) {
        for (var salto = 0; salto < 5; salto++) {
          final f = casar(may, minus, i + salto, k + 1);
          if (f >= 0) return f;
        }
        return -1;
      }
      if (i >= n) return -1;
      final t = _sensible[k] ? may[i] : minus[i];
      if (tipo == 0) {
        if (t != _w[k]) return -1;
      } else {
        if (!t.startsWith(_w[k])) return -1;
      }
      i++;
      k++;
    }
    return i;
  }

  /// Todas las apariciones: pares [inicio, fin).
  List<List<int>> buscar(List<String> may, List<String> minus) {
    final r = <List<int>>[];
    for (var i = 0; i < minus.length; i++) {
      final f = casar(may, minus, i);
      if (f > i) r.add([i, f]);
    }
    return r;
  }

  bool aparece(List<String> may, List<String> minus) {
    for (var i = 0; i < minus.length; i++) {
      if (casar(may, minus, i) > i) return true;
    }
    return false;
  }
}

/// Un hecho que afecta a un valor, sacado de un titular.
class Hecho {
  final String simbolo, tipo, nombre;
  /// +1 le beneficia, −1 le perjudica, 0 pendiente o incierto.
  final int signo;
  /// empresa (la nombra el titular), rival, sector o macro.
  final String via;
  final double fuerza;
  /// El titular ya habla de un movimiento del precio que ha ocurrido.
  final bool ya;
  /// De quién le viene el efecto (la empresa rival, el sector o el factor).
  final String de;
  /// El titular habla en condicional ("podría", "estudia", "negocia"...): todavía no ha pasado.
  final bool posible;
  const Hecho(this.simbolo, this.tipo, this.nombre, this.signo, this.via, this.fuerza, this.ya,
      this.de,
      [this.posible = false]);

  /// El nombre del hecho tal como se enseña: avisa si aún no está confirmado.
  String get nombreMostrado => posible ? '$nombre (sin confirmar)' : nombre;

  Map<String, dynamic> toJson() => {
        'simbolo': simbolo,
        'tipo': tipo,
        'nombre': nombre,
        'signo': signo,
        'via': via,
        'fuerza': fuerza,
        'ya': ya,
        'de': de,
        'posible': posible,
      };
}

class _Alias {
  final String simbolo;
  final PatronTexto patron;
  final bool fuerte;
  _Alias(this.simbolo, this.patron, this.fuerte);
}

class _Regla {
  final String tipo, nombre, clase;
  final int signo, rivales;
  final double peso;
  final bool ya;
  final List<PatronTexto> es, en;
  final int orden;
  /// En reglas 'objeto': qué le pasa a la empresa que va ANTES de la frase
  /// (la que compra, no la comprada). Null si no le pasa nada.
  final String? tipoAntes, nombreAntes;
  final int signoAntes;
  /// La regla solo vale si el titular trae alguna marca de este grupo (p. ej.
  /// 'analista': que se nombre a una casa de análisis). Null = vale siempre.
  final String? con;
  _Regla(this.tipo, this.nombre, this.clase, this.signo, this.rivales, this.peso, this.ya,
      this.es, this.en, this.orden, this.tipoAntes, this.nombreAntes, this.signoAntes, this.con);
}

/// Mejor hecho encontrado para una empresa dentro de un titular.
class _Candidato {
  final int d;
  final String tipo, nombre;
  final int signo;
  final double peso;
  final bool posible;
  _Candidato(this.d, this.tipo, this.nombre, this.signo, this.peso, this.posible);
  bool mejorQue(_Candidato? o) => o == null || d < o.d || (d == o.d && peso > o.peso);
}

class _Frase {
  final _Regla regla;
  final int ini, fin;
  _Frase(this.regla, this.ini, this.fin);
}

class _Tema {
  final String id, nombre, relacion;
  final List<PatronTexto> palabras;
  final List<String> valores;
  /// Hechos que valen para todo el sector aunque no se nombre a ninguna
  /// empresa, con su signo (null = el de la regla).
  final Map<String, int?> sector;
  _Tema(this.id, this.nombre, this.relacion, this.palabras, this.valores, this.sector);
}

class _Factor {
  final String id, nombre;
  final List<PatronTexto> palabras, sube, baja;
  final Map<String, int> efecto;
  _Factor(this.id, this.nombre, this.palabras, this.sube, this.baja, this.efecto);
}

// Si el sector no dice otra cosa, solo valen para todo él los impuestos y vetos
const Map<String, int?> _sectorPorDefecto = {'regulatorio_negativo': null};
// Tipos de hecho que anulan una compra o fusión del mismo titular
const _vetos = {'regulatorio_negativo', 'operacion_frustrada'};
const _deContrato = {'contrato_ganado', 'contrato_pendiente', 'contrato_perdido'};
// Palabra justo antes del nombre que indica que no se habla de la empresa
const _anulaAntes = {'ex', 'former', 'exjefe', 'exconsejero', 'exdirectivo', 'expresidente', 'exceo'};
// Hechos que ya son de por sí "pendientes": no hace falta avisar de que no están confirmados
const _siemprePendiente = {'contrato_pendiente'};
// La empresa que va detrás de "por"/"by" es quien hace la acción, no quien la recibe
const _agente = {'por', 'by'};
// Distancia máxima (en palabras) entre la empresa y la frase, según la clase de regla
const _alcance = {'sujeto': 8, 'objeto': 4, 'libre': 5};
// Un veto ("prohíbe", "bloquea"...) manda sobre estas operaciones del mismo titular
const _vetables = {'opa', 'compra_empresa', 'negocio'};
const _ordenVia = {'empresa': 3, 'rival': 2, 'sector': 1, 'macro': 0};

/// Empresas pegadas a una frase (antes o después de [borde]) y las encadenadas
/// con ellas por comas o "y" (a 2 palabras como mucho una de otra). Devuelve
/// sus posiciones dentro de [emp].
Set<int> _cadena(List<(String, int, int)> emp, int borde, bool antes) {
  final alcance = _alcance[antes ? 'sujeto' : 'objeto']!;
  final out = <int>{};
  int? limite;
  if (antes) {
    for (var k = emp.length - 1; k >= 0; k--) {
      final i = emp[k].$2, f = emp[k].$3;
      if (f > borde) continue;
      if (limite == null) {
        if (borde - f > alcance) break;
      } else if (limite - f > 2) {
        break;
      }
      out.add(k);
      limite = i;
    }
  } else {
    for (var k = 0; k < emp.length; k++) {
      final i = emp[k].$2, f = emp[k].$3;
      if (i < borde) continue;
      if (limite == null) {
        if (i - borde > alcance) break;
      } else if (i - limite > 2) {
        break;
      }
      out.add(k);
      limite = f;
    }
  }
  return out;
}

List<PatronTexto> _patrones(dynamic lista) =>
    [for (final x in (lista as List? ?? const [])) PatronTexto(x as String)];

class Vigilante {
  final List<_Alias> _alias = [];
  final Map<String, List<PatronTexto>> _contexto = {};
  final Map<String, List<PatronTexto>> _excluye = {};
  final List<_Tema> _temas = [];
  final Map<String, List<_Tema>> _temasDe = {};
  final List<_Factor> _factores = [];
  final List<_Regla> _reglas = [];
  late final List<PatronTexto> _perdedor, _ruido;
  late final Map<String, Set<String>> _tonoPos, _tonoNeg;
  final Map<String, List<PatronTexto>> _marcas = {};
  late final Set<String> _condicional, _macroRelleno, _macroCorte, _macroNo;

  /// Qué hizo la bolsa española después de cada tipo de noticia en la prensa
  /// de 2019 a 2026 (medido en la investigación; frente al IBEX 35). Por tipo:
  /// casos, reaccion (% el día de la noticia y el siguiente), deriva3 (% en las
  /// 3 sesiones posteriores) y favor3 (% de casos en que la deriva fue a favor).
  late final Map<String, Map<String, dynamic>> historico;

  static Vigilante? _instancia;

  /// El vigilante con el mapa de empresas que lleva la app.
  static Vigilante get propio =>
      _instancia ??= Vigilante(jsonDecode(conocimientoJson) as Map<String, dynamic>);

  Vigilante(Map<String, dynamic> c) {
    (c['empresas'] as Map<String, dynamic>).forEach((simbolo, e) {
      final m = e as Map<String, dynamic>;
      final tieneContexto = ((m['contexto'] as List?) ?? const []).isNotEmpty;
      for (final a0 in (m['alias'] as List)) {
        var a = a0 as String;
        bool? fuerte;
        if (a.startsWith('?')) {
          a = a.substring(1);
          fuerte = false;
        } else if (a.startsWith('!')) {
          a = a.substring(1);
          fuerte = true;
        }
        final p = PatronTexto(a);
        fuerte ??= p.largo > 1 || !tieneContexto;
        _alias.add(_Alias(simbolo, p, fuerte));
      }
      _contexto[simbolo] = _patrones(m['contexto']);
      _excluye[simbolo] = _patrones(m['excluye']);
    });
    // Los alias largos primero (orden estable, como en la investigación)
    final indices = List<int>.generate(_alias.length, (i) => i);
    indices.sort((a, b) {
      final d = _alias[b].patron.largo.compareTo(_alias[a].patron.largo);
      return d != 0 ? d : a.compareTo(b);
    });
    final ordenados = [for (final i in indices) _alias[i]];
    _alias
      ..clear()
      ..addAll(ordenados);

    for (final t0 in (c['temas'] as List)) {
      final t = t0 as Map<String, dynamic>;
      final sector = t['sector'] as Map<String, dynamic>?;
      final tema = _Tema(
          t['id'] as String,
          t['nombre'] as String,
          t['relacion'] as String,
          _patrones(t['palabras']),
          (t['valores'] as List).cast<String>(),
          sector == null
              ? _sectorPorDefecto
              : sector.map((k, v) => MapEntry(k, (v as num?)?.toInt())));
      _temas.add(tema);
      for (final s in tema.valores) {
        (_temasDe[s] ??= []).add(tema);
      }
    }
    for (final f0 in (c['factores'] as List)) {
      final f = f0 as Map<String, dynamic>;
      _factores.add(_Factor(
          f['id'] as String,
          f['nombre'] as String,
          _patrones(f['palabras']),
          _patrones(f['sube']),
          _patrones(f['baja']),
          (f['efecto'] as Map<String, dynamic>).map((k, v) => MapEntry(k, (v as num).toInt()))));
    }
    var n = 0;
    for (final r0 in (c['reglas'] as List)) {
      final r = r0 as Map<String, dynamic>;
      final antes = r['antes'] as Map<String, dynamic>?;
      _reglas.add(_Regla(
          r['tipo'] as String,
          r['nombre'] as String,
          r['clase'] as String,
          (r['signo'] as num).toInt(),
          (r['rivales'] as num).toInt(),
          (r['peso'] as num).toDouble(),
          r['ya'] == true,
          _patrones(r['es']),
          _patrones(r['en']),
          n++,
          antes?['tipo'] as String?,
          antes?['nombre'] as String?,
          ((antes?['signo'] as num?) ?? 0).toInt(),
          r['con'] as String?));
    }
    _perdedor = _patrones(c['perdedor']);
    _ruido = _patrones(c['ruido']);
    ((c['marcas'] as Map<String, dynamic>?) ?? const {}).forEach((k, v) {
      _marcas[k] = _patrones(v);
    });
    Set<String> conjunto(dynamic lista) => ((lista as List?) ?? const []).cast<String>().toSet();
    _condicional = conjunto(c['condicional']);
    final macro = (c['macro'] as Map<String, dynamic>?) ?? const {};
    _macroRelleno = conjunto(macro['relleno']);
    _macroCorte = conjunto(macro['corte']);
    _macroNo = conjunto(macro['negacion']);
    historico = {
      for (final e in ((c['historico'] as Map<String, dynamic>?) ?? const {}).entries)
        e.key: (e.value as Map).cast<String, dynamic>()
    };
    final tono = c['tono'] as Map<String, dynamic>;
    _tonoPos = {
      for (final i in ['es', 'en']) i: ((tono[i] as Map)['pos'] as List).cast<String>().toSet()
    };
    _tonoNeg = {
      for (final i in ['es', 'en']) i: ((tono[i] as Map)['neg'] as List).cast<String>().toSet()
    };
  }

  /// Nombre del sector o factor con ese identificador (para explicarlo).
  String nombreDeOrigen(String id) {
    for (final t in _temas) {
      if (t.id == id) return t.nombre;
    }
    for (final f in _factores) {
      if (f.id == id) return f.nombre;
    }
    return id;
  }

  /// Sectores a los que pertenece un valor.
  List<String> sectoresDe(String simbolo) => [for (final t in _temasDe[simbolo] ?? const <_Tema>[]) t.nombre];

  /// Competidores directos de un valor (sectores en los que lo que gana una
  /// empresa lo pierde otra).
  List<String> rivalesDe(String simbolo) => {
        for (final t in _temasDe[simbolo] ?? const <_Tema>[])
          if (t.relacion == 'rivales')
            for (final s in t.valores)
              if (s != simbolo) s
      }.toList();

  int tono(List<String> minus, String idioma) {
    final i = idioma == 'en' ? 'en' : 'es';
    final conj = minus.toSet();
    var p = 0, n = 0;
    for (final w in _tonoPos[i]!) {
      if (conj.contains(w)) p++;
    }
    for (final w in _tonoNeg[i]!) {
      if (conj.contains(w)) n++;
    }
    return p > n ? 1 : (n > p ? -1 : 0);
  }

  /// Empresas nombradas: ternas [símbolo, inicio, fin). [mayCtx]/[minusCtx] =
  /// titular + resumen (para decidir los nombres ambiguos). [economica]: el
  /// titular viene de una sección de bolsa o empresas, donde un nombre ambiguo
  /// (Santander, Colonial...) casi siempre es la empresa.
  List<(String, int, int)> empresas(List<String> may, List<String> minus,
      {List<String>? mayCtx, List<String>? minusCtx, bool economica = false}) {
    final mc = mayCtx ?? may, nc = minusCtx ?? minus;
    final ocupada = List<bool>.filled(minus.length, false);
    final halladas = <(String, int, int, bool)>[];
    for (final a in _alias) {
      for (final par in a.patron.buscar(may, minus)) {
        var libre = true;
        for (var k = par[0]; k < par[1]; k++) {
          if (ocupada[k]) libre = false;
        }
        if (!libre) continue;
        for (var k = par[0]; k < par[1]; k++) {
          ocupada[k] = true;
        }
        halladas.add((a.simbolo, par[0], par[1], a.fuerte));
      }
    }
    // Orden por posición (estable)
    final idx = List<int>.generate(halladas.length, (i) => i);
    idx.sort((a, b) {
      final d = halladas[a].$2.compareTo(halladas[b].$2);
      return d != 0 ? d : a.compareTo(b);
    });
    final out = <(String, int, int)>[];
    for (final i in idx) {
      final h = halladas[i];
      // "ex-Google", "former Apple...": no es noticia de la empresa
      if (h.$2 > 0 && _anulaAntes.contains(minus[h.$2 - 1])) continue;
      if (_excluye[h.$1]!.any((p) => p.aparece(mc, nc))) continue;
      if (!h.$4 && !economica && !_contexto[h.$1]!.any((p) => p.aparece(mc, nc))) continue;
      out.add((h.$1, h.$2, h.$3));
    }
    return out;
  }

  /// Dónde aparece cada grupo de marcas (analistas...) en el titular.
  Map<String, List<List<int>>> _marcasEn(List<String> may, List<String> minus) => {
        for (final e in _marcas.entries)
          e.key: [
            for (final p in e.value) ...p.buscar(may, minus),
          ]
      };

  /// ¿Hay un "podría", "estudia", "could"... entre [desde] y [hasta]?
  bool _condicionalEn(List<String> may, List<String> minus, int desde, int hasta) {
    for (var k = desde < 0 ? 0 : desde; k < hasta; k++) {
      final w = minus[k];
      // "may" solo cuenta en minúscula (el verbo, no el mes)
      if (_condicional.contains(w) && !(w == 'may' && may[k] != 'may')) return true;
    }
    return false;
  }

  List<_Frase> _frases(List<String> may, List<String> minus, String idioma,
      Map<String, List<List<int>>> marcas) {
    final todas = <_Frase>[];
    for (final r in _reglas) {
      // La regla pide una marca (un analista...) y el titular no la trae
      if (r.con != null && (marcas[r.con] ?? const []).isEmpty) continue;
      for (final p in (idioma == 'en' ? r.en : r.es)) {
        for (final par in p.buscar(may, minus)) {
          todas.add(_Frase(r, par[0], par[1]));
        }
      }
    }
    // Si dos frases se pisan vale la más larga (a igualdad: más peso, regla anterior, antes en el texto)
    final idx = List<int>.generate(todas.length, (i) => i);
    idx.sort((a, b) {
      final x = todas[a], y = todas[b];
      var d = (y.fin - y.ini).compareTo(x.fin - x.ini);
      if (d != 0) return d;
      d = y.regla.peso.compareTo(x.regla.peso);
      if (d != 0) return d;
      d = x.regla.orden.compareTo(y.regla.orden);
      if (d != 0) return d;
      d = x.ini.compareTo(y.ini);
      return d != 0 ? d : a.compareTo(b);
    });
    final ocupada = List<bool>.filled(minus.length, false);
    final out = <_Frase>[];
    for (final i in idx) {
      final f = todas[i];
      var libre = true;
      for (var k = f.ini; k < f.fin; k++) {
        if (ocupada[k]) libre = false;
      }
      if (!libre) continue;
      for (var k = f.ini; k < f.fin; k++) {
        ocupada[k] = true;
      }
      out.add(f);
    }
    final pos = List<int>.generate(out.length, (i) => i);
    pos.sort((a, b) {
      final d = out[a].ini.compareTo(out[b].ini);
      return d != 0 ? d : a.compareTo(b);
    });
    return [for (final i in pos) out[i]];
  }

  /// Hechos que afectan a valores según el titular (ordenados por fuerza).
  List<Hecho> analizar(String titulo,
      {String resumen = '', String idioma = 'es', bool economica = false}) {
    final may = palabras(titulo);
    final minus = [for (final w in may) w.toLowerCase()];
    if (minus.isEmpty || minus.length > 60) return const [];
    var mayCtx = may, minusCtx = minus;
    if (resumen.isNotEmpty) {
      final extra = palabras(resumen);
      mayCtx = [...may, ...extra.take(80)];
      minusCtx = [for (final w in mayCtx) w.toLowerCase()];
    }
    if (_ruido.any((p) => p.aparece(may, minus))) return const [];
    final emp =
        empresas(may, minus, mayCtx: mayCtx, minusCtx: minusCtx, economica: economica);
    final marcas = _marcasEn(may, minus);
    final fr = _frases(may, minus, idioma, marcas);
    final perd = <List<int>>[];
    for (final p in _perdedor) {
      perd.addAll(p.buscar(may, minus));
    }
    final hayContrato = fr.any((f) => _deContrato.contains(f.regla.tipo));
    _Regla? veto;
    for (final x in fr) {
      if (_vetos.contains(x.regla.tipo)) {
        veto = x.regla;
        break;
      }
    }
    // "EMPRESA: texto..." (comunicados, titulares con dos puntos): toda la frase habla de ella
    final dosPuntos = titulo.indexOf(':');
    final cabecera = dosPuntos < 0 ? 0 : palabras(titulo.substring(0, dosPuntos)).length;
    // Para cada frase, las empresas que hacen de sujeto (justo antes) o de objeto (justo
    // después), con las que van encadenadas: "Repsol, Telefónica y Solaria suben"
    final sujetos = [
      for (final x in fr) x.regla.clase == 'sujeto' ? _cadena(emp, x.ini, true) : null
    ];
    final objetos = [
      for (final x in fr) x.regla.clase == 'objeto' ? _cadena(emp, x.fin, false) : null
    ];
    final out = <String, Hecho>{};

    void poner(String simbolo, String tipo, String nombre, int signo, String via, double fuerza,
        [bool ya = false, String de = '', bool posible = false]) {
      final f = (fuerza * 1000).round() / 1000;
      final previo = out[simbolo];
      if (previo != null) {
        final a = _ordenVia[via]!, b = _ordenVia[previo.via]!;
        if (a < b || (a == b && f <= previo.fuerza)) return;
      }
      out[simbolo] = Hecho(simbolo, tipo, nombre, signo, via, f, ya, de, posible);
    }

    final unico = {for (final e in emp) e.$1}.length == 1;
    for (var ke = 0; ke < emp.length; ke++) {
      final simbolo = emp[ke].$1, i = emp[ke].$2, f = emp[ke].$3;
      // ¿Viene justo detrás de "frente a", "en detrimento de"...? Es quien pierde
      final esPerdedor = perd.any((p) => i - p[1] >= 0 && i - p[1] <= 2);
      final encabeza = unico && i == 0 && cabecera > 0 && cabecera <= f + 3;
      _Candidato? mejor, mejorYa;
      for (var kx = 0; kx < fr.length; kx++) {
        final x = fr[kx];
        final r = x.regla;
        var tipo = r.tipo, nombre = r.nombre;
        var signo = r.signo;
        // La única marca es el nombre de la propia empresa: no vale
        if (r.con != null && !(marcas[r.con] ?? const []).any((m) => m[1] <= i || m[0] >= f)) {
          continue;
        }
        int d;
        if (r.clase == 'sujeto') {
          if (x.ini >= f) {
            // La empresa va antes de la frase: tiene que ser su sujeto
            if (!encabeza && !sujetos[kx]!.contains(ke)) continue;
            d = x.ini - f;
          } else {
            if (!unico) continue;
            d = i - x.fin > 0 ? i - x.fin : 0;
            if (d > _alcance['sujeto']!) continue;
          }
        } else if (r.clase == 'objeto') {
          if (x.fin <= i) {
            if (!objetos[kx]!.contains(ke)) continue;
            d = i - x.fin;
            if (i > x.fin && _agente.contains(minus[i - 1])) {
              // "la compra de X por Telefónica": Telefónica es quien compra (pero en
              // "oferta por Logista" el "por" es de la frase y Logista es la comprada)
              if (r.tipoAntes == null) continue;
              tipo = r.tipoAntes!;
              nombre = r.nombreAntes!;
              signo = r.signoAntes;
            }
          } else if (x.ini >= f && r.tipoAntes != null) {
            // La empresa va antes de la frase: es quien compra, no la comprada
            d = x.ini - f;
            if (d > _alcance['objeto']!) continue;
            tipo = r.tipoAntes!;
            nombre = r.nombreAntes!;
            signo = r.signoAntes;
          } else {
            continue;
          }
        } else {
          d = x.ini >= f ? x.ini - f : (x.fin <= i ? i - x.fin : 0);
          if (d > (encabeza ? 40 : _alcance['libre']!)) continue;
        }
        // "podría", "estudia"... justo antes de la frase (sin saltar otra frase): no es firme
        var previa = 0;
        for (final q in fr) {
          if (q.fin <= x.ini && q.fin > previa) previa = q.fin;
        }
        final posible = !r.ya &&
            !_siemprePendiente.contains(tipo) &&
            _condicionalEn(may, minus, x.ini - 6 > previa ? x.ini - 6 : previa, x.fin);
        final cand = _Candidato(d, tipo, nombre, signo, r.peso, posible);
        if (r.ya) {
          if (cand.mejorQue(mejorYa)) mejorYa = cand;
        } else if (cand.mejorQue(mejor)) {
          mejor = cand;
        }
      }
      // Un "se dispara tras adjudicarse..." es un contrato que ya se ha movido
      final ya = mejorYa != null;
      if (mejor == null) {
        mejor = mejorYa;
      } else if (mejorYa != null &&
          mejorYa.signo != 0 &&
          mejor.signo != mejorYa.signo &&
          mejorYa.d < mejor.d) {
        // El precio ya dice lo contrario que la regla y está más cerca: manda el precio
        mejor = _Candidato(
            mejor.d, mejor.tipo, mejor.nombre, mejorYa.signo, mejor.peso, mejor.posible);
      }
      if (mejor != null && veto != null && _vetables.contains(mejor.tipo)) {
        mejor = _Candidato(mejor.d, veto.tipo, veto.nombre, -1, veto.peso, false);
      }
      if (esPerdedor && (hayContrato || mejor != null)) {
        if (hayContrato) {
          poner(simbolo, 'contrato_perdido', 'Contrato perdido o anulado', -1, 'empresa', 1.0);
        } else {
          final m = mejor!;
          if (m.signo > 0) {
            poner(simbolo, '${m.tipo}_rival', '${m.nombre} (para un rival)', -1, 'empresa',
                m.peso * 0.7, ya, '', m.posible);
          } else {
            poner(simbolo, m.tipo, m.nombre, m.signo, 'empresa', m.peso, ya, '', m.posible);
          }
        }
        continue;
      }
      if (mejor == null) {
        // Sin hecho reconocido: queda como mención, con el tono de las palabras
        poner(simbolo, 'mencion', 'Se habla de la empresa', tono(minus, idioma), 'empresa', 0.2);
        continue;
      }
      poner(simbolo, mejor.tipo, mejor.nombre, mejor.signo, 'empresa', mejor.peso, ya, '',
          mejor.posible);
    }

    // Efecto sobre los rivales del mismo sector
    final nombrados = {for (final e in emp) e.$1};
    for (final h in out.values.toList()) {
      _Regla? regla;
      for (final x in fr) {
        if (x.regla.tipo == h.tipo) {
          regla = x.regla;
          break;
        }
      }
      final ef = regla?.rivales ?? 0;
      if (ef == 0) continue;
      for (final t in _temasDe[h.simbolo] ?? const <_Tema>[]) {
        if (t.relacion != 'rivales') continue;
        for (final rival in t.valores) {
          if (nombrados.contains(rival) || out.containsKey(rival)) continue;
          poner(rival, '${h.tipo}_rival', '${h.nombre} (de un rival)', h.signo * ef, 'rival',
              h.fuerza * 0.5, false, h.simbolo, h.posible);
        }
      }
    }

    // Hechos de todo un sector sin nombrar a ninguna empresa: solo los que cada sector
    // admite, y con la frase del hecho pegada a la palabra del sector
    if (emp.isEmpty && fr.isNotEmpty) {
      for (final t in _temas) {
        final donde = <List<int>>[];
        for (final p in t.palabras) {
          donde.addAll(p.buscar(may, minus));
        }
        if (donde.isEmpty) continue;
        _Regla? r;
        for (final x in fr) {
          if (!t.sector.containsKey(x.regla.tipo)) continue;
          var cerca = 1 << 20;
          for (final par in donde) {
            var dist = x.ini - par[1];
            if (par[0] - x.fin > dist) dist = par[0] - x.fin;
            if (dist < 0) dist = 0;
            if (dist < cerca) cerca = dist;
          }
          if (cerca > 5) continue;
          if (r == null || x.regla.peso > r.peso) r = x.regla;
        }
        if (r == null) continue;
        final signo = t.sector[r.tipo] ?? r.signo;
        for (final s in t.valores) {
          poner(s, '${r.tipo}_sector', '${r.nombre} en su sector', signo, 'sector', r.peso * 0.4,
              false, t.id);
        }
      }
    }

    // Factores macro (tipos de interés, petróleo, aranceles): la palabra del factor y,
    // pegada a ella, la frase que dice hacia dónde va. Manda la más cercana; un "no", "sin"
    // o "descarta" justo antes la anula, y no se salta un "y", "con", "mientras"... ("el
    // petróleo al alza y la inflación a la baja" habla de dos cosas distintas).
    for (final fac in _factores) {
      final donde = <List<int>>[];
      for (final p in fac.palabras) {
        donde.addAll(p.buscar(may, minus));
      }
      if (donde.isEmpty) continue;
      int? distancia(List<PatronTexto> pats) {
        int? mejor;
        for (final p in pats) {
          for (final x in p.buscar(may, minus)) {
            final pi = x[0], pf = x[1];
            var negada = false;
            for (var k = pi - 2 < 0 ? 0 : pi - 2; k < pi; k++) {
              if (_macroNo.contains(minus[k])) negada = true;
            }
            if (negada) continue;
            for (final par in donde) {
              final ti = par[0], tf = par[1];
              var d = 0;
              if (!(pi < tf && ti < pf)) {
                // No se pisan: se cuentan las palabras con significado que hay en medio
                final detras = pi >= tf;
                final desde = detras ? tf : pf, hasta = detras ? pi : ti;
                var corte = false;
                for (var k = desde; k < hasta; k++) {
                  final w = minus[k];
                  if (_macroCorte.contains(w)) corte = true;
                  if (!_macroRelleno.contains(w)) d++;
                }
                if (corte || d > (detras ? 3 : 2)) continue;
              }
              if (mejor == null || d < mejor) mejor = d;
            }
          }
        }
        return mejor;
      }

      final dSube = distancia(fac.sube), dBaja = distancia(fac.baja);
      if (dSube == dBaja) continue; // ni sube ni baja, o las dos cosas igual de cerca
      final sentido = dBaja == null || (dSube != null && dSube < dBaja) ? 1 : -1;
      fac.efecto.forEach((s, e) {
        if (out.containsKey(s)) return;
        poner(s, 'macro_${fac.id}_${sentido > 0 ? 'sube' : 'baja'}',
            '${fac.nombre}: ${sentido > 0 ? 'al alza' : 'a la baja'}', e * sentido, 'macro', 0.4,
            false, fac.id);
      });
    }

    final lista = out.values.toList();
    lista.sort((a, b) {
      final d = b.fuerza.compareTo(a.fuerza);
      return d != 0 ? d : a.simbolo.compareTo(b.simbolo);
    });
    return lista;
  }
}
