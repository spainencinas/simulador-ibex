import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/simulador/motor.dart';

void main() {
  test('formato español', () {
    expect(numero(1234567.891), '1.234.567,89');
    expect(euros(-10.5), '-10,50 €');
  });
}
