// Dibuja la pestaña Hoy con una entrada reciente, tal como se ve en el móvil, y deja la
// imagen en test_pantallas/imagenes. Se lanza en GitHub con "[pantallas]" en el mensaje
// del commit. Las operaciones son inventadas.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escenarios.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/hoy.dart';

import 'banco.dart';

Posicion posicion(String simbolo, String empresa, int acciones, double entrada, double ahora,
        {required int sesiones, DateTime? registrada, double? stop}) =>
    Posicion(
      simbolo: simbolo,
      empresa: empresa,
      fechaSenal: DateTime(2026, 12, 10),
      fechaEntrada: registrada == null
          ? DateTime(2026, 12, 11)
          : DateTime(registrada.year, registrada.month, registrada.day),
      entrada: entrada,
      stopInicial: entrada * 0.96,
      objetivo: entrada * 1.16,
      coste: acciones * entrada * 1.001,
      puntuacion: 6,
      acciones: acciones,
      condiciones: const {},
      motivos: const [],
      stop: stop ?? entrada * 0.96,
      ultimoPrecio: ahora,
      sesiones: sesiones,
      maxSesiones: 40,
      registrada: registrada,
      cambiosStop: stop == null ? null : [CambioStop(DateTime(2026, 12, 16), stop)],
    );

void main() {
  testWidgets('pestaña Hoy con una entrada reciente', (tester) async {
    await tester.runAsync(cargarFuentes);
    final al = Almacen(Directory.systemTemp.createTempSync('pantallas').path);
    final ahora = DateTime.now();
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    final nueva = posicion('REP.MC', 'Repsol', 142, 14.0, 14.06,
        sesiones: 0, registrada: ahora.subtract(const Duration(minutes: 25)));
    for (final p in [
      posicion('ITX.MC', 'Inditex', 41, 48.2, 49.75,
          sesiones: 5, registrada: ahora.subtract(const Duration(days: 6)), stop: 48.2),
      posicion('IBE.MC', 'Iberdrola', 120, 16.5, 16.31,
          sesiones: 3, registrada: ahora.subtract(const Duration(days: 4))),
      nueva,
    ]) {
      c.caja -= p.coste;
      c.posiciones.add(p);
    }
    // Una operación con el stop y el objetivo ya subidos (las reglas de la 0.7.8)
    final subida = Posicion(
      simbolo: 'ACS.MC',
      empresa: 'ACS',
      fechaSenal: DateTime(2026, 11, 27),
      fechaEntrada: DateTime(2026, 11, 30),
      entrada: 52.0,
      stopInicial: 49.9,
      objetivo: 62.5,
      objetivoInicial: 60.4,
      coste: 38 * 52.0 * 1.001,
      puntuacion: 6.5,
      acciones: 38,
      condiciones: const {},
      motivos: const [],
      stop: 52.84,
      ultimoPrecio: 56.3,
      sesiones: 14,
      maxSesiones: 40,
      objetivoMovil: true,
      registrada: ahora.subtract(const Duration(days: 20)),
      cambiosStop: [CambioStop(DateTime(2026, 12, 9), 52.0), CambioStop(DateTime(2026, 12, 16), 52.84)],
      cambiosObjetivo: [CambioStop(DateTime(2026, 12, 16), 62.5)],
    );
    c.caja -= subida.coste;
    c.posiciones.add(subida);
    // Una orden de compra pendiente, con la alarma de compra pedida
    c.ordenes.add(Orden(
      simbolo: 'SAN.MC',
      empresa: 'Banco Santander',
      fechaSenal: DateTime(2026, 12, 18),
      validaDesde: DateTime(2026, 12, 21),
      atr: 0.21,
      puntuacion: 6.5,
      precioReferencia: 10.25,
      entrada: 10.2,
      stop: 9.78,
      objetivo: 11.88,
      condiciones: const {},
      motivos: const ['+ Tendencia de fondo alcista', '+ MACD positivo y creciendo'],
      creada: DateTime(2026, 12, 18, 18, 5),
      escenarios: const [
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
        ResultadoEscenario(
            clave: 'petroleo',
            titulo: 'Subida fuerte del petróleo',
            comoSeMide: 'tramos de 20 sesiones en los que el Brent sube un 15 % o más',
            casos: 45,
            mediaPct: 5.5,
            indicePct: 2.8,
            subio: 27,
            peorPct: -13.3,
            tocoStop: 21),
        ResultadoEscenario(
            clave: 'bolsa',
            titulo: 'Caída fuerte de la bolsa',
            comoSeMide: 'tramos de 20 sesiones en los que el IBEX 35 cae un 10 % o más',
            casos: 35,
            mediaPct: -15.3,
            indicePct: -11.9,
            subio: 1,
            peorPct: -31.2,
            tocoStop: 34),
      ],
    ));
    c.vigiladas.add('SAN.MC');
    // Lo comprado de verdad: una que va bien y otra que ya toca vender
    Posicion real(String simbolo, String empresa, int acciones, double precio, double ahoraVale,
            double stop, double objetivo, {String? vender}) =>
        Posicion(
          simbolo: simbolo,
          empresa: empresa,
          fechaSenal: DateTime(2026, 12, 9),
          fechaEntrada: DateTime(2026, 12, 10),
          entrada: precio,
          stopInicial: precio * 0.96,
          objetivo: objetivo,
          objetivoInicial: precio * 1.16,
          coste: acciones * precio,
          puntuacion: 6,
          acciones: acciones,
          condiciones: const {},
          motivos: const [],
          stop: stop,
          ultimoPrecio: ahoraVale,
          sesiones: 7,
          maxSesiones: 40,
          objetivoMovil: true,
          real: true,
          precioReal: precio,
          ventaMotivo: vender,
          ventaPrecio: vender == null ? null : stop,
          ventaFecha: vender == null ? null : DateTime(2026, 12, 18),
        );
    c.reales.add(real('ITX.MC', 'Inditex', 20, 48.3, 49.75, 48.3, 56.03));
    c.reales.add(real('TEF.MC', 'Telefónica', 300, 4.1, 3.92, 3.936, 4.756, vender: 'stop loss'));
    c.avisar('alarma', 'VENDE Telefónica: ha tocado el stop',
        'Tu compra de Telefónica (300 acciones a 4,100 €): ha tocado el stop (3,936 €, sesión '
            'del 18/12/2026). Según las reglas del simulador, toca vender.');
    c.avisar('compra', 'He entrado en Repsol',
        '${textoDeEntrada(c, nueva)} El precio ha bajado al de mi orden, el previsto la víspera. '
            'Stop loss en 13,440 € y objetivo de venta en 16,240 €, los fijados la víspera.');
    tester.view.physicalSize = const Size(1080, 12000); // 360 puntos de ancho
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(
        PantallaHoy(
          cartera: c,
          almacen: al,
          ocupado: false,
          progreso: '',
          bateriaLibre: true,
          alActualizar: () async {},
          alPedirBateria: () async {},
          alAbrirAjustes: () async {},
          alConfigurar: () {},
          motor: Motor(al),
        ),
        titulo: 'Hoy'));
    await tester.pump();
    // Se abre el aviso de la entrada para ver lo que dice
    await tester.tap(find.text('He entrado en Repsol').last);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/hoy.png'));
    expect(tester.takeException(), isNull);
  });
}
