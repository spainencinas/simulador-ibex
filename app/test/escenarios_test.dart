// Repaso de escenarios antes de comprar: qué hizo un valor otras veces que hubo una
// guerra, un cambio de gobierno, una subida fuerte del petróleo, una caída fuerte de la
// bolsa o una subida de tipos, y en cuántas habría saltado el stop de la operación.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escenarios.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/escenarios.dart';

/// Los días de bolsa (de lunes a viernes) desde [desde] hasta [hasta], los dos incluidos.
List<DateTime> sesiones(DateTime desde, DateTime hasta) {
  final dias = <DateTime>[];
  for (var d = desde; !d.isAfter(hasta); d = DateTime(d.year, d.month, d.day + 1)) {
    if (d.weekday <= 5) dias.add(d);
  }
  return dias;
}

/// Una serie con el cierre que diga [cierre] para cada sesión (el mínimo, un 1 % por
/// debajo, salvo los que se indiquen en [minimos]).
Serie serie(String simbolo, List<DateTime> dias, double Function(int i, DateTime d) cierre,
    {Map<DateTime, double> minimos = const {}}) {
  final velas = <Vela>[];
  for (var i = 0; i < dias.length; i++) {
    final c = cierre(i, dias[i]);
    velas.add(Vela(dias[i], c, c * 1.01, minimos[dias[i]] ?? c * 0.99, c, 100000));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  group('tramos medibles', () {
    final dias = sesiones(DateTime(2024, 1, 1), DateTime(2024, 4, 5)); // 70 sesiones
    test('un salto del 20 % da un tramo de 20 sesiones, y solo uno', () {
      final s = serie('BZ=F', dias, (i, _) => i < 30 ? 100.0 : 120.0);
      final tramos = tramosDe(s, umbral: 15);
      expect(tramos, hasLength(1));
      expect(tramos.single.inicio, dias[10]);
      expect(tramos.single.fin, dias[30]);
      // Al final de la serie ya no se está dando
      expect(seEstaDando(s, umbral: 15), isFalse);
      // Cinco sesiones después del salto, sí
      final corta = serie('BZ=F', dias.sublist(0, 36), (i, _) => i < 30 ? 100.0 : 120.0);
      expect(seEstaDando(corta, umbral: 15), isTrue);
    });

    test('caídas y subidas en puntos', () {
      final cae = serie('^IBEX', dias, (i, _) => i < 30 ? 1000.0 : 880.0);
      expect(tramosDe(cae, umbral: 10, caida: true), hasLength(1));
      expect(tramosDe(cae, umbral: 10), isEmpty);
      final tipos = serie('^TNX', dias, (i, _) => i < 30 ? 4.0 : 4.6);
      expect(tramosDe(tipos, umbral: 0.5, enPuntos: true), hasLength(1));
      expect(tramosDe(tipos, umbral: 0.7, enPuntos: true), isEmpty);
    });
  });

  group('el repaso de un valor', () {
    // Primer semestre de 2022: solo cae dentro la invasión de Ucrania (24 de febrero)
    final dias = sesiones(DateTime(2022, 1, 3), DateTime(2022, 6, 30));
    final antes = dias.lastIndexWhere((d) => d.isBefore(DateTime(2022, 2, 24)));
    final valor = serie('SAN.MC', dias, (i, _) {
      if (i <= antes) return 100.0;
      return i == antes + 20 ? 97.0 : 95.0;
    }, minimos: {DateTime(2022, 2, 24): 90.0});
    final indice = serie('^IBEX', dias, (_, __) => 1000.0);

    test('un suceso con fecha: del cierre anterior a 20 sesiones después', () {
      final r = repasarEscenarios(
          valor: valor, indice: indice, stopPct: 5, ahora: DateTime(2022, 6, 30));
      expect([for (final x in r) x.clave], ['guerra', 'gobierno', 'bolsa']);
      final guerra = r.first;
      expect(guerra.casos, 1);
      expect(guerra.mediaPct, closeTo(-3.0, 1e-9));
      expect(guerra.indicePct, closeTo(0.0, 1e-9));
      expect(guerra.subio, 0);
      expect(guerra.peorPct, closeTo(-3.0, 1e-9));
      expect(guerra.tocoStop, 1); // bajó hasta un 10 % por debajo: un stop al 5 % salta
      expect(guerra.enMarcha, isFalse);
      expect(guerra.pocosCasos, isTrue);
      expect(fraseDeEscenario(guerra, 'IBEX 35'),
          'Guerra o ataque (1 caso, pocos): −3,0 % de media en 20 sesiones (el IBEX 35 +0,0 %); '
          'subió en 0; con este stop habría saltado en 1.');
      // Con un stop más lejos que la caída, no salta
      final lejos = repasarEscenarios(
          valor: valor, indice: indice, stopPct: 12, ahora: DateTime(2022, 6, 30));
      expect(lejos.first.tocoStop, 0);
      // Sin casos con datos (el valor no cotizaba en ningún cambio de gobierno)
      expect(r[1].casos, 0);
      expect(r[1].titulo, 'Cambio de gobierno en España');
      expect(fraseDeEscenario(r[1], 'IBEX 35'),
          'Cambio de gobierno en España: sin casos desde que cotiza.');
      // La bolsa no cayó: ningún tramo
      expect(r[2].casos, 0);
      expect(resumenDeEscenarios(r),
          'Lo que peor le ha sentado: guerra o ataque (−3,0 % de media en 1 caso; el stop '
          'habría saltado en 1).');
    });

    test('si el suceso es de hace menos de un mes, dice que se está dando', () {
      final r = repasarEscenarios(
          valor: valor, indice: indice, stopPct: 5, ahora: DateTime(2022, 3, 10));
      expect(r.first.enMarcha, isTrue);
      expect(r.first.cual, 'invasión de Ucrania');
      expect(fraseDeEscenario(r.first, 'IBEX 35'),
          endsWith('Se está dando ahora (invasión de Ucrania).'));
      expect(resumenDeEscenarios(r),
          endsWith('Se está dando ahora: guerra o ataque (invasión de Ucrania).'));
    });

    test('un escenario medible: lo que hizo el valor mientras subía el petróleo', () {
      // El petróleo sube un 20 % entre la sesión 40 y la 60; el valor, un 10 %; el
      // índice, un 2 %
      double escalon(int i, double antes, double despues) => i < 60 ? antes : despues;
      final v = serie('REP.MC', dias, (i, _) => escalon(i, 10.0, 11.0));
      final ind = serie('^IBEX', dias, (i, _) => escalon(i, 1000.0, 1020.0));
      final petroleo = serie('BZ=F', dias, (i, _) => escalon(i, 80.0, 96.0));
      final tipos = serie('^TNX', dias, (_, __) => 2.0);
      final r = repasarEscenarios(
          valor: v,
          indice: ind,
          petroleo: petroleo,
          tipos: tipos,
          stopPct: 4,
          ahora: DateTime(2022, 6, 30));
      expect([for (final x in r) x.clave], ['guerra', 'gobierno', 'petroleo', 'bolsa', 'tipos']);
      final p = r[2];
      expect(p.titulo, 'Subida fuerte del petróleo');
      expect(p.casos, 1);
      expect(p.mediaPct, closeTo(10.0, 1e-9));
      expect(p.indicePct, closeTo(2.0, 1e-9));
      expect(p.subio, 1);
      expect(p.tocoStop, 0);
      expect(p.enMarcha, isFalse);
      expect(r[4].casos, 0); // los tipos no se movieron
      final resumen = resumenDeEscenarios(r);
      expect(resumen, contains('Lo que mejor: subida fuerte del petróleo (+10,0 % de media en 1 caso'));
    });

    test('se guarda con la orden de compra', () {
      final r = repasarEscenarios(
          valor: valor, indice: indice, stopPct: 5, ahora: DateTime(2022, 3, 10));
      final o = Orden(
        simbolo: 'SAN.MC',
        empresa: 'Banco Santander',
        fechaSenal: DateTime(2022, 3, 9),
        validaDesde: DateTime(2022, 3, 10),
        atr: 0.15,
        puntuacion: 6,
        precioReferencia: 10.05,
        entrada: 10.0,
        stop: 9.7,
        objetivo: 11.2,
        condiciones: const {},
        motivos: const [],
        escenarios: r,
      );
      final vuelta = Orden.fromJson(o.toJson());
      expect(vuelta.escenarios, hasLength(3));
      expect(vuelta.escenarios.first.clave, 'guerra');
      expect(vuelta.escenarios.first.mediaPct, closeTo(-3.0, 1e-9));
      expect(vuelta.escenarios.first.enMarcha, isTrue);
      expect(vuelta.escenarios.first.cual, 'invasión de Ucrania');
      expect(vuelta.escenarios.first.comoSeMide, contains('20 sesiones después'));
      // Las órdenes de versiones anteriores no lo traen
      expect(Orden.fromJson(o.toJson()..remove('escenarios')).escenarios, isEmpty);
    });

    test('el motor lo hace con lo que tiene guardado, y sin histórico no falla', () {
      final al = Almacen(Directory.systemTemp.createTempSync('escenarios').path);
      final motor = Motor(al);
      expect(motor.repasoDe('SAN.MC', 5), isEmpty);
      al.guardarSerie(valor);
      al.guardarSerie(indice);
      final r = motor.repasoDe('SAN.MC', 5, ahora: DateTime(2022, 6, 30));
      // Sin petróleo ni tipos descargados, esos dos escenarios no salen
      expect([for (final x in r) x.clave], ['guerra', 'gobierno', 'bolsa']);
      expect(r.first.mediaPct, closeTo(-3.0, 1e-9));
      expect(nombreDe(simboloPetroleo), 'Petróleo Brent');
    });
  });

  testWidgets('la tarjeta enseña cada escenario y la letra pequeña', (tester) async {
    tester.view.physicalSize = const Size(1600, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const lista = [
      ResultadoEscenario(
          clave: 'guerra',
          titulo: 'Guerra o ataque',
          comoSeMide: 'del último cierre antes del suceso a 20 sesiones después',
          casos: 6,
          mediaPct: -1.5,
          indicePct: -1.4,
          subio: 3,
          peorPct: -12.9,
          tocoStop: 5),
      ResultadoEscenario(
          clave: 'gobierno',
          titulo: 'Cambio de gobierno en España',
          comoSeMide: 'del último cierre antes del suceso a 20 sesiones después',
          casos: 3,
          mediaPct: 2.5,
          indicePct: 1.7,
          subio: 2,
          peorPct: -0.6,
          tocoStop: 2,
          enMarcha: true,
          cual: 'elecciones de 2026'),
    ];
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: TarjetaEscenarios(lista: lista, simbolo: 'SAN.MC', stopPct: 4.5)))));
    expect(find.text('Guerra o ataque'), findsOneWidget);
    expect(find.text('Subió en 3 de 6 · peor -12,90 % · el stop habría saltado en 5 de 6'),
        findsOneWidget);
    expect(find.text('Se está dando ahora'), findsOneWidget);
    expect(find.text('Elecciones de 2026'), findsOneWidget);
    expect(find.textContaining('un stop a −4,5 % de la compra'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
