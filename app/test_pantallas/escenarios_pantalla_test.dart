// Dibuja el repaso de escenarios de una orden, tal como se ve en el móvil. Las cifras
// son inventadas. Se lanza en GitHub con "[pantallas]" en el mensaje del commit.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escenarios.dart';
import 'package:simulador_ibex/ui/escenarios.dart';

import 'banco.dart';

void main() {
  testWidgets('repaso de escenarios de un valor', (tester) async {
    await tester.runAsync(cargarFuentes);
    const como = 'del último cierre antes del suceso a 20 sesiones después';
    const lista = [
      ResultadoEscenario(
          clave: 'guerra', titulo: 'Guerra o ataque', comoSeMide: como,
          casos: 6, mediaPct: -1.5, indicePct: -1.4, subio: 3, peorPct: -12.9, tocoStop: 5),
      ResultadoEscenario(
          clave: 'gobierno', titulo: 'Cambio de gobierno en España', comoSeMide: como,
          casos: 3, mediaPct: 2.5, indicePct: 1.7, subio: 2, peorPct: -0.6, tocoStop: 2,
          enMarcha: true, cual: 'elecciones de 2026'),
      ResultadoEscenario(
          clave: 'petroleo',
          titulo: 'Subida fuerte del petróleo',
          comoSeMide: 'tramos de 20 sesiones en los que el Brent sube un 15 % o más',
          casos: 45, mediaPct: 5.5, indicePct: 2.8, subio: 27, peorPct: -13.3, tocoStop: 21),
      ResultadoEscenario(
          clave: 'bolsa',
          titulo: 'Caída fuerte de la bolsa',
          comoSeMide: 'tramos de 20 sesiones en los que el IBEX 35 cae un 10 % o más',
          casos: 35, mediaPct: -15.3, indicePct: -11.9, subio: 1, peorPct: -31.2, tocoStop: 34),
      ResultadoEscenario(
          clave: 'tipos',
          titulo: 'Subida de los tipos de interés',
          comoSeMide:
              'tramos de 20 sesiones en los que el tipo del bono de EE. UU. a 10 años sube medio punto o más',
          casos: 31, mediaPct: 4.0, indicePct: 1.1, subio: 19, peorPct: -10.8, tocoStop: 12),
    ];
    tester.view.physicalSize = const Size(1080, 3000); // 360 puntos de ancho
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(
        ListView(children: const [
          TarjetaEscenarios(lista: lista, simbolo: 'SAN.MC', stopPct: 4.5),
        ]),
        titulo: 'Repaso de escenarios: Banco Santander'));
    await tester.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('imagenes/escenarios.png'));
    expect(tester.takeException(), isNull);
  });
}
