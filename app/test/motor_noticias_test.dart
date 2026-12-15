// Lo que hace el simulador con las noticias: simula la compra con una noticia
// buena (con plazo corto) y, con una mala, retira órdenes y vende.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/noticias/foco.dart';
import 'package:simulador_ibex/noticias/fuentes.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';

Serie serie(String simbolo, DateTime fin, int n, double precio, {int semilla = 1}) {
  final rng = math.Random(semilla);
  final fechas = <DateTime>[];
  var d = fin;
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final velas = <Vela>[];
  var c = precio;
  for (final f in fechas.reversed) {
    final a = c;
    c = c * (1 + (rng.nextDouble() - 0.48) * 0.02);
    velas.add(Vela(f, a, math.max(a, c) * 1.004, math.min(a, c) * 0.996, c, 400000));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  // Martes 15 de diciembre de 2026 a las 11:00 de Madrid: bolsa española abierta
  final ahora = DateTime.utc(2026, 12, 15, 10, 0);
  final hoy = DateTime(2026, 12, 15);
  Titular t(String titulo, String medio) =>
      Titular(titulo, '', 'https://ejemplo.test/x', medio, 'es', ahora.subtract(const Duration(minutes: 15)));

  Motor preparar() {
    final dir = Directory.systemTemp.createTempSync('motor_noticias');
    final al = Almacen(dir.path);
    for (final (s, p) in [
      ('TLGO.MC', 4.0),
      ('CAF.MC', 40.0),
      ('ELE.MC', 25.0),
      ('SAB.MC', 3.4),
      ('BBVA.MC', 15.0),
      ('LOG.MC', 30.0),
      ('^IBEX', 15000.0)
    ]) {
      al.guardarSerie(serie(s, hoy, 320, p, semilla: s.length));
    }
    return Motor(al);
  }

  test('con una noticia buena y la bolsa abierta, simula la compra con plazo corto', () async {
    final motor = preparar();
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    final avisos = await motor.probarNoticias(
        c, ahora, [t('Talgo se adjudica un contrato de 500 millones en Egipto', 'Expansión')]);
    // Fuera de la cartera: estas compras están en prueba
    expect(c.posiciones, isEmpty);
    expect(c.caja, 10000);
    final p = c.posicionesSombra.single;
    expect(p.simbolo, 'TLGO.MC');
    expect(p.origen, 'noticia');
    expect(p.maxSesiones, 2);
    expect(p.stop < p.entrada && p.objetivo > p.entrada, isTrue);
    expect(p.motivos.first, '+ Noticia: Contrato o pedido conseguido');
    // Avisa de lo que ha entrado en el foco y lo deja apuntado
    expect(avisos.single.tipo, 'foco');
    expect(avisos.single.titulo, contains('Talgo'));
    final talgo = Vigilancia(motor.al).entradas().firstWhere((e) => e.simbolo == 'TLGO.MC');
    expect(talgo.simulacion, contains('La he comprado en simulación'));
    expect(talgo.avisada, isTrue);
    // La rival entra de rebote, pero no se compra
    expect(Vigilancia(motor.al).entradas().any((e) => e.simbolo == 'CAF.MC' && e.via == 'rival'), isTrue);
    // Y la posición se guarda y se recupera con su origen y su plazo
    final copia = Posicion.fromJson(p.toJson());
    expect(copia.origen, 'noticia');
    expect(copia.maxSesiones, 2);
  });

  test('con una noticia mala retira la orden de compra y, si son malos resultados, vende', () async {
    final motor = preparar();
    final al = motor.al;
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    final precio = al.leerReciente('ELE.MC')!.velas.last.cierre;
    c.caja -= 2000;
    c.posiciones.add(Posicion(
      simbolo: 'ELE.MC',
      empresa: 'Endesa',
      fechaSenal: DateTime(2026, 12, 10),
      fechaEntrada: DateTime(2026, 12, 11),
      entrada: precio,
      stopInicial: precio * 0.9,
      objetivo: precio * 1.2,
      coste: 2000,
      puntuacion: 5,
      acciones: (2000 / precio).floor(),
      condiciones: const {},
      motivos: const [],
      stop: precio * 0.9,
      ultimoPrecio: precio,
    ));
    c.ordenes.add(Orden(
      simbolo: 'CAF.MC',
      empresa: 'CAF',
      fechaSenal: DateTime(2026, 12, 14),
      validaDesde: hoy,
      atr: 1,
      puntuacion: 5,
      precioReferencia: 40,
      entrada: 39.5,
      stop: 37.5,
      objetivo: 43.5,
      condiciones: const {},
      motivos: const [],
    ));
    final avisos = await motor.probarNoticias(c, ahora, [
      t('Endesa rebaja sus previsiones y entra en pérdidas', 'Cinco Días'),
      t('La CNMC multa a CAF con 20 millones por pactar precios en contratos de trenes', 'Expansión'),
    ]);
    // Endesa: malos resultados → vendida sin esperar al stop
    expect(c.posiciones, isEmpty);
    expect(c.operaciones.single.simbolo, 'ELE.MC');
    expect(c.operaciones.single.motivoSalida, contains('noticia negativa'));
    expect(c.caja, greaterThan(9900));
    // CAF: sanción → se retira la orden de compra
    expect(c.ordenes, isEmpty);
    expect(avisos.any((a) => a.titulo.contains('Retiro la orden de compra de CAF')), isTrue);
    expect(avisos.any((a) => a.titulo.contains('Endesa') && (a.tipo == 'stop' || a.tipo == 'venta')), isTrue);
  });

  test('lo que dice un directivo de su propia empresa no es una recomendación, y con noticias '
      'enfrentadas no compra', () async {
    final motor = preparar();
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    await motor.probarNoticias(c, ahora, [
      t('El presidente de Banco Sabadell ve un sólido potencial de revalorización en la acción',
          'Expansión'),
      t('JPMorgan alaba a BBVA y descarta a Banco Sabadell', 'Cinco Días'),
      t('Citi ve un potencial del 25% en Banco Sabadell', 'Bolsamanía'),
    ]);
    final foco = Vigilancia(motor.al).entradas();
    final sabadell = foco.where((e) => e.simbolo == 'SAB.MC').toList();
    // Dos entradas: la rebaja de JPMorgan y la mejora de Citi. Lo del presidente no cuenta.
    expect({for (final e in sabadell) e.tipo}, {'recomendacion_rebaja', 'recomendacion_mejora'});
    final mejora = sabadell.firstWhere((e) => e.tipo == 'recomendacion_mejora');
    expect(mejora.medios, ['Bolsamanía']);
    expect(mejora.simulacion, contains('a la vez hay una noticia en contra'));
    // BBVA solo tiene la noticia buena: esa sí se simula
    expect([for (final p in c.posicionesSombra) p.simbolo], ['BBVA.MC']);
    expect(c.posiciones, isEmpty);
  });

  test('una OPA que solo «podría» llegar queda marcada como sin confirmar hasta que otro medio '
      'la da por hecha', () async {
    final motor = preparar();
    final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
    await motor.probarNoticias(
        c, ahora, [t('Un fondo podría presentar una oferta por Logista', 'Expansión')]);
    var logista = Vigilancia(motor.al).entradas().firstWhere((e) => e.simbolo == 'LOG.MC');
    expect(logista.tipo, 'opa');
    expect(logista.posible, isTrue);
    expect(logista.nombre, 'OPA o compra de la empresa (sin confirmar)');
    expect(logista.conclusion, startsWith('Ojo: todavía no es un hecho firme'));
    // Se simula igualmente (fuera de la cartera), dejando claro que no está confirmada
    expect(c.posicionesSombra.single.motivos.first,
        '+ Noticia: OPA o compra de la empresa (sin confirmar)');

    await motor.probarNoticias(c, ahora.add(const Duration(minutes: 30)), [
      Titular('Un fondo lanza una opa sobre Logista a 35 euros por acción', '',
          'https://ejemplo.test/y', 'Cinco Días', 'es', ahora.add(const Duration(minutes: 20)))
    ]);
    logista = Vigilancia(motor.al).entradas().firstWhere((e) => e.simbolo == 'LOG.MC');
    expect(logista.posible, isFalse);
    expect(logista.nombre, 'OPA o compra de la empresa');
    expect(logista.conclusion, isNot(contains('Ojo:')));
    expect(logista.medios, ['Expansión', 'Cinco Días']);
    expect(c.posicionesSombra.length, 1); // no compra dos veces
  });
}
