import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../analisis/estrategia.dart' show Riesgo;
import '../datos/serie.dart';
import '../simulador/modelos.dart';
import 'comun.dart';

/// Una subida del stop colocada en el gráfico: la sesión a cuyo cierre se subió
/// (posición en las velas dibujadas) y dónde quedó.
class PasoStop {
  final int i;
  final double stop;
  const PasoStop(this.i, this.stop);
}

/// Tramo de una serie que se dibuja: velas de [desde] a [hasta] (sin incluir esta).
class Ventana {
  final int desde, hasta;
  const Ventana(this.desde, this.hasta);
}

/// Posición de la primera vela con fecha igual o posterior a [fecha] (velas.length si
/// todas son anteriores).
int posicionDeFecha(List<Vela> velas, DateTime fecha) {
  var lo = 0, hi = velas.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (velas[mid].fecha.isBefore(fecha)) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

/// Qué tramo de la serie conviene dibujar para ver una operación: desde unas sesiones
/// antes de la compra hasta hoy (o hasta unas sesiones después de la venta). Devuelve
/// null si la operación es anterior a los datos que hay.
Ventana? ventanaDeOperacion(List<Vela> velas, DateTime entrada, {DateTime? salida}) {
  final n = velas.length;
  if (n < 2) return null;
  if (salida != null && salida.isBefore(velas.first.fecha)) return null;
  // (Con el tipo a la vista: una función genérica como operando de una resta entre
  // enteros se infiere como num.)
  final int iE = math.min(posicionDeFecha(velas, entrada), n - 1);
  final int iS = salida == null ? n - 1 : math.min(posicionDeFecha(velas, salida), n - 1);
  final int dura = math.max(0, iS - iE);
  final int despues = math.max(8, dura ~/ 2);
  final int fin = salida == null ? n - 1 : math.min(n - 1, iS + despues);
  final int antes = math.max(30, dura);
  int ini = math.max(0, iE - antes);
  if (fin - ini < 40) ini = math.max(0, fin - 40);
  return Ventana(ini, fin + 1);
}

/// Una operación para dibujarla sobre el gráfico: la compra, el stop inicial y cada
/// subida, el objetivo (la salida prevista) y, si ya se cerró, la venta.
class TrazoOperacion {
  /// Posición, en las velas dibujadas, de la sesión de la compra.
  final int iEntrada;
  final double entrada, stopInicial, objetivo;

  /// Subidas del stop, de la primera a la última.
  final List<PasoStop> pasos;

  /// Operación cerrada: sesión y precio de la venta, y si acabó ganando.
  final int? iSalida;
  final double? salida;
  final bool ganada;

  /// Operación abierta: sesión en la que vence el plazo (puede caer más allá de lo
  /// dibujado).
  final int? iPlazo;

  const TrazoOperacion({
    required this.iEntrada,
    required this.entrada,
    required this.stopInicial,
    required this.objetivo,
    this.pasos = const [],
    this.iSalida,
    this.salida,
    this.ganada = false,
    this.iPlazo,
  });

  bool get cerrada => iSalida != null;
  double get stopAhora => pasos.isEmpty ? stopInicial : pasos.last.stop;

  static List<PasoStop> _pasos(List<Vela> velas, List<CambioStop> cambios) =>
      [for (final x in cambios) PasoStop(posicionDeFecha(velas, x.fecha), x.stop)];

  /// Una operación abierta sobre las [velas] que se dibujan.
  static TrazoOperacion dePosicion(List<Vela> velas, Posicion p) {
    final iE = math.min(posicionDeFecha(velas, p.fechaEntrada), velas.length - 1);
    final plazo = p.maxSesiones ?? Riesgo.sesionesAnteriores;
    final revisada = p.ultimaRevisada;
    final int quedan = math.max(0, plazo - p.sesiones);
    return TrazoOperacion(
      iEntrada: iE,
      entrada: p.entrada,
      stopInicial: p.stopInicial,
      objetivo: p.objetivo,
      pasos: _pasos(velas, p.cambiosStop),
      // La sesión de la compra cuenta como la primera. Si ya cumplió el plazo y sigue
      // porque va ganando, no hay fecha que dibujar
      iPlazo: p.objetivoMovil && p.pasadaDePlazo
          ? null
          : (revisada == null ? iE + plazo - 1 : posicionDeFecha(velas, revisada) + quedan),
    );
  }

  /// Una operación cerrada sobre las [velas] que se dibujan.
  static TrazoOperacion deOperacion(List<Vela> velas, Operacion o) {
    final ultimo = velas.length - 1;
    final iE = math.min(posicionDeFecha(velas, o.fechaEntrada), ultimo);
    var pasos = _pasos(velas, o.cambiosStop);
    final alVender = o.stopAlVender;
    if (pasos.isEmpty && alVender != null && o.stopSubido == true) {
      // Versiones anteriores: se sabe dónde acabó el stop, no cuándo se subió
      pasos = [PasoStop(math.min(posicionDeFecha(velas, o.fechaSalida), ultimo) - 1, alVender)];
    }
    return TrazoOperacion(
      iEntrada: iE,
      entrada: o.entrada,
      stopInicial: o.stopInicial,
      objetivo: o.objetivo,
      pasos: pasos,
      iSalida: math.max(iE, math.min(posicionDeFecha(velas, o.fechaSalida), ultimo)),
      salida: o.salida,
      ganada: o.acierto,
    );
  }
}

/// Gráfico de cotización con medias móviles. Con una [operacion] dibuja las velas de
/// cada sesión ([velas], las mismas sesiones que [cierres]) y, encima, la compra, el
/// stop con sus subidas, el objetivo y la venta.
class GraficoPrecio extends StatelessWidget {
  final List<double> cierres;
  final List<double?> mm14, mm200;
  final List<Vela>? velas;
  final TrazoOperacion? operacion;

  const GraficoPrecio({
    super.key,
    required this.cierres,
    required this.mm14,
    required this.mm200,
    this.velas,
    this.operacion,
  });

  @override
  Widget build(BuildContext context) {
    final conOperacion = operacion != null && velas != null && velas!.length == cierres.length;
    return Column(children: [
      SizedBox(
        height: conOperacion ? 260 : 220,
        width: double.infinity,
        child: CustomPaint(
            painter: _Pintor(cierres, mm14, mm200, conOperacion ? velas : null,
                conOperacion ? operacion : null, DefaultTextStyle.of(context).style.fontFamily)),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 14, children: [
        if (conOperacion) ...const [
          _Leyenda(verde, 'Sesión que sube'),
          _Leyenda(rojo, 'Sesión que baja'),
        ] else
          const _Leyenda(tinta, 'Precio'),
        const _Leyenda(ambar, 'Media 14'),
        const _Leyenda(_azul, 'Media 200'),
      ]),
    ]);
  }
}

class _Leyenda extends StatelessWidget {
  final Color color;
  final String texto;
  const _Leyenda(this.color, this.texto);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 3, color: color),
        const SizedBox(width: 4),
        Text(texto, style: const TextStyle(fontSize: 11, color: gris)),
      ]);
}

/// Etiqueta de un nivel (entrada, stop, objetivo...) en el margen derecho.
class _Etiqueta {
  final String texto;
  final Color color;
  final double nivel; // altura de su línea
  final bool hueca; // solo el borde: un nivel que ya no está en vigor
  double y; // dónde se pinta (se separa de las demás)
  _Etiqueta(this.texto, this.color, this.nivel, {this.hueca = false}) : y = nivel;
}

// Lo que va escrito dentro de una etiqueta de color, y el hueco bajo los puntos
const _fondo = Colors.white;
const _azul = Color(0xFF2F6FDB);

class _Pintor extends CustomPainter {
  final List<double> c;
  final List<double?> m14, m200;
  final List<Vela>? velas;
  final TrazoOperacion? op;

  /// Tipo de letra de la app (el dibujo no lo hereda solo).
  final String? familia;
  _Pintor(this.c, this.m14, this.m200, this.velas, this.op, this.familia);

  @override
  void paint(Canvas canvas, Size size) {
    if (c.length < 2) return;
    final op = this.op;
    final velas = this.velas;
    if (op != null && velas != null) {
      _pintarOperacion(canvas, size, velas, op);
    } else {
      _pintarLinea(canvas, size);
    }
  }

  void _escala(Canvas canvas, Size size, double ancho, double minV, double maxV,
      double Function(double) y, List<_Etiqueta> etiquetas) {
    final rejilla = Paint()
      ..color = const Color(0x1F16211D)
      ..strokeWidth = 1;
    final estilo = TextStyle(color: gris, fontSize: 10, fontFamily: familia);
    for (var k = 0; k <= 4; k++) {
      final v = minV + (maxV - minV) * k / 4;
      canvas.drawLine(Offset(0, y(v)), Offset(ancho, y(v)), rejilla);
      // Dónde va la cifra (sin salirse por arriba ni por abajo). Si una etiqueta cae
      // encima, manda la etiqueta
      final arriba = math.max(0.0, math.min(y(v) - 6, size.height - 12));
      if (etiquetas.any((e) => (e.y - (arriba + 6)).abs() < 15)) continue;
      final tp = TextPainter(
          text: TextSpan(text: numero(v, v < 100 ? 2 : 0), style: estilo),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, Offset(ancho + 4, arriba));
    }
  }

  void _curva(Canvas canvas, List<double?> serie, Color color, double grosor,
      double Function(int) x, double Function(double) y) {
    final p = Path();
    var empezado = false;
    for (var i = 0; i < serie.length; i++) {
      final v = serie[i];
      if (v == null) continue;
      if (!empezado) {
        p.moveTo(x(i), y(v));
        empezado = true;
      } else {
        p.lineTo(x(i), y(v));
      }
    }
    canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = grosor);
  }

  // -------------------------------------------------------------------------
  // Sin operación: la línea de cierres con sus medias
  // -------------------------------------------------------------------------
  void _pintarLinea(Canvas canvas, Size size) {
    final valores = <double>[
      ...c,
      ...m14.whereType<double>(),
      ...m200.whereType<double>(),
    ];
    var minV = valores.reduce(math.min);
    var maxV = valores.reduce(math.max);
    if (maxV - minV < 1e-9) {
      maxV += 1;
      minV -= 1;
    }
    final margen = (maxV - minV) * 0.05;
    minV -= margen;
    maxV += margen;
    const der = 46.0;
    final ancho = size.width - der;

    double x(int i) => ancho * i / (c.length - 1);
    double y(double v) => size.height - (v - minV) / (maxV - minV) * size.height;

    _escala(canvas, size, ancho, minV, maxV, y, const []);
    _curva(canvas, m200, _azul, 1.5, x, y);
    _curva(canvas, m14, ambar, 1.2, x, y);
    _curva(canvas, c, tinta, 1.6, x, y);
  }

  // -------------------------------------------------------------------------
  // Con operación: velas, zonas de riesgo y de beneficio, stop escalonado, etiquetas
  // -------------------------------------------------------------------------
  void _pintarOperacion(Canvas canvas, Size size, List<Vela> velas, TrazoOperacion op) {
    final n = velas.length;
    const der = 84.0; // margen de las etiquetas («Objetivo 16,40»)
    final ancho = size.width - der;
    // En una operación abierta se dejan unas sesiones en blanco a la derecha, para ver
    // por dónde siguen el stop y el objetivo (más, si acaba de empezar: aún no hay otra
    // cosa que ver)
    final int lleva = math.max(0, n - 1 - op.iEntrada);
    final int alEmpezar = 14 - lleva;
    final int proporcion = (n * 0.12).round();
    final int futuro = op.cerrada ? 0 : math.max(6, math.max(alEmpezar, proporcion));
    final huecos = n + futuro;
    final w = ancho / huecos;

    // Escala: las velas y los niveles de la operación (las medias no mandan)
    final valores = <double>[op.entrada, op.stopInicial, op.objetivo, op.stopAhora];
    final salida = op.salida;
    if (salida != null) valores.add(salida);
    for (final v in velas) {
      final sana = v.minimo > 0 && v.maximo >= v.minimo;
      valores.add(sana ? v.maximo : v.cierre);
      valores.add(sana ? v.minimo : v.cierre);
    }
    var minV = valores.reduce(math.min);
    var maxV = valores.reduce(math.max);
    if (maxV - minV < 1e-9) {
      maxV += 1;
      minV -= 1;
    }
    final margen = (maxV - minV) * 0.06;
    minV -= margen;
    maxV += margen;

    double xc(num i) => w * (i + 0.5); // centro de la sesión i
    double y(double v) => size.height - (v - minV) / (maxV - minV) * size.height;

    final iE = math.max(0, math.min(op.iEntrada, n - 1));
    final salidaEn = op.iSalida;
    final int? iS = salidaEn == null ? null : math.max(iE, math.min(salidaEn, n - 1));
    final xIni = xc(iE);
    final xFin = iS == null ? ancho : xc(iS);

    // Tramos del stop: [desde x, hasta x, nivel]
    final tramosX = <double>[xIni];
    final tramosNivel = <double>[op.stopInicial];
    for (final p in op.pasos) {
      // Se sube al cierre de su sesión: vale desde la siguiente
      final x = math.max(xIni, math.min(w * (p.i + 1), xFin));
      if (p.stop <= tramosNivel.last) continue;
      if (x <= tramosX.last + 0.01) {
        tramosNivel[tramosNivel.length - 1] = p.stop;
      } else {
        tramosX.add(x);
        tramosNivel.add(p.stop);
      }
    }
    final stopFinal = tramosNivel.last;
    final stopSubido = stopFinal > op.stopInicial + 1e-9;

    // Etiquetas del margen (antes que la escala, que les cede el sitio)
    String precio(double v) => numero(v, v < 10 ? 3 : (v < 1000 ? 2 : 0));
    final etiquetas = <_Etiqueta>[
      _Etiqueta('Objetivo ${precio(op.objetivo)}', verde, y(op.objetivo)),
      _Etiqueta('Entrada ${precio(op.entrada)}', gris, y(op.entrada)),
      _Etiqueta('Stop ${precio(stopFinal)}', rojo, y(stopFinal)),
      if (salida != null)
        _Etiqueta('Salida ${precio(salida)}', tinta, y(salida)),
      if (stopSubido)
        _Etiqueta('Inicial ${precio(op.stopInicial)}', rojo, y(op.stopInicial), hueca: true),
    ];
    _separar(etiquetas, size.height);
    _escala(canvas, size, ancho, minV, maxV, y, etiquetas);

    // Zonas: lo que puede ganar (de la compra al objetivo), lo que arriesga (de la
    // compra al stop) y lo que ya tiene asegurado (cuando el stop pasa de la compra)
    if (xFin > xIni) {
      canvas.drawRect(Rect.fromLTRB(xIni, y(op.objetivo), xFin, y(op.entrada)),
          Paint()..color = verde.withOpacity(0.07));
      for (var k = 0; k < tramosX.length; k++) {
        final x0 = tramosX[k], x1 = k + 1 < tramosX.length ? tramosX[k + 1] : xFin;
        final nivel = tramosNivel[k];
        if (x1 <= x0) continue;
        if (nivel < op.entrada) {
          canvas.drawRect(Rect.fromLTRB(x0, y(op.entrada), x1, y(nivel)),
              Paint()..color = rojo.withOpacity(0.13));
        } else if (nivel > op.entrada) {
          canvas.drawRect(Rect.fromLTRB(x0, y(nivel), x1, y(op.entrada)),
              Paint()..color = verde.withOpacity(0.20));
        }
      }
    }

    // Sesión de la compra, de la venta y fin del plazo
    final guia = Paint()
      ..color = const Color(0x4016211D)
      ..strokeWidth = 1;
    void vertical(double x, {bool puntos = false}) {
      if (!puntos) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), guia);
        return;
      }
      for (double yy = 0; yy < size.height; yy += 6) {
        canvas.drawLine(Offset(x, yy), Offset(x, math.min(yy + 2, size.height)), guia);
      }
    }

    vertical(xIni);
    if (iS != null) vertical(xFin);
    final iPlazo = op.iPlazo;
    if (iPlazo != null && iPlazo > iE && iPlazo < huecos) {
      vertical(xc(iPlazo), puntos: true);
      final tp = TextPainter(
          text: TextSpan(
              text: 'plazo', style: TextStyle(color: gris, fontSize: 9, fontFamily: familia)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, Offset(math.min(xc(iPlazo) + 3, ancho - tp.width), 1));
    }

    // Medias (recortadas a la zona del gráfico: no mandan en la escala)
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, ancho, size.height));
    _curva(canvas, m200, _azul.withOpacity(0.8), 1.3, (i) => xc(i), y);
    _curva(canvas, m14, ambar.withOpacity(0.8), 1.1, (i) => xc(i), y);
    canvas.restore();

    // Velas: fuera de la operación, más apagadas
    final cuerpo = math.max(1.0, math.min(w * 0.64, 9.0));
    for (var i = 0; i < n; i++) {
      final v = velas[i];
      final dentro = i >= iE && (iS == null || i <= iS);
      final sube = v.cierre >= v.apertura;
      final color = (sube ? verde : rojo).withOpacity(dentro ? 1.0 : 0.45);
      final sana = v.minimo > 0 && v.maximo >= v.minimo && v.apertura > 0;
      final arriba = sana ? v.maximo : v.cierre, abajo = sana ? v.minimo : v.cierre;
      final abre = sana ? v.apertura : v.cierre;
      final x = xc(i);
      canvas.drawLine(
          Offset(x, y(arriba)),
          Offset(x, y(abajo)),
          Paint()
            ..color = color
            ..strokeWidth = 1);
      final y0 = y(math.max(abre, v.cierre)), y1 = y(math.min(abre, v.cierre));
      canvas.drawRect(
          Rect.fromLTRB(x - cuerpo / 2, y0, x + cuerpo / 2, math.max(y1, y0 + 1)),
          Paint()..color = color);
    }

    // Líneas de la operación
    void rayas(double nivel, Color color, double x0, double x1, {double raya = 4, double hueco = 4}) {
      final pintura = Paint()
        ..color = color
        ..strokeWidth = 1.2;
      for (double xx = x0; xx < x1; xx += raya + hueco) {
        canvas.drawLine(Offset(xx, y(nivel)), Offset(math.min(xx + raya, x1), y(nivel)), pintura);
      }
    }

    rayas(op.objetivo, verde, xIni, xFin);
    rayas(op.entrada, const Color(0xB316211D), xIni, xFin);
    // Stop inicial: si se ha subido, queda apuntado dónde estaba
    if (stopSubido) {
      rayas(op.stopInicial, rojo.withOpacity(0.55), xIni, xFin, raya: 2, hueco: 4);
    }
    // Tras la venta, los niveles siguen muy tenues: se ve qué habría pasado
    if (iS != null && xFin < ancho) {
      rayas(op.objetivo, verde.withOpacity(0.35), xFin, ancho, raya: 2, hueco: 5);
      rayas(op.entrada, const Color(0x4D16211D), xFin, ancho, raya: 2, hueco: 5);
      rayas(stopFinal, rojo.withOpacity(0.35), xFin, ancho, raya: 2, hueco: 5);
    }
    // Stop: una escalera que solo sube
    final escalera = Path()..moveTo(tramosX.first, y(tramosNivel.first));
    for (var k = 0; k < tramosX.length; k++) {
      final x1 = k + 1 < tramosX.length ? tramosX[k + 1] : xFin;
      escalera.lineTo(x1, y(tramosNivel[k]));
      if (k + 1 < tramosX.length) escalera.lineTo(x1, y(tramosNivel[k + 1]));
    }
    canvas.drawPath(
        escalera,
        Paint()
          ..color = rojo
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeJoin = StrokeJoin.round);

    // Compra y venta
    void punto(double x, double nivel, Color color) {
      canvas.drawCircle(Offset(x, y(nivel)), 5.5, Paint()..color = _fondo);
      canvas.drawCircle(Offset(x, y(nivel)), 4, Paint()..color = color);
    }

    punto(xIni, op.entrada, tinta);
    if (iS != null && salida != null) punto(xFin, salida, op.ganada ? verde : rojo);

    // Etiquetas
    for (final e in etiquetas) {
      final tp = TextPainter(
          text: TextSpan(
              text: e.texto,
              style: TextStyle(
                  color: e.hueca ? e.color : _fondo,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  fontFamily: familia)),
          textDirection: TextDirection.ltr,
          maxLines: 1)
        ..layout(maxWidth: der - 8);
      final caja = RRect.fromRectAndRadius(
          Rect.fromLTWH(ancho + 2, e.y - 8, tp.width + 8, 16), const Radius.circular(4));
      if (e.hueca) {
        canvas.drawRRect(caja, Paint()..color = _fondo);
        canvas.drawRRect(
            caja.deflate(0.5),
            Paint()
              ..color = e.color.withOpacity(0.7)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1);
      } else {
        canvas.drawRRect(caja, Paint()..color = e.color);
      }
      tp.paint(canvas, Offset(ancho + 6, e.y - tp.height / 2));
    }
  }

  /// Separa las etiquetas que caerían una encima de otra, sin sacarlas del gráfico.
  static void _separar(List<_Etiqueta> etiquetas, double alto) {
    const paso = 17.0;
    final l = [...etiquetas]..sort((a, b) => a.nivel.compareTo(b.nivel));
    for (final e in l) {
      e.y = math.max(8.0, math.min(e.nivel, alto - 8));
    }
    for (var k = 1; k < l.length; k++) {
      if (l[k].y < l[k - 1].y + paso) l[k].y = l[k - 1].y + paso;
    }
    // Si la última se sale por abajo, se sube todo lo necesario
    if (l.isNotEmpty && l.last.y > alto - 8) {
      l.last.y = math.max(8.0, alto - 8);
      for (var k = l.length - 2; k >= 0; k--) {
        if (l[k].y > l[k + 1].y - paso) l[k].y = l[k + 1].y - paso;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Pintor old) =>
      old.c != c || old.op != op || old.velas != velas || old.m14 != m14 || old.m200 != m200;
}
