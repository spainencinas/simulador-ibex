/// El foco: los valores sobre los que hay una noticia que puede moverlos.
///
/// En cada ciclo el vigilante:
/// 1. Lee la prensa económica y los comunicados de la CNMV (ver fuentes.dart).
/// 2. Entiende cada titular nuevo (ver vigilante.dart): a qué empresas afecta,
///    con qué hecho y si les beneficia o les perjudica, también de rebote.
/// 3. Pone esos valores en el foco con su análisis técnico («cómo está el
///    valor») y un plan con precios fijados.
/// 4. Apunta qué hace el precio después (1, 3 y 5 sesiones) frente a su índice
///    y aprende de ello: cada tipo de noticia tiene su historial, y los casos
///    recientes pesan más que los antiguos.
library;

import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../analisis/estado.dart';
import '../analisis/estrategia.dart';
import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/valores.dart';
import 'fuentes.dart';
import 'vigilante.dart';

DateTime _f(dynamic ms) => DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());
DateTime? _fn(dynamic ms) => ms == null ? null : _f(ms);
double? _dn(dynamic x) => x == null ? null : (x as num).toDouble();

String _num(double x, [int dec = 1]) {
  final s = x.abs().toStringAsFixed(dec).replaceAll('.', ',');
  return x < 0 ? '−$s' : s;
}

String _pct(double x, [int dec = 1]) => '${x >= 0 ? '+' : ''}${_num(x, dec)} %';

String _precio(double x, String moneda) {
  final dec = x.abs() < 10 ? 3 : 2;
  return '${x.toStringAsFixed(dec).replaceAll('.', ',')} $moneda';
}

/// Un valor en el foco por un hecho concreto.
class EntradaFoco {
  final String simbolo, tipo;
  String nombre;
  int signo; // +1 le beneficia, −1 le perjudica, 0 pendiente o incierto
  String via; // empresa, rival, sector o macro
  String de;
  double fuerza;
  double fuerzaBase; // fuerza del hecho antes de sumar que lo cuenten varios medios
  bool ya; // la noticia ya hablaba de un movimiento del precio
  bool oficial; // viene de un comunicado a la CNMV
  bool posible; // el titular habla en condicional: todavía no es un hecho firme
  final DateTime desde;
  DateTime ultima;
  final List<Map<String, dynamic>> titulares; // {t, f, e, d}
  final List<String> medios;
  double? precioRef, indiceRef; // precio del valor y de su índice al detectarlo
  DateTime? sesionRef;
  String analisis, conclusion;
  double? entrada, stop, objetivo; // plan con precios fijados
  double? r1, r3, r5; // % del valor desde la referencia tras 1, 3 y 5 sesiones
  double? x1, x3, x5; // lo mismo descontando lo que hizo su índice
  bool cerrada;
  bool avisada;
  String simulacion; // qué ha hecho el simulador con ella

  EntradaFoco({
    required this.simbolo,
    required this.tipo,
    required this.nombre,
    required this.signo,
    required this.via,
    required this.de,
    required this.fuerza,
    required this.ya,
    required this.desde,
    required this.ultima,
    double? fuerzaBase,
    this.oficial = false,
    this.posible = false,
    List<Map<String, dynamic>>? titulares,
    List<String>? medios,
    this.precioRef,
    this.indiceRef,
    this.sesionRef,
    this.analisis = '',
    this.conclusion = '',
    this.entrada,
    this.stop,
    this.objetivo,
    this.r1,
    this.r3,
    this.r5,
    this.x1,
    this.x3,
    this.x5,
    this.cerrada = false,
    this.avisada = false,
    this.simulacion = '',
  })  : titulares = titulares ?? [],
        medios = medios ?? [],
        fuerzaBase = fuerzaBase ?? fuerza;

  String get clave => '$simbolo|$tipo';
  String get empresa => nombreDe(simbolo);
  bool get directa => via == 'empresa';

  /// Resultado a favor de lo previsto (frente al índice) en el plazo más largo medido.
  double? get aFavor {
    final x = x5 ?? x3 ?? x1;
    if (x == null || signo == 0) return null;
    return x * signo;
  }

  Map<String, dynamic> toJson() => {
        's': simbolo,
        'tipo': tipo,
        'nombre': nombre,
        'signo': signo,
        'via': via,
        'de': de,
        'fuerza': fuerza,
        'base': fuerzaBase,
        'ya': ya,
        'oficial': oficial,
        if (posible) 'posible': true,
        'desde': desde.millisecondsSinceEpoch,
        'ultima': ultima.millisecondsSinceEpoch,
        'titulares': titulares,
        'medios': medios,
        'precioRef': precioRef,
        'indiceRef': indiceRef,
        'sesionRef': sesionRef?.millisecondsSinceEpoch,
        'analisis': analisis,
        'conclusion': conclusion,
        'entrada': entrada,
        'stop': stop,
        'objetivo': objetivo,
        'r1': r1,
        'r3': r3,
        'r5': r5,
        'x1': x1,
        'x3': x3,
        'x5': x5,
        'cerrada': cerrada,
        'avisada': avisada,
        'sim': simulacion,
      };

  static EntradaFoco fromJson(Map<String, dynamic> j) => EntradaFoco(
        simbolo: j['s'] as String,
        tipo: j['tipo'] as String,
        nombre: j['nombre'] as String? ?? '',
        signo: ((j['signo'] as num?) ?? 0).toInt(),
        via: j['via'] as String? ?? 'empresa',
        de: j['de'] as String? ?? '',
        fuerza: _dn(j['fuerza']) ?? 0,
        fuerzaBase: _dn(j['base']),
        ya: j['ya'] == true,
        oficial: j['oficial'] == true,
        posible: j['posible'] == true,
        desde: _f(j['desde']),
        ultima: _f(j['ultima']),
        titulares: [
          for (final t in (j['titulares'] as List? ?? const [])) (t as Map).cast<String, dynamic>()
        ],
        medios: (j['medios'] as List? ?? const []).cast<String>().toList(),
        precioRef: _dn(j['precioRef']),
        indiceRef: _dn(j['indiceRef']),
        sesionRef: _fn(j['sesionRef']),
        analisis: j['analisis'] as String? ?? '',
        conclusion: j['conclusion'] as String? ?? '',
        entrada: _dn(j['entrada']),
        stop: _dn(j['stop']),
        objetivo: _dn(j['objetivo']),
        r1: _dn(j['r1']),
        r3: _dn(j['r3']),
        r5: _dn(j['r5']),
        x1: _dn(j['x1']),
        x3: _dn(j['x3']),
        x5: _dn(j['x5']),
        cerrada: j['cerrada'] == true,
        avisada: j['avisada'] == true,
        simulacion: j['sim'] as String? ?? '',
      );
}

/// Lo aprendido de un tipo de noticia: qué hizo el precio después, frente a
/// su índice y a favor de lo previsto. Los casos recientes pesan más (cada
/// caso nuevo resta un 3 % de peso a todos los anteriores).
class Experiencia {
  static const olvido = 0.97;
  double n1, n3; // casos con peso (los antiguos cuentan menos)
  int total1, total3; // casos reales
  double media1, media3; // % medio a favor a 1 y 3 sesiones
  double aciertos1, aciertos3; // fracción de casos a favor

  Experiencia({
    this.n1 = 0,
    this.n3 = 0,
    this.total1 = 0,
    this.total3 = 0,
    this.media1 = 0,
    this.media3 = 0,
    this.aciertos1 = 0,
    this.aciertos3 = 0,
  });

  void aprender(int sesiones, double aFavor) {
    // Un salto imposible suele ser un error de datos: no se aprende de él
    if (aFavor.abs() > 50) return;
    if (sesiones == 1) {
      n1 = n1 * olvido + 1;
      total1++;
      media1 += (aFavor - media1) / n1;
      aciertos1 += ((aFavor > 0 ? 1 : 0) - aciertos1) / n1;
    } else {
      n3 = n3 * olvido + 1;
      total3++;
      media3 += (aFavor - media3) / n3;
      aciertos3 += ((aFavor > 0 ? 1 : 0) - aciertos3) / n3;
    }
  }

  Map<String, dynamic> toJson() => {
        'n1': n1,
        'n3': n3,
        't1': total1,
        't3': total3,
        'm1': media1,
        'm3': media3,
        'a1': aciertos1,
        'a3': aciertos3,
      };

  static Experiencia fromJson(Map<String, dynamic> j) => Experiencia(
        n1: _dn(j['n1']) ?? 0,
        n3: _dn(j['n3']) ?? 0,
        total1: ((j['t1'] as num?) ?? 0).toInt(),
        total3: ((j['t3'] as num?) ?? 0).toInt(),
        media1: _dn(j['m1']) ?? 0,
        media3: _dn(j['m3']) ?? 0,
        aciertos1: _dn(j['a1']) ?? 0,
        aciertos3: _dn(j['a3']) ?? 0,
      );
}

class ResumenVigilancia {
  /// Entradas nuevas de este ciclo (para avisar y simular).
  final List<EntradaFoco> nuevas;
  /// Resultados medidos en este ciclo, ya redactados para el diario.
  final List<String> lecciones;
  final int titularesNuevos, fuentesLeidas, fuentesFalladas;
  const ResumenVigilancia(this.nuevas, this.lecciones, this.titularesNuevos, this.fuentesLeidas,
      this.fuentesFalladas);
}

/// Huella corta y estable de un titular (para no procesarlo dos veces).
String huella(String titulo) {
  final w = palabras(titulo).take(12).join(' ').toLowerCase();
  var h = 0x811c9dc5;
  for (final c in w.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

const _nombreVia = {
  'rival': 'Efecto de rebote por un competidor',
  'sector': 'Noticia que afecta a su sector',
  'macro': 'Factor general',
};

const _sinConfirmar = ' (sin confirmar)';
const _avisoPosible = 'Ojo: todavía no es un hecho firme (el titular habla de algo que «podría» pasar, '
    'que se «estudia» o se «negocia»): puede no llegar a ocurrir. ';

class Vigilancia {
  final Almacen al;
  Vigilancia(this.al);

  static const archivo = 'foco';
  static const _maxEntradas = 220;
  static const _maxNoticias = 350;

  Map<String, dynamic> leerTodo() => al.leerJson(archivo) ?? <String, dynamic>{};

  static List<EntradaFoco> entradasDe(Map<String, dynamic> j) => [
        for (final e in (j['entradas'] as List? ?? const []))
          EntradaFoco.fromJson((e as Map).cast<String, dynamic>())
      ];

  static Map<String, Experiencia> experienciaDe(Map<String, dynamic> j) => {
        for (final e in ((j['experiencia'] as Map?) ?? const {}).entries)
          e.key as String: Experiencia.fromJson((e.value as Map).cast<String, dynamic>())
      };

  /// Entradas del foco, las más importantes y recientes primero.
  List<EntradaFoco> entradas() => ordenar(entradasDe(leerTodo()), DateTime.now());

  static double importancia(EntradaFoco e, DateTime ahora) {
    final horas = ahora.difference(e.ultima).inMinutes / 60.0;
    final frescura = math.pow(0.5, math.max(0.0, horas) / 18.0).toDouble(); // vida media: 18 h
    final peso = e.directa ? 1.0 : 0.6;
    return e.fuerza * peso * (0.25 + 0.75 * frescura);
  }

  static List<EntradaFoco> ordenar(List<EntradaFoco> l, DateTime ahora) {
    l.sort((a, b) => importancia(b, ahora).compareTo(importancia(a, ahora)));
    return l;
  }

  /// Frase con lo aprendido de un tipo de noticia (o null si aún no hay casos).
  static String? fraseExperiencia(String tipo, Map<String, Experiencia> exp, {int signo = 0}) {
    final e = exp[tipo];
    if (e == null || e.total3 < 5) {
      // Sin casos propios todavía: lo medido en la prensa de 2019 a 2026
      final h = Vigilante.propio.historico[tipo];
      if (h == null) return null;
      final reaccion = (h['reaccion'] as num).toDouble(), deriva = (h['deriva3'] as num).toDouble();
      final despues = signo > 0 && deriva <= -0.2
          ? 'después devolvió parte (${_pct(deriva)} en las 3 sesiones posteriores): llegar tarde '
              'a una buena noticia no ha compensado'
          : signo < 0 && deriva <= -0.3
              ? 'después siguió cayendo (${_pct(deriva)} más en las 3 sesiones posteriores)'
              : 'después hizo ${_pct(deriva)} en las 3 sesiones posteriores';
      return 'En la prensa de 2019 a 2026 (${h['casos']} casos en la bolsa española), tras una '
          'noticia así el valor hizo de media ${_pct(reaccion)} frente al IBEX entre el día de la '
          'noticia y el siguiente, y $despues.';
    }
    return 'Mi experiencia con noticias de este tipo: en ${e.total3} casos, el valor ha hecho de '
        'media ${_pct(e.media3)} en 3 sesiones a favor de lo previsto y frente a su índice '
        '(${_num(e.aciertos3 * 100, 0)} % de las veces a favor).';
  }

  // ---------------------------------------------------------------------------
  // Ciclo
  // ---------------------------------------------------------------------------

  /// Lee las fuentes que tocan, pone en el foco los valores afectados y
  /// actualiza el seguimiento. [refrescar] descarga precios recientes de los
  /// símbolos que se le pidan. [soloSeguir]: sin leer noticias (sin red).
  Future<ResumenVigilancia> ciclo({
    required DateTime ahora,
    required Future<void> Function(Set<String> simbolos) refrescar,
    http.Client? cliente,
    void Function(String mensaje)? progreso,
    List<Fuente>? lista,
    bool soloSeguir = false,
    List<Titular>? titularesDePrueba,
  }) async {
    final j = leerTodo();
    final ciclo = ((j['ciclo'] as num?) ?? 0).toInt() + 1;
    final primeraVez = j['ciclo'] == null;
    final entradas = entradasDe(j);
    final exp = experienciaDe(j);
    final vistos = Map<String, dynamic>.from((j['vistos'] as Map?) ?? const {});
    final estadoFuentes = Map<String, dynamic>.from((j['fuentes'] as Map?) ?? const {});
    final noticias = [
      for (final n in (j['noticias'] as List? ?? const [])) (n as Map).cast<String, dynamic>()
    ];
    final menciones = Map<String, dynamic>.from((j['menciones'] as Map?) ?? const {});

    var leidas = 0, falladas = 0, titularesNuevos = 0;
    final nuevas = <EntradaFoco>[];

    if (titularesDePrueba != null) {
      // (para las pruebas: titulares dados a mano, sin leer ninguna fuente)
      for (final t in titularesDePrueba) {
        final h = huella(t.titulo);
        if (vistos.containsKey(h)) continue;
        vistos[h] = ahora.millisecondsSinceEpoch;
        titularesNuevos++;
        _procesar(t, ahora, entradas, nuevas, noticias, menciones);
      }
    } else if (!soloSeguir) {
      final tocan = [
        for (final f in lista ?? fuentes)
          if (primeraVez || ciclo % f.cada == 0) f
      ];
      progreso?.call('Leyendo ${tocan.length} fuentes de noticias...');
      final propio = cliente == null;
      final c = cliente ?? http.Client();
      try {
        const lote = 8;
        for (var a = 0; a < tocan.length; a += lote) {
          final grupo = tocan.sublist(a, math.min(a + lote, tocan.length));
          final resultados = await Future.wait([
            for (final f in grupo) _leerUna(f, c, (estadoFuentes[f.id] as Map?) ?? const {})
          ]);
          for (final (f, r, error) in resultados) {
            final previo = ((estadoFuentes[f.id] as Map?) ?? const {}).cast<String, dynamic>();
            if (r == null) {
              falladas++;
              estadoFuentes[f.id] = {
                ...previo,
                'nombre': f.nombre,
                'error': error,
                'fallo': ahora.millisecondsSinceEpoch,
              };
              continue;
            }
            leidas++;
            var nuevosDeFuente = 0;
            final yaLeida = previo['ok'] != null;
            for (final t in r.titulares) {
              // Solo noticias recientes; sin fecha, solo si la fuente ya se leía antes
              if (t.fecha != null) {
                if (ahora.difference(t.fecha!).inHours > 36) continue;
              } else if (!yaLeida) {
                continue;
              }
              final h = huella(t.titulo);
              if (vistos.containsKey(h)) continue;
              vistos[h] = ahora.millisecondsSinceEpoch;
              nuevosDeFuente++;
              titularesNuevos++;
              _procesar(t, ahora, entradas, nuevas, noticias, menciones);
            }
            estadoFuentes[f.id] = {
              'nombre': f.nombre,
              'ok': ahora.millisecondsSinceEpoch,
              'n': r.sinCambios ? (previo['n'] ?? 0) : r.titulares.length,
              'nuevos': nuevosDeFuente,
              'sinCambios': r.sinCambios,
              if (r.etag != null) 'etag': r.etag,
              if (r.modificado != null) 'mod': r.modificado,
            };
          }
        }
      } finally {
        if (propio) c.close();
      }
    }

    // Precio de referencia, análisis y plan de las entradas nuevas
    if (nuevas.isNotEmpty) {
      final pedir = {for (final e in nuevas.take(40)) e.simbolo};
      progreso?.call('Analizando ${pedir.length} valores en el foco...');
      try {
        await refrescar(pedir);
      } catch (_) {}
      for (final e in nuevas) {
        _situar(e, ahora, exp);
      }
    }

    // Seguimiento de todas las abiertas y aprendizaje
    final lecciones = <String>[];
    for (final e in entradas) {
      if (e.cerrada) continue;
      if (e.precioRef == null) _situar(e, ahora, exp);
      _seguir(e, ahora, exp, lecciones);
    }

    // Limpieza
    entradas.removeWhere((e) => ahora.difference(e.desde).inDays > 45);
    if (entradas.length > _maxEntradas) {
      entradas.sort((a, b) => b.desde.compareTo(a.desde));
      entradas.removeRange(_maxEntradas, entradas.length);
    }
    final limite = ahora.subtract(const Duration(days: 6)).millisecondsSinceEpoch;
    vistos.removeWhere((_, v) => (v as num) < limite);
    if (noticias.length > _maxNoticias) noticias.removeRange(_maxNoticias, noticias.length);
    final hoy = '${ahora.year}-${ahora.month}-${ahora.day}';
    menciones.removeWhere((_, v) => (v as Map)['dia'] != hoy);
    final resumenPrevio = (j['resumen'] as Map?) ?? const {};

    al.guardarJson(archivo, {
      'ciclo': ciclo,
      'hora': ahora.millisecondsSinceEpoch,
      if (!soloSeguir) 'lectura': ahora.millisecondsSinceEpoch else 'lectura': j['lectura'],
      'entradas': [for (final e in entradas) e.toJson()],
      'experiencia': exp.map((k, v) => MapEntry(k, v.toJson())),
      'noticias': noticias,
      'vistos': vistos,
      'fuentes': estadoFuentes,
      'menciones': menciones,
      'resumen': {
        'leidas': soloSeguir ? resumenPrevio['leidas'] : leidas,
        'falladas': soloSeguir ? resumenPrevio['falladas'] : falladas,
        'titulares': ((resumenPrevio['titulares'] as num?) ?? 0) + titularesNuevos,
      },
    });
    return ResumenVigilancia(nuevas, lecciones, titularesNuevos, leidas, falladas);
  }

  Future<(Fuente, Lectura?, String?)> _leerUna(Fuente f, http.Client c, Map previo) async {
    try {
      final r = await leerFuente(f,
          cliente: c, etag: previo['etag'] as String?, modificado: previo['mod'] as String?);
      return (f, r, null);
    } catch (e) {
      final txt = '$e';
      return (f, null, txt.length > 90 ? txt.substring(0, 90) : txt);
    }
  }

  /// Guarda cambios hechos desde fuera en entradas concretas (qué ha simulado
  /// el motor con ellas, si ya se han avisado...).
  void anotar(Iterable<EntradaFoco> cambiadas) {
    final j = leerTodo();
    final mapa = {for (final e in cambiadas) '${e.clave}|${e.desde.millisecondsSinceEpoch}': e};
    if (mapa.isEmpty) return;
    final lista = (j['entradas'] as List? ?? const []).toList();
    for (var i = 0; i < lista.length; i++) {
      final m = (lista[i] as Map).cast<String, dynamic>();
      final e = mapa['${m['s']}|${m['tipo']}|${m['desde']}'];
      if (e != null) lista[i] = e.toJson();
    }
    j['entradas'] = lista;
    al.guardarJson(archivo, j);
  }

  // ---------------------------------------------------------------------------
  // Un titular nuevo
  // ---------------------------------------------------------------------------
  void _procesar(Titular t, DateTime ahora, List<EntradaFoco> entradas, List<EntradaFoco> nuevas,
      List<Map<String, dynamic>> noticias, Map<String, dynamic> menciones) {
    final hechos = Vigilante.propio
        .analizar(t.titulo, resumen: t.resumen, idioma: t.idioma, economica: t.economica);
    if (hechos.isEmpty) return;
    final fecha = t.fecha == null || t.fecha!.isAfter(ahora) ? ahora : t.fecha!;
    final ficha = <String, dynamic>{
      't': t.titulo,
      'f': t.fuente,
      'e': t.enlace,
      'd': fecha.millisecondsSinceEpoch,
    };

    // Para la lista de noticias leídas: solo lo que nombra a una empresa o
    // afecta a un sector con un hecho reconocido
    final directos = hechos.where((h) => h.via == 'empresa').toList();
    final conHecho = hechos.where((h) => h.tipo != 'mencion').toList();
    if (directos.isNotEmpty || conHecho.isNotEmpty) {
      noticias.insert(0, {
        ...ficha,
        if (t.oficial) 'o': true,
        'h': [
          for (final h in (conHecho.isNotEmpty ? conHecho : directos).take(6))
            {'s': h.simbolo, 'tipo': h.tipo, 'n': h.nombreMostrado, 'g': h.signo, 'v': h.via}
        ],
      });
    }

    for (final h in hechos) {
      if (h.tipo == 'mencion') {
        _mencion(h, t, fecha, ahora, entradas, nuevas, menciones, ficha);
        continue;
      }
      if (h.fuerza < 0.3) continue;
      _apuntar(h.simbolo, h.tipo, h.nombre, h.signo, h.via, h.de, h.fuerza, h.ya, t.oficial, t.fuente,
          fecha, ficha, entradas, nuevas,
          posible: h.posible);
    }
  }

  void _apuntar(String simbolo, String tipo, String nombre, int signo, String via, String de,
      double fuerza, bool ya, bool oficial, String medio, DateTime fecha,
      Map<String, dynamic> ficha, List<EntradaFoco> entradas, List<EntradaFoco> nuevas,
      {bool posible = false}) {
    EntradaFoco? e;
    for (final x in entradas) {
      if (x.simbolo == simbolo &&
          x.tipo == tipo &&
          !x.cerrada &&
          fecha.difference(x.ultima).inHours.abs() <= 72) {
        e = x;
        break;
      }
    }
    if (e == null) {
      e = EntradaFoco(
        simbolo: simbolo,
        tipo: tipo,
        nombre: posible ? '$nombre$_sinConfirmar' : nombre,
        signo: signo,
        via: via,
        de: de,
        fuerza: fuerza * (oficial ? 1.2 : 1.0),
        ya: ya,
        oficial: oficial,
        posible: posible,
        desde: fecha,
        ultima: fecha,
        titulares: [ficha],
        medios: [medio],
      );
      entradas.add(e);
      nuevas.add(e);
      return;
    }
    // La misma noticia en más medios: gana fuerza
    if (e.posible && !posible) {
      // Otro medio ya lo da por hecho: deja de ser «sin confirmar»
      e.posible = false;
      e.nombre = nombre;
      e.conclusion = e.conclusion.replaceFirst(_avisoPosible, '');
    }
    if (fecha.isAfter(e.ultima)) e.ultima = fecha;
    if (!e.medios.contains(medio)) e.medios.add(medio);
    if (e.titulares.length < 6) e.titulares.add(ficha);
    if (oficial) e.oficial = true;
    e.fuerzaBase = math.max(e.fuerzaBase, fuerza * (e.oficial ? 1.2 : 1.0));
    e.fuerza = e.fuerzaBase * (1 + 0.25 * math.min(e.medios.length - 1, 4));
  }

  /// Muchos medios hablando de una empresa el mismo día, aunque ninguno cuente
  /// un hecho reconocible, también es motivo para mirarla.
  void _mencion(Hecho h, Titular t, DateTime fecha, DateTime ahora, List<EntradaFoco> entradas,
      List<EntradaFoco> nuevas, Map<String, dynamic> menciones, Map<String, dynamic> ficha) {
    final hoy = '${ahora.year}-${ahora.month}-${ahora.day}';
    final previa = menciones[h.simbolo] as Map?;
    final m = previa == null || previa['dia'] != hoy
        ? <String, dynamic>{'dia': hoy, 'medios': <String>[], 'pos': 0, 'neg': 0}
        : Map<String, dynamic>.from(previa);
    final medios = (m['medios'] as List).cast<String>().toList();
    if (!medios.contains(t.fuente)) medios.add(t.fuente);
    m['medios'] = medios;
    if (h.signo > 0) m['pos'] = ((m['pos'] as num?) ?? 0) + 1;
    if (h.signo < 0) m['neg'] = ((m['neg'] as num?) ?? 0) + 1;
    menciones[h.simbolo] = m;
    // De las grandes del Nasdaq se habla a todas horas: hace falta más ruido para destacar
    if (medios.length < (esEeuu(h.simbolo) ? 8 : 4)) return;
    final signo = ((m['pos'] as num) - (m['neg'] as num)).sign.toInt();
    _apuntar(h.simbolo, 'atencion', 'Muchas noticias sobre la empresa', signo, 'empresa', '', 0.4,
        false, false, t.fuente, fecha, ficha, entradas, nuevas);
  }

  // ---------------------------------------------------------------------------
  // Precio de referencia, «cómo está el valor» y plan
  // ---------------------------------------------------------------------------
  void _situar(EntradaFoco e, DateTime ahora, Map<String, Experiencia> exp) {
    final s = al.leerReciente(e.simbolo);
    if (s == null || s.velas.length < 30) {
      e.conclusion = 'Todavía no tengo precios de este valor para analizarlo.';
      return;
    }
    final m = mercadoDeSimbolo(e.simbolo);
    final moneda = monedaDe(e.simbolo);
    final usd = m == Mercado.eeuu;
    // Parte de la sesión transcurrida (para comparar el volumen)
    var fraccion = 1.0;
    final ultima = s.velas.last.fecha;
    if (!velaCompletaEn(m, ultima, ahora)) {
      final h = horaMercado(m, ahora);
      final apertura = minutoApertura(m);
      final cierre = m == Mercado.espana ? 17 * 60 + 30 : 16 * 60;
      fraccion = ((h.hour * 60 + h.minute - apertura) / (cierre - apertura)).clamp(0.1, 1.0).toDouble();
    }
    final est = estadoDe(s, moneda: moneda, fraccionSesion: fraccion);
    if (est == null) return;
    e.precioRef = est.precio;
    e.sesionRef = est.sesion;
    e.indiceRef = al.leerReciente(indiceDe(m))?.ultima?.cierre;
    e.analisis = est.texto;

    final atr = est.atr;
    final t = StringBuffer();
    if (e.posible) t.write(_avisoPosible);
    if (!e.directa) {
      final origen = e.via == 'rival' ? nombreDe(e.de) : Vigilante.propio.nombreDeOrigen(e.de);
      t.write('${_nombreVia[e.via] ?? 'Efecto indirecto'} ($origen). ');
    }
    if (e.tipo == 'atencion') {
      // Muchos medios a la vez, pero sin un hecho concreto: no se saca conclusión de compra
      t.write('Hoy se habla mucho de este valor y el tono de los titulares es '
          '${e.signo > 0 ? 'más bien positivo' : e.signo < 0 ? 'más bien negativo' : 'neutro'}, pero '
          'no he reconocido un hecho concreto. Cuando un valor acapara titulares suele moverse '
          'más de lo normal: conviene leer las noticias y vigilar el precio'
          '${est.soporte == null ? '.' : ' (soporte en ${_precio(est.soporte!, moneda)}).'}');
    } else if (e.signo > 0) {
      if (e.ya) {
        t.write('La noticia le beneficia, pero el precio ya la ha recogido '
            '(${_pct(est.varDia)} en la sesión). Perseguir una subida que ya ha ocurrido suele '
            'salir mal: mejor esperar un retroceso'
            '${est.soporte == null ? '' : ' hacia ${_precio(est.soporte!, moneda)}'}.');
      } else if (est.rsi > 72) {
        t.write('La noticia le beneficia, pero el valor ya viene muy subido a corto plazo '
            '(RSI ${_num(est.rsi, 0)}): hay menos recorrido y más riesgo de recogida de beneficios.');
      } else if (est.alcista == true) {
        t.write('La noticia le beneficia y el valor está en tendencia alcista: candidato a compra.');
      } else if (est.alcista == false) {
        t.write('La noticia le beneficia, pero el valor viene en tendencia bajista: puede dar un '
            'rebote, con más riesgo'
            '${est.resistencia == null ? '' : ' y resistencia en ${_precio(est.resistencia!, moneda)}'}.');
      } else {
        t.write('La noticia le beneficia.');
      }
      if (atr != null && atr > 0 && !e.ya) {
        final entrada = redondearPrecio(est.precio, usd: usd);
        final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
        if (stop > 0) {
          e.entrada = entrada;
          e.stop = stop;
          e.objetivo = redondearPrecio(
              entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop),
              usd: usd);
          t.write(' Plan: compra con orden limitada a ${_precio(entrada, moneda)} como máximo '
              '(el precio al salir la noticia; si se escapa por encima, no se persigue), stop loss '
              '${_precio(stop, moneda)} y objetivo ${_precio(e.objetivo!, moneda)}.');
        }
      }
    } else if (e.signo < 0) {
      t.write(e.ya
          ? 'La noticia le perjudica y el precio ya lo refleja (${_pct(est.varDia)} en la sesión). '
          : 'La noticia le perjudica: no es momento de comprarlo. ');
      t.write('Si lo tienes, vigila el stop'
          '${est.soporte == null ? '.' : ': el soporte está en ${_precio(est.soporte!, moneda)} y, si lo pierde, la caída puede acelerarse.'}');
    } else {
      t.write(e.tipo.startsWith('contrato_pendiente')
          ? 'Pendiente de resolverse: hay que vigilarlo de cerca. '
          : 'No está claro si le beneficia o le perjudica: hay que vigilar cómo reacciona el precio. ');
      if (atr != null && atr > 0) {
        t.write('Si sale a su favor, la referencia para comprar sería ${_precio(est.precio, moneda)} '
            'con stop en ${_precio(math.max(est.precio - Riesgo.multiplicadorAtrStop * atr, 0.0), moneda)}'
            '${est.soporte == null ? '.' : '; si sale en contra, el soporte está en ${_precio(est.soporte!, moneda)}.'}');
      }
    }
    if (est.precio < precioMinimo) {
      t.write(' Cotiza por debajo de ${precioMinimo.toStringAsFixed(2).replaceAll('.', ',')} $moneda: '
          'demasiado arriesgado para el simulador.');
    } else if (est.liquidez < 15000) {
      t.write(' Se negocia muy poco: cuesta comprar y vender sin mover el precio.');
    }
    final frase = fraseExperiencia(e.tipo, exp, signo: e.signo);
    t.write(frase == null
        ? ' Aún tengo pocos casos de este tipo de noticia para saber cómo suele reaccionar el precio.'
        : ' $frase');
    e.conclusion = t.toString();
  }

  // ---------------------------------------------------------------------------
  // Qué hizo el precio después
  // ---------------------------------------------------------------------------
  void _seguir(EntradaFoco e, DateTime ahora, Map<String, Experiencia> exp, List<String> lecciones) {
    final ref = e.sesionRef, p0 = e.precioRef;
    if (ref == null || p0 == null || p0 <= 0) {
      if (ahora.difference(e.desde).inDays > 10) e.cerrada = true;
      return;
    }
    final s = al.leerReciente(e.simbolo);
    if (s == null) return;
    final m = mercadoDeSimbolo(e.simbolo);
    final i0 = s.indiceDe(ref);
    if (i0 < 0) {
      if (ahora.difference(e.desde).inDays > 12) e.cerrada = true;
      return;
    }
    final indice = al.leerReciente(indiceDe(m));

    double? resultado(int k) {
      final i = i0 + k;
      if (i >= s.velas.length) return null;
      if (!velaCompletaEn(m, s.velas[i].fecha, ahora)) return null;
      return (s.velas[i].cierre / p0 - 1) * 100;
    }

    double indiceEn(int k) {
      final q0 = e.indiceRef;
      if (indice == null || q0 == null || q0 <= 0) return 0;
      final fecha = s.velas[i0 + k].fecha;
      double? cierre;
      for (final v in indice.velas) {
        if (v.fecha.isAfter(fecha)) break;
        cierre = v.cierre;
      }
      return cierre == null ? 0 : (cierre / q0 - 1) * 100;
    }

    final nombreIndice = nombreDe(indiceDe(m));
    if (e.r1 == null) {
      final r = resultado(1);
      if (r != null) {
        e.r1 = r;
        e.x1 = r - indiceEn(1);
        if (e.signo != 0) (exp[e.tipo] ??= Experiencia()).aprender(1, e.x1! * e.signo);
      }
    }
    if (e.r3 == null) {
      final r = resultado(3);
      if (r != null) {
        e.r3 = r;
        e.x3 = r - indiceEn(3);
        if (e.signo != 0) {
          final x = (exp[e.tipo] ??= Experiencia());
          final aFavor = e.x3! * e.signo;
          x.aprender(3, aFavor);
          lecciones.add('${e.empresa} (${e.nombre.toLowerCase()}, '
              '${e.signo > 0 ? 'le beneficiaba' : 'le perjudicaba'}): ${_pct(e.r3!)} en 3 sesiones, '
              '${_pct(e.x3!)} frente al $nombreIndice. '
              '${aFavor > 0 ? 'Acerté.' : 'Fallé.'}'
              '${x.total3 >= 5 ? ' Este tipo de noticia lleva ${_pct(x.media3)} de media a favor en ${x.total3} casos.' : ''}');
        }
      }
    }
    if (e.r5 == null) {
      final r = resultado(5);
      if (r != null) {
        e.r5 = r;
        e.x5 = r - indiceEn(5);
        e.cerrada = true;
      }
    }
    if (!e.cerrada && ahora.difference(e.desde).inDays > 14) e.cerrada = true;
  }
}
