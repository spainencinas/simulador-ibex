import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'comun.dart';

/// Gráfico de cotización con medias móviles y líneas de stop y objetivo.
class GraficoPrecio extends StatelessWidget {
  final List<double> cierres;
  final List<double?> mm14, mm200;
  final double? stop, objetivo, entrada;

  const GraficoPrecio({
    super.key,
    required this.cierres,
    required this.mm14,
    required this.mm200,
    this.stop,
    this.objetivo,
    this.entrada,
  });

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(
          height: 220,
          width: double.infinity,
          child: CustomPaint(
              painter: _Pintor(cierres, mm14, mm200, stop, objetivo, entrada)),
        ),
        const SizedBox(height: 6),
        const Wrap(spacing: 14, children: [
          _Leyenda(Colors.white, 'Precio'),
          _Leyenda(ambar, 'Media 14'),
          _Leyenda(Color(0xFF6FA8FF), 'Media 200'),
        ]),
      ]);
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

class _Pintor extends CustomPainter {
  final List<double> c;
  final List<double?> m14, m200;
  final double? stop, objetivo, entrada;
  _Pintor(this.c, this.m14, this.m200, this.stop, this.objetivo, this.entrada);

  @override
  void paint(Canvas canvas, Size size) {
    if (c.length < 2) return;
    final valores = <double>[
      ...c,
      ...m14.whereType<double>(),
      ...m200.whereType<double>(),
      if (stop != null) stop!,
      if (objetivo != null) objetivo!,
    ];
    var minV = valores.reduce(math.min);
    var maxV = valores.reduce(math.max);
    final margen = (maxV - minV) * 0.05;
    minV -= margen;
    maxV += margen;
    const izq = 0.0, der = 46.0;
    final ancho = size.width - der - izq;

    double x(int i) => izq + ancho * i / (c.length - 1);
    double y(double v) => size.height - (v - minV) / (maxV - minV) * size.height;

    // Rejilla y escala
    final rejilla = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;
    const estilo = TextStyle(color: gris, fontSize: 10);
    for (var k = 0; k <= 4; k++) {
      final v = minV + (maxV - minV) * k / 4;
      canvas.drawLine(Offset(izq, y(v)), Offset(izq + ancho, y(v)), rejilla);
      final tp = TextPainter(
          text: TextSpan(text: numero(v, v < 100 ? 2 : 0), style: estilo),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, Offset(size.width - der + 4, y(v) - 6));
    }

    void linea(List<double?> serie, Color color, double grosor) {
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

    void horizontal(double? v, Color color) {
      if (v == null) return;
      final pintura = Paint()
        ..color = color
        ..strokeWidth = 1.2;
      for (double xx = izq; xx < izq + ancho; xx += 8) {
        canvas.drawLine(Offset(xx, y(v)), Offset(math.min(xx + 4, izq + ancho), y(v)), pintura);
      }
    }

    horizontal(stop, rojo);
    horizontal(objetivo, verde);
    horizontal(entrada, gris);
    linea(m200, const Color(0xFF6FA8FF), 1.5);
    linea(m14, ambar, 1.2);
    linea(c, Colors.white, 1.6);
  }

  @override
  bool shouldRepaint(covariant _Pintor old) => old.c != c || old.stop != stop;
}
