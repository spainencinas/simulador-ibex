import 'package:flutter/material.dart';

export '../simulador/motor.dart' show numero, euros, fmtPrecio, pct, fmtFecha;

// Colores sobre fondo claro: se leen bien encima de blanco
const verde = Color(0xFF0E9567);
const rojo = Color(0xFFD64545);
const ambar = Color(0xFFC98A00);
const gris = Color(0xFF6B7873);

/// Texto y trazos principales, fondo de la app y borde fino de las tarjetas.
const tinta = Color(0xFF16211D);
const fondoApp = Color(0xFFF4F7F5);
const linea = Color(0xFFE1E8E4);

Color colorDe(num x) => x > 0 ? verde : (x < 0 ? rojo : gris);
String signo(num x) => x > 0 ? '+' : '';

/// El mismo texto sin que una cifra se separe de su unidad al cambiar de línea
/// («+0,63 %», «37,33 €»): cambia ese espacio por uno que no se parte.
String sinPartir(String texto) => texto
    .replaceAll(' €', '\u00A0€')
    .replaceAll(' %', '\u00A0%')
    .replaceAll(r' $', '\u00A0\$');

class Seccion extends StatelessWidget {
  final String titulo;
  final Widget? accion;
  const Seccion(this.titulo, {super.key, this.accion});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 12, 6),
        child: Row(children: [
          Expanded(
            child: Text(titulo.toUpperCase(),
                style: const TextStyle(
                    fontSize: 12, letterSpacing: 1.2, color: gris, fontWeight: FontWeight.w600)),
          ),
          if (accion != null) accion!,
        ]),
      );
}

class Dato extends StatelessWidget {
  final String etiqueta, valor;
  final Color? color;
  const Dato(this.etiqueta, this.valor, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: const TextStyle(fontSize: 11, color: gris)),
          const SizedBox(height: 2),
          Text(valor,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
        ],
      );
}

class Vacio extends StatelessWidget {
  final String texto;
  const Vacio(this.texto, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(texto, style: const TextStyle(color: gris)),
      );
}
