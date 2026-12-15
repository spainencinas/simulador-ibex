// El radar de movimientos fuertes con un mercado inventado: unos valores muy
// movidos y otros muy tranquilos. Tiene que aprender a distinguirlos.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/prediccion.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/horario.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';

Serie inventada(String simbolo, int n, double volatilidad, int semilla) {
  final rng = math.Random(semilla);
  double normal() {
    final u = rng.nextDouble() + 1e-12, v = rng.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
  }

  final fechas = <DateTime>[];
  var d = DateTime(2026, 12, 11);
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final velas = <Vela>[];
  var c = 10.0;
  for (final f in fechas.reversed) {
    final a = c;
    c = math.max(1.0, c * (1 + normal() * volatilidad));
    velas.add(Vela(f, a, math.max(a, c) * (1 + volatilidad * 0.3), math.min(a, c) * (1 - volatilidad * 0.3),
        c, 500000));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  test('aprende a señalar los valores que más se mueven y lleva la cuenta de sus aciertos', () {
    final dir = Directory.systemTemp.createTempSync('radar');
    final al = Almacen(dir.path);
    final simbolos = valoresDe(Mercado.espana).keys.take(24).toList();
    for (var k = 0; k < simbolos.length; k++) {
      // La mitad se mueve un 3 % al día de media y la otra mitad un 0,7 %
      al.guardarSerie(inventada(simbolos[k], 1500, k.isEven ? 0.03 : 0.007, 100 + k));
    }
    al.guardarSerie(inventada(simboloIndice, 1500, 0.01, 7));

    final modelo = entrenarRadar({'ruta': dir.path, 'mercado': 'espana'});
    expect(modelo['error'], isNull);
    expect(modelo['filas'] as int, greaterThan(20000));
    final val = modelo['validacion'] as Map<String, dynamic>;
    // En las 250 sesiones que no vio al entrenar distingue bien a unos de otros
    expect(val['aucSube'] as double, greaterThan(0.75));
    expect(val['top3Sube'] as double, greaterThan((val['baseSube'] as double) * 1.5));
    final patrones = (modelo['patrones'] as List).cast<Map<String, dynamic>>();
    expect(patrones, isNotEmpty);
    expect(patrones.any((p) => p['clase'] == 'constante'), isTrue);

    final pred = predecirRadar(
        mercado: Mercado.espana,
        modelo: modelo,
        leer: al.leerReciente,
        indice: al.leerReciente(simboloIndice))!;
    final lista = (pred['lista'] as List).cast<Map<String, dynamic>>();
    expect(lista.length, 24);
    // Los primeros del radar son de los movidos (índice par) y los últimos, de los tranquilos
    for (final f in lista.take(8)) {
      expect(simbolos.indexOf(f['simbolo'] as String).isEven, isTrue);
      expect(f['pSube'] as double, greaterThan(8));
    }
    for (final f in lista.skip(16)) {
      expect(simbolos.indexOf(f['simbolo'] as String).isOdd, isTrue);
      expect(f['pSube'] as double, lessThan(2));
    }
    expect(pred['dia'], diaRadar(DateTime(2026, 12, 11)));

    // Sin sesión siguiente todavía no se puede comprobar
    final marcador = <String, dynamic>{};
    bool completa(DateTime f) => velaCompletaEn(Mercado.espana, f, DateTime(2026, 12, 15, 20));
    expect(
        comprobarRadar(prediccion: pred, leer: al.leerReciente, velaCompleta: completa, marcador: marcador),
        isNull);
    // Llega la sesión del lunes: el primero del radar sube un 5 % y el resto no se mueve
    for (final s in simbolos) {
      final x = al.leerReciente(s)!;
      final c = x.velas.last.cierre;
      final nuevo = s == lista.first['simbolo'] ? c * 1.05 : c;
      x.velas.add(Vela(DateTime(2026, 12, 14), c, math.max(c, nuevo), c, nuevo, 500000));
      al.guardarReciente(x);
    }
    final filas =
        comprobarRadar(prediccion: pred, leer: al.leerReciente, velaCompleta: completa, marcador: marcador)!;
    expect(filas.length, 24);
    expect(filas.first['resultado'] as double, closeTo(5.0, 1e-6));
    expect(marcador['sesiones'], 1);
    expect(marcador['topN'], 3);
    expect(marcador['topSube'], 1);
    expect(marcador['topCae'], 0);
    expect(marcador['subieron'], 1);
  });
}
