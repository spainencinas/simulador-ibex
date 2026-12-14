import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escaneo.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/analisis/indicadores.dart';
import 'package:simulador_ibex/analisis/patrones.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/aprendizaje.dart';
import 'package:simulador_ibex/simulador/modelos.dart';

/// Días laborables que terminan en [fin] (incluido).
List<DateTime> _laborables(DateTime fin, int n) {
  final dias = <DateTime>[];
  var d = fin;
  while (dias.length < n) {
    if (d.weekday <= 5) dias.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return dias.reversed.toList();
}

/// Serie que oscila entre 10,00 y 10,15 con volumen constante.
Serie _serieLateral(String simbolo, List<DateTime> dias, {double volumen = 100000}) {
  final velas = <Vela>[];
  for (var i = 0; i < dias.length; i++) {
    final cierre = i.isEven ? 10.0 : 10.15;
    final apertura = i.isEven ? 10.15 : 10.0;
    velas.add(Vela(dias[i], apertura, 10.17, 9.98, cierre, volumen));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  final viernes = DateTime(2026, 12, 11);
  final dias = _laborables(viernes, 260);

  test('detecta una envolvente alcista tras una caída', () {
    final s = _serieLateral('SAN.MC', dias);
    final n = s.velas.length;
    // Seis sesiones bajando y, al final, una vela alcista que envuelve a la anterior
    final cierres = [9.95, 9.85, 9.75, 9.65, 9.55, 9.45];
    for (var k = 0; k < 6; k++) {
      final c = cierres[k];
      s.velas[n - 7 + k] = Vela(dias[n - 7 + k], c + 0.08, c + 0.10, c - 0.02, c, 100000);
    }
    s.velas[n - 1] = Vela(dias[n - 1], 9.40, 9.72, 9.38, 9.70, 150000);
    final patrones = patronesEn(s, Indicadores.de(s), n - 1);
    expect(patrones.map((p) => p.clave), contains('envolvente_alcista'));
    final cond = condicionesEn(s, Indicadores.de(s), n - 1, liquidezMin: 20000);
    expect(cond, isNotNull);
    expect(cond!['vela_alcista'], isTrue);
    expect(cond.keys, containsAll(condicionesTecnicas));
  });

  test('el escáner analiza una subida fuerte y saca conclusiones', () {
    final s = _serieLateral('SAN.MC', dias);
    final n = s.velas.length;
    s.velas[n - 2] = Vela(dias[n - 2], 10.15, 10.17, 9.98, 10.0, 100000);
    // +5 % rompiendo el máximo de ayer con cuatro veces el volumen normal
    s.velas[n - 1] = Vela(dias[n - 1], 10.02, 10.55, 10.0, 10.5, 400000);
    final indice = Serie(simboloIndice,
        [for (final d in dias) Vela(d, 15000, 15050, 14950, 15000, 0)], []);
    // Viernes a las 21:00 en Madrid: sesión cerrada
    final r = escanearBolsa(
      mercado: Mercado.espana,
      simbolos: ['SAN.MC'],
      leer: (_) => s,
      indice: indice,
      liquidezMin: 20000,
      ocupados: {},
      ahora: DateTime.utc(2026, 12, 11, 20, 0),
    );
    expect(r['enCurso'], isFalse);
    expect(r['analizados'], 1);
    expect(r['suben'], 1);
    final fuertes = r['fuertes'] as List;
    expect(fuertes, hasLength(1));
    final f = fuertes.first as Map<String, dynamic>;
    expect((f['var'] as double), closeTo(5.0, 0.01));
    expect(f['senal'], isTrue, reason: '${f['motivos']}');
    expect(f['analisis'], contains('Sube un 5,0 %'));
    expect(f['conclusion'], isNotEmpty);
    expect(r['conclusion'], contains('Señales de compra por impulso: Banco Santander'));
    // Se puede guardar como JSON
    expect(jsonDecode(jsonEncode(r))['fuertes'], hasLength(1));

    // Con poca liquidez no se compra, y se explica por qué
    final r2 = escanearBolsa(
      mercado: Mercado.espana,
      simbolos: ['SAN.MC'],
      leer: (_) => s,
      indice: indice,
      liquidezMin: 5000000,
      ocupados: {},
      ahora: DateTime.utc(2026, 12, 11, 20, 0),
    );
    final f2 = (r2['fuertes'] as List).first as Map<String, dynamic>;
    expect(f2['senal'], isFalse);
    expect((f2['motivos'] as List).join(' '), contains('se negocia poco'));
  });

  test('la liquidez mínima se adapta al importe de cada operación', () {
    expect(liquidezMinimaPara(2000), 20000);
    expect(liquidezMinimaPara(500), 15000);
    expect(liquidezMinimaPara(10000), 100000);
  });

  test('el diario de aprendizaje se guarda con la cartera', () {
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000);
    final antes = Map<String, double>.of(c.pesos);
    c.pesos['rsi_sano'] = (c.pesos['rsi_sano'] ?? 0) + 0.2;
    final cambios = Aprendizaje.cambiosDePesos(antes, c.pesos);
    expect(cambios, hasLength(1));
    expect(cambios.first, 'Doy más peso a «RSI sano» (1,00 → 1,20)');
    expect(Aprendizaje.cambiosDePesos({'bajo_mm200': -3.0}, {'bajo_mm200': -2.5}).first,
        'Penalizo menos «Bajo media 200» (−3,00 → −2,50)');
    c.anotar('entrenamiento', 'Entrenamiento automático diario', cambios.join('. '));
    c.ultimoEntrenamiento = DateTime(2026, 12, 14, 22, 30);
    final copia =
        Cartera.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(copia.diario, hasLength(1));
    expect(copia.diario.first['t'], 'Entrenamiento automático diario');
    expect(copia.ultimoEntrenamiento, DateTime(2026, 12, 14, 22, 30));
    expect(copia.pesos['vela_alcista'], pesosIniciales['vela_alcista']);
    expect(copia.rupturasProbadasEn(false), isFalse);
    expect(copia.rupturasProbadasEn(true), isFalse);
  });
}
