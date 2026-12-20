// El repaso de escenarios con datos de verdad: baja el índice, el petróleo, los tipos y
// unos cuantos valores, y saca lo que da el repaso de cada uno, para compararlo con la
// referencia de investigacion/escenarios/ref.py.
// Se lanza con "[investigacion] prueba=escenarios". En claro solo salen cifras medias.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escenarios.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('repaso de escenarios con datos reales', () async {
    final dir = Directory.systemTemp.createTempSync('escenarios');
    final al = Almacen(dir.path);
    final motor = Motor(al);
    const valores = {
      'REP.MC': 4.5,
      'IAG.MC': 5.0,
      'SAN.MC': 4.5,
      'ITX.MC': 4.0,
      'NVDA': 6.0,
      'AAPL': 4.0,
    };
    final errores = await motor.actualizarDatos(
        {simboloIndice, simboloIndiceEeuu, simboloPetroleo, simboloTipos, ...valores.keys},
        reintentarFallidos: true);
    print('Sin datos: $errores');
    expect(errores, isEmpty);
    for (final s in [simboloPetroleo, simboloTipos]) {
      final serie = al.leerSerieCompleta(s)!;
      print('${nombreDe(s)}: ${serie.velas.length} sesiones, de ${serie.velas.first.fecha.year} a '
          '${serie.velas.last.fecha.year}');
      expect(serie.velas.length, greaterThan(3000));
    }
    String f(double x, int ancho, int dec) =>
        '${x >= 0 ? '+' : ''}${x.toStringAsFixed(dec)}'.padLeft(ancho);
    for (final e in valores.entries) {
      final t0 = DateTime.now();
      final r = motor.repasoDe(e.key, e.value);
      print('${e.key} (stop −${e.value} %) · ${DateTime.now().difference(t0).inMilliseconds} ms');
      expect([for (final x in r) x.clave], ['guerra', 'gobierno', 'petroleo', 'bolsa', 'tipos']);
      for (final x in r) {
        print('   ${(x.clave + (x.enMarcha ? ' (en marcha)' : '')).padRight(22)} n '
            '${'${x.casos}'.padLeft(2)} · media ${f(x.mediaPct, 6, 2)} % · índice '
            '${f(x.indicePct, 6, 2)} % · sube ${'${x.subio}'.padLeft(2)} · peor '
            '${f(x.peorPct, 6, 1)} % · toca el stop ${'${x.tocoStop}'.padLeft(2)}');
      }
      print('   ${resumenDeEscenarios(r)}');
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}
