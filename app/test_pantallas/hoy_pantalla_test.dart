// Dibuja la pestaña Hoy con una entrada reciente, tal como se ve en el móvil, y deja la
// imagen en test_pantallas/imagenes. Se lanza en GitHub con "[pantallas]" en el mensaje
// del commit. Las operaciones son inventadas.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    c.avisar('compra', 'He entrado en Repsol',
        '${textoDeEntrada(c, nueva)} El precio ha bajado al de mi orden, el previsto la víspera. '
            'Stop loss en 13,440 € y objetivo de venta en 16,240 €, los fijados la víspera.');
    tester.view.physicalSize = const Size(1080, 6900); // 360 puntos de ancho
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
