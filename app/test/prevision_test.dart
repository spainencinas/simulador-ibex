import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/simulador/aprendizaje.dart';
import 'package:simulador_ibex/simulador/modelos.dart';

void main() {
  test('la orden de compra se fija la víspera por debajo del cierre', () {
    final p = planOrden(10.0, 0.4, 0.25);
    expect(p.entrada, 9.9);
    expect(p.stop, 9.1);
    expect(p.objetivo, 11.5);
  });

  test('el precio de compra se ajusta con las órdenes ejecutadas o no', () {
    expect(Aprendizaje.ajustarRetroceso(0.25, ejecutada: true), closeTo(0.26, 1e-9));
    expect(Aprendizaje.ajustarRetroceso(0.25, ejecutada: false), closeTo(0.23, 1e-9));
    expect(Aprendizaje.ajustarRetroceso(0.0, ejecutada: false), 0.0);
    expect(Aprendizaje.ajustarRetroceso(0.75, ejecutada: true), 0.75);
  });

  test('las órdenes antiguas se convierten en orden limitada al cierre', () {
    final o = Orden.fromJson({
      'simbolo': 'SAN.MC',
      'empresa': 'Banco Santander',
      'fechaSenal': DateTime(2026, 12, 10).millisecondsSinceEpoch,
      'atr': 0.2,
      'puntuacion': 5.0,
      'precioRef': 10.0,
      'condiciones': {'tendencia_alcista': true},
      'motivos': ['+ Tendencia'],
    });
    expect(o.entrada, 10.0);
    expect(o.stop, closeTo(9.6, 1e-9));
    final copia = Orden.fromJson(o.toJson());
    expect(copia.entrada, o.entrada);
    expect(copia.objetivo, o.objetivo);
  });
}
