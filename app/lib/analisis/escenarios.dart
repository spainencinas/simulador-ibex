/// Repaso de escenarios antes de comprar: qué hizo un valor otras veces que pasó algo
/// así (una guerra, un cambio de gobierno, una subida fuerte del petróleo, una caída
/// fuerte de la bolsa o una subida de los tipos de interés) y qué le habría pasado a
/// una operación con el stop que se va a poner.
///
/// Dos clases de escenarios:
///  - con fecha: sucesos de una lista (guerras, cambios de gobierno). Se mira del
///    último cierre anterior al suceso a 20 sesiones después;
///  - medibles con precios: tramos de 20 sesiones en los que el petróleo sube un 15 %
///    o más, el índice de la bolsa cae un 10 % o más, o el tipo del bono de Estados
///    Unidos a 10 años sube medio punto o más. Se mira lo que hizo el valor en ese
///    mismo tramo.
///
/// Es lo que pasó, no lo que va a pasar; con pocos casos el dato vale poco y se dice.
library;

import '../datos/serie.dart';
import '../datos/valores.dart';

/// Sesiones de cada tramo que se mira.
const sesionesDeEscenario = 20;

/// Un suceso con fecha.
class Suceso {
  final DateTime fecha;
  final String nombre;
  const Suceso(this.fecha, this.nombre);
}

/// Guerras y ataques que movieron las bolsas (el día en que empezaron).
final sucesosDeGuerra = <Suceso>[
  Suceso(DateTime(2001, 9, 11), 'atentados del 11-S'),
  Suceso(DateTime(2003, 3, 20), 'guerra de Irak'),
  Suceso(DateTime(2022, 2, 24), 'invasión de Ucrania'),
  Suceso(DateTime(2023, 10, 7), 'ataque de Hamás y guerra de Gaza'),
  Suceso(DateTime(2025, 6, 13), 'ataque de Israel a Irán'),
  Suceso(DateTime(2026, 2, 28), 'guerra de Estados Unidos e Israel con Irán'),
];

/// Elecciones tras las que cambió el partido en el Gobierno (y la moción de censura de
/// 2018), en España; y elecciones en las que cambió el presidente, en Estados Unidos.
final cambiosDeGobierno = <Mercado, List<Suceso>>{
  Mercado.espana: [
    Suceso(DateTime(2004, 3, 14), 'elecciones de 2004'),
    Suceso(DateTime(2011, 11, 20), 'elecciones de 2011'),
    Suceso(DateTime(2018, 6, 1), 'moción de censura de 2018'),
    Suceso(DateTime(2026, 11, 29), 'elecciones de 2026'),
  ],
  Mercado.eeuu: [
    Suceso(DateTime(2000, 11, 7), 'elecciones de 2000'),
    Suceso(DateTime(2008, 11, 4), 'elecciones de 2008'),
    Suceso(DateTime(2016, 11, 8), 'elecciones de 2016'),
    Suceso(DateTime(2020, 11, 3), 'elecciones de 2020'),
    Suceso(DateTime(2024, 11, 5), 'elecciones de 2024'),
  ],
};

/// Un tramo de fechas (de un escenario medible).
class Tramo {
  final DateTime inicio, fin;
  const Tramo(this.inicio, this.fin);
}

/// Tramos de [sesionesDeEscenario] sesiones, sin solaparse, en los que la serie cambia
/// al menos [umbral]: en porcentaje o, con [enPuntos], en puntos (para los tipos de
/// interés); con [caida], hacia abajo.
List<Tramo> tramosDe(Serie s, {required double umbral, bool enPuntos = false, bool caida = false}) {
  final v = s.velas;
  final tramos = <Tramo>[];
  var i = sesionesDeEscenario;
  while (i < v.length) {
    if (_cumple(v, i, umbral, enPuntos, caida)) {
      tramos.add(Tramo(v[i - sesionesDeEscenario].fecha, v[i].fecha));
      i += sesionesDeEscenario;
    } else {
      i++;
    }
  }
  return tramos;
}

bool _cumple(List<Vela> v, int i, double umbral, bool enPuntos, bool caida) {
  final antes = v[i - sesionesDeEscenario].cierre, ahora = v[i].cierre;
  if (antes <= 0) return false;
  final cambio = enPuntos ? ahora - antes : (ahora / antes - 1) * 100;
  return caida ? cambio <= -umbral : cambio >= umbral;
}

/// ¿Se está dando ahora ese movimiento? (las últimas [sesionesDeEscenario] sesiones)
bool seEstaDando(Serie s, {required double umbral, bool enPuntos = false, bool caida = false}) =>
    s.velas.length > sesionesDeEscenario &&
    _cumple(s.velas, s.velas.length - 1, umbral, enPuntos, caida);

/// Última vela con fecha anterior o igual a [fecha] (o estrictamente anterior con
/// [estricto]); -1 si no hay.
int _hasta(List<Vela> v, DateTime fecha, {bool estricto = false}) {
  var a = 0, b = v.length - 1, r = -1;
  while (a <= b) {
    final m = (a + b) >> 1;
    final antes = estricto ? v[m].fecha.isBefore(fecha) : !v[m].fecha.isAfter(fecha);
    if (antes) {
      r = m;
      a = m + 1;
    } else {
      b = m - 1;
    }
  }
  return r;
}

/// Lo que hizo una serie en un tramo: resultado y peor mínimo, en % sobre el cierre
/// inicial. Null si no cotizaba entonces o el dato es imposible.
class _Hecho {
  final double resultado, minimo;
  const _Hecho(this.resultado, this.minimo);
}

_Hecho? _entre(List<Vela> v, int a, int b) {
  if (a < 0 || b <= a || b > v.length - 1) return null;
  final inicio = v[a].cierre;
  if (inicio <= 0) return null;
  final q = v[b].cierre / inicio;
  if (q > 3 || q < 1 / 3) return null; // un salto así es un error de datos
  var minimo = double.infinity;
  for (var k = a + 1; k <= b; k++) {
    if (v[k].minimo < minimo) minimo = v[k].minimo;
  }
  return _Hecho((q - 1) * 100, (minimo / inicio - 1) * 100);
}

bool _cerca(DateTime a, DateTime b) => b.difference(a).inDays.abs() <= 10;

_Hecho? _enTramo(Serie s, Tramo t) {
  final v = s.velas;
  final a = _hasta(v, t.inicio), b = _hasta(v, t.fin);
  if (a < 0 || b <= a || !_cerca(v[a].fecha, t.inicio) || !_cerca(v[b].fecha, t.fin)) return null;
  return _entre(v, a, b);
}

_Hecho? _trasSuceso(Serie s, DateTime dia) {
  final v = s.velas;
  final a = _hasta(v, dia, estricto: true);
  if (a < 0 || !_cerca(v[a].fecha, dia)) return null;
  return _entre(v, a, a + sesionesDeEscenario);
}

/// Lo que dice el repaso de un escenario para un valor.
class ResultadoEscenario {
  final String clave, titulo;

  /// Cómo se cuentan los casos, para la letra pequeña.
  final String comoSeMide;

  /// Casos en los que el valor ya cotizaba.
  final int casos;

  /// Lo que hizo el valor de media y lo que hizo su índice en los mismos casos (%).
  final double mediaPct, indicePct;

  /// En cuántos acabó subiendo, el peor resultado (%) y en cuántos habría saltado un
  /// stop a la distancia de la operación.
  final int subio;
  final double peorPct;
  final int tocoStop;

  /// ¿Se está dando ahora? Y, si es un suceso con fecha, cuál.
  final bool enMarcha;
  final String cual;

  const ResultadoEscenario({
    required this.clave,
    required this.titulo,
    required this.comoSeMide,
    required this.casos,
    required this.mediaPct,
    required this.indicePct,
    required this.subio,
    required this.peorPct,
    required this.tocoStop,
    this.enMarcha = false,
    this.cual = '',
  });

  /// Con menos de 5 casos el dato vale poco.
  bool get pocosCasos => casos < 5;

  Map<String, dynamic> toJson() => {
        'k': clave,
        't': titulo,
        'c': comoSeMide,
        'n': casos,
        'm': mediaPct,
        'i': indicePct,
        's': subio,
        'p': peorPct,
        'x': tocoStop,
        if (enMarcha) 'ya': true,
        if (cual.isNotEmpty) 'cual': cual,
      };

  static ResultadoEscenario fromJson(Map<String, dynamic> j) => ResultadoEscenario(
        clave: j['k'] as String,
        titulo: j['t'] as String,
        comoSeMide: (j['c'] as String?) ?? '',
        casos: (j['n'] as num).toInt(),
        mediaPct: (j['m'] as num).toDouble(),
        indicePct: (j['i'] as num).toDouble(),
        subio: (j['s'] as num).toInt(),
        peorPct: (j['p'] as num).toDouble(),
        tocoStop: (j['x'] as num).toInt(),
        enMarcha: j['ya'] == true,
        cual: (j['cual'] as String?) ?? '',
      );
}

class _Cuenta {
  int n = 0, subio = 0, tocoStop = 0;
  double suma = 0, sumaIndice = 0, peor = double.infinity;

  void apunta(_Hecho? valor, _Hecho? indice, double stopPct) {
    if (valor == null || indice == null) return;
    n++;
    suma += valor.resultado;
    sumaIndice += indice.resultado;
    if (valor.resultado > 0) subio++;
    if (valor.resultado < peor) peor = valor.resultado;
    if (valor.minimo <= -stopPct) tocoStop++;
  }

  ResultadoEscenario resultado(String clave, String titulo, String comoSeMide,
          {bool enMarcha = false, String cual = ''}) =>
      ResultadoEscenario(
        clave: clave,
        titulo: titulo,
        comoSeMide: comoSeMide,
        casos: n,
        mediaPct: n == 0 ? 0 : suma / n,
        indicePct: n == 0 ? 0 : sumaIndice / n,
        subio: subio,
        peorPct: n == 0 ? 0 : peor,
        tocoStop: tocoStop,
        enMarcha: enMarcha,
        cual: cual,
      );
}

/// El repaso de un valor: un resultado por escenario. [valor] e [indice], con todo su
/// histórico; [petroleo] (Brent) y [tipos] (bono de EE. UU. a 10 años), si se tienen.
/// [stopPct] = a qué distancia de la compra queda el stop, en % (positivo). [ahora]
/// sirve para saber si un suceso con fecha es reciente (30 días).
List<ResultadoEscenario> repasarEscenarios({
  required Serie valor,
  required Serie indice,
  Serie? petroleo,
  Serie? tipos,
  required double stopPct,
  DateTime? ahora,
}) {
  final mercado = mercadoDeSimbolo(valor.simbolo);
  final nombreIndice = nombreDe(indiceDe(mercado));
  final hoy = ahora ?? DateTime.now();
  final resultados = <ResultadoEscenario>[];

  void conFecha(String clave, String titulo, List<Suceso> sucesos) {
    final c = _Cuenta();
    var enMarcha = false;
    var cual = '';
    for (final s in sucesos) {
      c.apunta(_trasSuceso(valor, s.fecha), _trasSuceso(indice, s.fecha), stopPct);
      final dias = hoy.difference(s.fecha).inDays;
      if (dias >= 0 && dias <= 30) {
        enMarcha = true;
        cual = s.nombre;
      }
    }
    resultados.add(c.resultado(clave, titulo,
        'del último cierre antes del suceso a $sesionesDeEscenario sesiones después',
        enMarcha: enMarcha, cual: cual));
  }

  void medible(String clave, String titulo, String comoSeMide, Serie? base,
      {required double umbral, bool enPuntos = false, bool caida = false}) {
    if (base == null || base.velas.length <= sesionesDeEscenario) return;
    final c = _Cuenta();
    for (final t in tramosDe(base, umbral: umbral, enPuntos: enPuntos, caida: caida)) {
      c.apunta(_enTramo(valor, t), _enTramo(indice, t), stopPct);
    }
    resultados.add(c.resultado(clave, titulo, comoSeMide,
        enMarcha: seEstaDando(base, umbral: umbral, enPuntos: enPuntos, caida: caida)));
  }

  conFecha('guerra', 'Guerra o ataque', sucesosDeGuerra);
  conFecha(
      'gobierno',
      mercado == Mercado.espana ? 'Cambio de gobierno en España' : 'Cambio de presidente en EE. UU.',
      cambiosDeGobierno[mercado] ?? const []);
  medible('petroleo', 'Subida fuerte del petróleo',
      'tramos de $sesionesDeEscenario sesiones en los que el Brent sube un 15 % o más', petroleo,
      umbral: 15);
  medible('bolsa', 'Caída fuerte de la bolsa',
      'tramos de $sesionesDeEscenario sesiones en los que el $nombreIndice cae un 10 % o más',
      indice,
      umbral: 10, caida: true);
  medible(
      'tipos',
      'Subida de los tipos de interés',
      'tramos de $sesionesDeEscenario sesiones en los que el tipo del bono de EE. UU. a 10 años '
          'sube medio punto o más',
      tipos,
      umbral: 0.5,
      enPuntos: true);
  return resultados;
}

/// El título con la primera letra en minúscula, para ponerlo dentro de una frase.
String _dentro(String titulo) => titulo[0].toLowerCase() + titulo.substring(1);

/// Un porcentaje con su signo («+2,5 %», «−0,3 %»); lo que redondea a cero va sin signo.
String _pct(double x, [int dec = 1]) {
  final cifra = x.abs().toStringAsFixed(dec);
  final signo = double.parse(cifra) == 0 ? '' : (x > 0 ? '+' : '−');
  return '$signo${cifra.replaceAll('.', ',')} %';
}

/// Un escenario en una frase: «Guerra o ataque (6 casos): −1,5 % de media en 20
/// sesiones (el IBEX 35 −1,4 %); subió en 3; con este stop habría saltado en 5.»
String fraseDeEscenario(ResultadoEscenario r, String nombreIndice) {
  if (r.casos == 0) {
    return '${r.titulo}: sin casos desde que cotiza.'
        '${r.enMarcha ? ' Se está dando ahora${r.cual.isEmpty ? '' : ' (${r.cual})'}.' : ''}';
  }
  final casos = r.casos == 1 ? '1 caso' : '${r.casos} casos';
  return '${r.titulo} ($casos${r.pocosCasos ? ', pocos' : ''}): ${_pct(r.mediaPct)} de media en '
      '$sesionesDeEscenario sesiones (el $nombreIndice ${_pct(r.indicePct)}); subió en '
      '${r.subio}; con este stop habría saltado en ${r.tocoStop}.'
      '${r.enMarcha ? ' Se está dando ahora${r.cual.isEmpty ? '' : ' (${r.cual})'}.' : ''}';
}

/// Lo más importante del repaso en dos o tres frases (para el aviso de la orden): el
/// escenario que peor le ha sentado, el que mejor y los que se están dando ahora.
String resumenDeEscenarios(List<ResultadoEscenario> lista) {
  final conCasos = lista.where((r) => r.casos > 0).toList();
  if (conCasos.isEmpty) return '';
  ResultadoEscenario peor = conCasos.first, mejor = conCasos.first;
  for (final r in conCasos) {
    if (r.mediaPct < peor.mediaPct) peor = r;
    if (r.mediaPct > mejor.mediaPct) mejor = r;
  }
  String uno(ResultadoEscenario r) => '${_dentro(r.titulo)} (${_pct(r.mediaPct)} de media en '
      '${r.casos == 1 ? '1 caso' : '${r.casos} casos'}; el stop habría saltado en ${r.tocoStop})';
  final partes = <String>[
    'Lo que peor le ha sentado: ${uno(peor)}.',
    if (mejor.clave != peor.clave) 'Lo que mejor: ${uno(mejor)}.',
  ];
  final ahora = lista.where((r) => r.enMarcha).toList();
  if (ahora.isNotEmpty) {
    partes.add('Se está dando ahora: '
        '${[for (final r in ahora) '${_dentro(r.titulo)}${r.cual.isEmpty ? '' : ' (${r.cual})'}'].join(' y ')}.');
  }
  return partes.join(' ');
}
