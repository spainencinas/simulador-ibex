import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/estrategia.dart';
import 'package:simulador_ibex/datos/horario.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/simulador/aprendizaje.dart';
import 'package:simulador_ibex/simulador/modelos.dart';

void main() {
  test('la orden de compra se fija la víspera por debajo del cierre', () {
    final p = planOrden(10.0, 0.4, 0.25);
    expect(p.entrada, 9.9);
    expect(p.stop, 9.1);
    expect(p.objetivo, 13.1); // cuatro veces lo arriesgado (0,8)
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

  test('la orden vale para la primera sesión que quede por delante, nunca para un día después', () {
    final cierre = DateTime(2026, 12, 10); // jueves
    // Jueves 23:00 en Madrid: la orden es para el viernes ("mañana")
    var ahora = DateTime.utc(2026, 12, 10, 22, 0);
    var s = sesionDeLaOrden(Mercado.espana, cierre, ahora);
    expect(s, DateTime(2026, 12, 11));
    expect(nombreSesion(Mercado.espana, s, ahora), 'mañana');
    expect(puestaConLaSesionEmpezada(Mercado.espana, ahora, s), isFalse);
    // Viernes 8:00 en Madrid, antes de abrir: vale para hoy, la sesión entera
    ahora = DateTime.utc(2026, 12, 11, 7, 0);
    s = sesionDeLaOrden(Mercado.espana, cierre, ahora);
    expect(nombreSesion(Mercado.espana, s, ahora), 'hoy');
    expect(puestaConLaSesionEmpezada(Mercado.espana, ahora, s), isFalse);
    // Viernes 10:00 en Madrid, con la sesión ya abierta: vale para hoy, desde ahora.
    // (Antes se dejaba para el lunes y la señal llegaba con más de un día de retraso.)
    ahora = DateTime.utc(2026, 12, 11, 9, 0);
    s = sesionDeLaOrden(Mercado.espana, cierre, ahora);
    expect(s, DateTime(2026, 12, 11));
    expect(nombreSesion(Mercado.espana, s, ahora), 'hoy');
    expect(puestaConLaSesionEmpezada(Mercado.espana, ahora, s), isTrue);
    expect(sesionEnMarcha(Mercado.espana, ahora), isTrue);
    // Viernes 10:00 en Madrid son las 4:00 en Nueva York: el Nasdaq aún no ha abierto
    s = sesionDeLaOrden(Mercado.eeuu, cierre, ahora);
    expect(nombreSesion(Mercado.eeuu, s, ahora), 'hoy');
    expect(puestaConLaSesionEmpezada(Mercado.eeuu, ahora, s), isFalse);
    expect(sesionEnMarcha(Mercado.eeuu, ahora), isFalse);
    // Viernes 17:10 en Madrid: queda menos de media hora; ya no hay orden para hoy
    ahora = DateTime.utc(2026, 12, 11, 16, 10);
    s = sesionDeLaOrden(Mercado.espana, cierre, ahora);
    expect(s, DateTime(2026, 12, 14));
    expect(sesionEnMarcha(Mercado.espana, ahora), isTrue);
    // Sábado: una orden con el cierre del viernes es para el lunes
    ahora = DateTime.utc(2026, 12, 12, 10, 0);
    s = sesionDeLaOrden(Mercado.espana, DateTime(2026, 12, 11), ahora);
    expect(nombreSesion(Mercado.espana, s, ahora), 'el lunes');
    expect(sesionEnMarcha(Mercado.espana, ahora), isFalse);
  });

  test('para enseñar una orden: la sesión que le toca vista desde ahora', () {
    // Orden para el viernes 11; el viernes a las 12:00 es "hoy"
    var ahora = DateTime.utc(2026, 12, 11, 11, 0);
    expect(sesionVigente(Mercado.espana, DateTime(2026, 12, 11), ahora), DateTime(2026, 12, 11));
    // Si el viernes no hubo sesión (festivo) y ya es sábado, le toca el lunes
    ahora = DateTime.utc(2026, 12, 12, 11, 0);
    expect(sesionVigente(Mercado.espana, DateTime(2026, 12, 11), ahora), DateTime(2026, 12, 14));
    // Una orden para el lunes, vista el sábado, sigue siendo para el lunes
    expect(sesionVigente(Mercado.espana, DateTime(2026, 12, 14), ahora), DateTime(2026, 12, 14));
  });

  test('franja de compras a mitad de sesión', () {
    // Viernes 11/12/2026: 12:00 en Madrid (11:00 UTC) son las 6:00 en Nueva York
    expect(Motor.franjaIntradia(Mercado.espana, DateTime.utc(2026, 12, 11, 11, 0)), isTrue);
    expect(Motor.franjaIntradia(Mercado.eeuu, DateTime.utc(2026, 12, 11, 11, 0)), isFalse);
    // 9:15 en Madrid: demasiado pronto
    expect(Motor.franjaIntradia(Mercado.espana, DateTime.utc(2026, 12, 11, 8, 15)), isFalse);
    // 17:00 en Madrid (16:00 UTC): tarde para Madrid, mediodía en Nueva York
    expect(Motor.franjaIntradia(Mercado.espana, DateTime.utc(2026, 12, 11, 16, 0)), isFalse);
    expect(Motor.franjaIntradia(Mercado.eeuu, DateTime.utc(2026, 12, 11, 16, 0)), isTrue);
    // Sábado: nunca
    expect(Motor.franjaIntradia(Mercado.espana, DateTime.utc(2026, 12, 12, 11, 0)), isFalse);
  });
}
