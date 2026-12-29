// Cuando el simulador entra en un valor: lo que dice el aviso, lo invertido en ese
// momento y el resultado de cada valor, y cómo se ve en la pestaña Hoy.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/servicios/notificaciones.dart' show enOrdenDeAviso;
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/comun.dart' show sinPartir;
import 'package:simulador_ibex/ui/hoy.dart';

/// 200 acciones compradas a [entrada] (2.002,00 € con la comisión si es a 10,00) que
/// ahora cotizan a [ahora].
Posicion posicion(String simbolo, String empresa,
        {double entrada = 10.0,
        double ahora = 10.0,
        DateTime? registrada,
        int sesiones = 0,
        bool usd = false}) =>
    Posicion(
      simbolo: simbolo,
      empresa: empresa,
      fechaSenal: DateTime(2026, 12, 16),
      fechaEntrada: DateTime(2026, 12, 17),
      entrada: entrada,
      stopInicial: entrada * 0.97,
      objetivo: entrada * 1.12,
      coste: 200 * entrada * 1.001 / (usd ? 1.1 : 1),
      puntuacion: 6,
      acciones: 200,
      condiciones: const {},
      motivos: const [],
      stop: entrada * 0.97,
      ultimoPrecio: ahora,
      sesiones: sesiones,
      moneda: usd ? 'USD' : 'EUR',
      cambioEntrada: usd ? 1.1 : 1,
      ultimoCambio: usd ? 1.1 : 1,
      registrada: registrada,
    );

Cartera cartera(List<Posicion> posiciones) {
  final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
  for (final p in posiciones) {
    c.caja -= p.coste;
    c.posiciones.add(p);
  }
  return c;
}

void main() {
  final mediodia = DateTime(2026, 12, 18, 12);

  group('lo que dice al entrar', () {
    test('lo comprado, lo invertido en el valor, cómo va y lo invertido en total', () {
      final repsol = posicion('REP.MC', 'Repsol');
      final c = cartera([posicion('ITX.MC', 'Inditex', ahora: 10.30), repsol]);
      expect(
          textoDeEntrada(c, repsol),
          '200 acciones a 10,000 €: 2.002,00 € invertidos en este valor. '
          'Ahora cotiza a 10,000 €: resultado -4,00 € (-0,20 %), con las comisiones ya '
          'descontadas. Con esta entrada tengo 4.004,00 € invertidos en 2 valores y '
          '5.996,00 € libres.');
      // En dólares dice a qué cambio
      final nvidia = posicion('NVDA', 'Nvidia', entrada: 150, ahora: 151, usd: true);
      expect(textoDeEntrada(cartera([nvidia]), nvidia), contains(r'(al cambio de 1,1000 $/€)'));
      expect(textoDeEntrada(cartera([nvidia]), nvidia), contains(r'200 acciones a 150,00 $: '));
    });

    test('la cartera en una frase: lo invertido, el resultado de lo abierto y cada valor', () {
      expect(resumenDeCartera(cartera(const [])),
          'Tu cartera: nada invertido ahora mismo (10.000,00 € libres).');
      final c = cartera([posicion('REP.MC', 'Repsol'), posicion('ITX.MC', 'Inditex', ahora: 10.30)]);
      expect(c.invertido, closeTo(4004, 1e-6));
      expect(c.resultadoAbierto, closeTo(51.94, 1e-6));
      expect(
          resumenDeCartera(c),
          'Tu cartera: 4.004,00 € invertidos en 2 valores y 5.996,00 € libres. Resultado de lo '
          'abierto: +51,94 €. Repsol -4,00 € (-0,20 %); Inditex +55,94 € (+2,79 %).');
      expect(fraseDeLoInvertido(c),
          'Tengo 2 valores comprados, sin vender. Si los vendiera ahora: +51,94 € (+1,30 %), '
          'comisiones incluidas.');
      expect(fraseDeLoInvertido(cartera(const [])), 'Ahora mismo no hay nada invertido.');
    });

    test('las entradas y las ventas se notifican las primeras', () {
      Aviso a(String tipo) => Aviso(mediodia, tipo, tipo, '');
      final orden = enOrdenDeAviso(
          [a('foco'), a('escaneo'), a('compra'), a('subestop'), a('stop'), a('podcasts'), a('venta')]);
      expect(orden.map((x) => x.tipo),
          ['compra', 'stop', 'venta', 'subestop', 'foco', 'escaneo', 'podcasts']);
    });

    test('una entrada es reciente durante un día y dice cuándo se apuntó', () {
      final hoy = posicion('REP.MC', 'Repsol', registrada: DateTime(2026, 12, 18, 10, 32));
      final ayer = posicion('ITX.MC', 'Inditex', registrada: DateTime(2026, 12, 17, 16, 5));
      final antes = posicion('SAN.MC', 'Banco Santander', registrada: DateTime(2026, 12, 16, 9));
      expect(cuandoEntro(hoy, mediodia), 'hoy a las 10:32');
      expect(cuandoEntro(ayer, mediodia), 'ayer a las 16:05');
      expect(cuandoEntro(antes, mediodia), 'el 16/12/2026 a las 09:00');
      expect(hoy.recienteEn(mediodia), isTrue);
      expect(ayer.recienteEn(mediodia), isTrue);
      expect(antes.recienteEn(mediodia), isFalse);
      // Las compradas con una versión anterior no llevan la hora: valen mientras no
      // cierre su primera sesión
      final vieja = posicion('TEF.MC', 'Telefónica');
      expect(cuandoEntro(vieja, mediodia), 'el 17/12/2026');
      expect(vieja.recienteEn(mediodia), isTrue);
      expect(posicion('TEF.MC', 'Telefónica', sesiones: 1).recienteEn(mediodia), isFalse);
      // La hora se guarda con la posición
      final copia = Posicion.fromJson(hoy.toJson());
      expect(copia.registrada, hoy.registrada);
      expect(Posicion.fromJson(vieja.toJson()).registrada, isNull);
    });
  });

  group('en la pestaña Hoy', () {
    Future<void> abrir(WidgetTester tester, Cartera c) async {
      final al = Almacen(Directory.systemTemp.createTempSync('entradas').path);
      // Ancho y alto de sobra: en las pruebas cada letra es un cuadrado (cómo queda en un
      // móvil se mira en test_pantallas, con las letras de verdad)
      tester.view.physicalSize = const Size(2400, 12000);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PantallaHoy(
        cartera: c,
        almacen: al,
        ocupado: false,
        progreso: '',
        bateriaLibre: true,
        alActualizar: () async {},
        alPedirBateria: () async {},
        alAbrirAjustes: () async {},
        alConfigurar: () {},
      ))));
    }

    testWidgets('lo primero, en qué ha entrado, con lo invertido y el resultado',
        (tester) async {
      final ahora = DateTime.now();
      final c = cartera([
        posicion('ITX.MC', 'Inditex',
            ahora: 10.30, sesiones: 3, registrada: ahora.subtract(const Duration(days: 4))),
        posicion('REP.MC', 'Repsol', registrada: ahora.subtract(const Duration(minutes: 5))),
      ]);
      await abrir(tester, c);
      // El aviso de arriba
      expect(find.text('He entrado en Repsol'), findsOneWidget);
      expect(find.textContaining('200 acciones a 10,000 €'), findsOneWidget);
      expect(find.textContaining('Invertido 2.002,00 € · resultado ahora -4,00 € (-0,20 %)',
          findRichText: true), findsOneWidget);
      expect(
          find.textContaining('Con esta entrada hay 4.004,00 € invertidos en 2 valores y '
              '5.996,00 € libres.'),
          findsOneWidget);
      // La cabecera: lo invertido en ese momento y el resultado de lo abierto
      expect(find.text('Invertido ahora'), findsOneWidget);
      expect(find.text('4.004,00 €'), findsOneWidget);
      expect(
          find.text(sinPartir(
              'Tengo 2 valores comprados, sin vender. Si los vendiera ahora: +51,94 € (+1,30 %), '
          'comisiones incluidas.')),
          findsOneWidget);
      // Cada valor: lo invertido, lo que vale y su resultado
      expect(find.text('Invertido'), findsNWidgets(2));
      expect(find.text('Vale ahora'), findsNWidgets(2));
      expect(find.text('Resultado'), findsNWidgets(2));
      expect(find.text('+55,94 €\n+2,79 %'), findsOneWidget);
      expect(find.text('-4,00 €\n-0,20 %'), findsOneWidget);
      expect(find.text('Nueva'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin entradas recientes no hay aviso; con dos, las cuenta', (tester) async {
      final ahora = DateTime.now();
      final hace = ahora.subtract(const Duration(days: 3));
      await abrir(tester, cartera([posicion('ITX.MC', 'Inditex', sesiones: 2, registrada: hace)]));
      expect(find.textContaining('He entrado en'), findsNothing);
      expect(find.text('Nueva'), findsNothing);

      final dos = cartera([
        posicion('REP.MC', 'Repsol', registrada: ahora.subtract(const Duration(hours: 1))),
        posicion('ITX.MC', 'Inditex', registrada: ahora.subtract(const Duration(hours: 2))),
      ]);
      await abrir(tester, dos);
      expect(find.text('He entrado en 2 valores'), findsOneWidget);
      expect(find.textContaining('Con estas entradas hay 4.004,00 € invertidos en 2 valores'),
          findsOneWidget);
      expect(find.text('Nueva'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin nada invertido lo dice', (tester) async {
      await abrir(tester, cartera(const []));
      expect(find.text('Ahora mismo no hay nada invertido.'), findsOneWidget);
      expect(find.text('0,00 €'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
