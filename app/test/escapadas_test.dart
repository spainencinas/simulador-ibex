// Oportunidades que se escaparon: de las subidas fuertes de una sesión que el simulador
// no tenía, por qué (las descartó, tenía orden y no entró, no les puso orden, no las
// analiza), y la misma cuenta con las caídas fuertes.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/analisis/escapadas.dart';
import 'package:simulador_ibex/analisis/estrategia.dart' show motivoPrincipal;
import 'package:simulador_ibex/analisis/prediccion.dart' show diaRadar;
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/datos/valores.dart';
import 'package:simulador_ibex/simulador/backtest.dart' show medirCaptura;
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/escapadas.dart';
import 'package:simulador_ibex/ui/foco.dart' show PantallaFoco;

void main() {
  final lunes = DateTime(2026, 12, 14);
  final martes = DateTime(2026, 12, 15);
  DateTime madrid(int dia, int hora) => DateTime.utc(2026, 12, dia, hora - 1);

  /// [n] sesiones tranquilas que acaban el lunes cerrando a 10,00, más la vela del martes
  /// que se le pase.
  Serie serie(String simbolo,
      {Vela? delMartes, int n = 320, double volumen = 400000, double ruido = 0.004}) {
    final rng = math.Random(simbolo.hashCode & 0xffff);
    final fechas = <DateTime>[];
    var d = lunes;
    while (fechas.length < n) {
      if (d.weekday <= 5) fechas.add(d);
      d = DateTime(d.year, d.month, d.day - 1);
    }
    final cierres = <double>[10.0];
    for (var k = 1; k < n; k++) {
      cierres.add(cierres.last / (1 + (rng.nextDouble() - 0.5) * ruido));
    }
    final velas = <Vela>[];
    for (var k = n - 1; k >= 0; k--) {
      final c = cierres[k];
      final a = k + 1 < n ? cierres[k + 1] : c;
      velas.add(Vela(fechas[k], a, math.max(a, c) * 1.001, math.min(a, c) * 0.999, c, volumen));
    }
    return Serie(simbolo, [...velas, if (delMartes != null) delMartes], []);
  }

  Vela sube(double cierre, {double apertura = 10.20, double minimo = 10.15}) =>
      Vela(martes, apertura, cierre + 0.05, minimo, cierre, 900000);
  Vela cae(double cierre) => Vela(martes, 9.95, 9.97, cierre - 0.05, cierre, 900000);

  const pesos = <String, double>{
    'tendencia_alcista': 2.0,
    'sobre_mm14': 1.0,
    'rsi_sano': 1.0,
    'mercado_bajista': -0.5,
  };

  Map<String, dynamic> enRanking(String simbolo, double punt, [Map<String, bool>? cond]) => {
        'simbolo': simbolo,
        'punt': punt,
        'cond': cond ??
            {'tendencia_alcista': true, 'sobre_mm14': true, 'rsi_sano': true, 'mercado_bajista': false},
      };

  group('el repaso de una sesión', () {
    late Map<String, Serie> series;
    late Map<String, dynamic> r;
    Map<String, dynamic> de(String simbolo) =>
        (r['subidas'] as List).cast<Map<String, dynamic>>().firstWhere((f) => f['simbolo'] == simbolo);

    setUp(() {
      series = {
        '^IBEX': serie('^IBEX', delMartes: Vela(martes, 10.0, 10.1, 9.95, 10.05, 1000000)),
        'SAN.MC': serie('SAN.MC', delMartes: sube(10.50)), // descartada
        'BBVA.MC': serie('BBVA.MC', delMartes: sube(10.45)), // con orden que no entró
        'ITX.MC': serie('ITX.MC', delMartes: sube(10.40)), // con señal, sin orden
        'IBE.MC': serie('IBE.MC', delMartes: sube(10.60), volumen: 100), // se negocia poco
        'TEF.MC': serie('TEF.MC', delMartes: sube(10.35)), // la tenía
        'REP.MC': serie('REP.MC', delMartes: sube(10.33)), // fuera de la cartera
        'ELE.MC': serie('ELE.MC', delMartes: sube(10.80), n: 100), // poca historia
        'FER.MC': serie('FER.MC', delMartes: sube(10.10)), // sube un 1 %: no cuenta
        'ACS.MC': serie('ACS.MC', delMartes: cae(9.50)), // descartada que cae
        'AENA.MC': serie('AENA.MC', delMartes: cae(9.60)), // en cartera que cae
      };
      r = revisarEscapadas(
        mercado: Mercado.espana,
        simbolos: series.keys.where((s) => s != '^IBEX'),
        leer: (s) => series[s],
        indice: series['^IBEX']!,
        sesion: martes,
        pesos: pesos,
        umbral: 4.5,
        retroceso: 0.25,
        liquidezMin: 50000,
        compraAlMomento: true,
        enCartera: {'TEF.MC', 'AENA.MC'},
        fueraDeCartera: {'REP.MC'},
        ahora: madrid(15, 18),
        rankingPrevio: {
          'fecha': lunes.millisecondsSinceEpoch,
          'umbral': 4.5,
          'lista': [
            enRanking('SAN.MC', 3.1, {
              'tendencia_alcista': false,
              'sobre_mm14': true,
              'rsi_sano': true,
              'mercado_bajista': true,
            }),
            enRanking('BBVA.MC', 6.0),
            enRanking('ITX.MC', 5.5),
            enRanking('ACS.MC', 2.0, {'tendencia_alcista': false, 'mercado_bajista': true}),
          ],
        },
        plan: {
          'sesion': martes.millisecondsSinceEpoch,
          'huecos': 0,
          'ordenes': [
            {'simbolo': 'BBVA.MC', 'entrada': 9.95, 'stop': 9.80},
          ],
        },
        radarPrevio: {
          'dia': diaRadar(lunes),
          'lista': [
            {'simbolo': 'BBVA.MC', 'pSube': 22.0, 'pCae': 5.0},
            {'simbolo': 'SAN.MC', 'pSube': 9.0, 'pCae': 9.0},
          ],
        },
        escaneo: {
          'sesion': martes.millisecondsSinceEpoch,
          'fuertes': [
            {
              'simbolo': 'SAN.MC',
              'senal': false,
              'motivos': ['no supera el máximo de ayer (10,020 €)', 'el volumen no acompaña (1,2 veces lo normal)'],
            },
            {'simbolo': 'ITX.MC', 'senal': true, 'motivos': const <String>[]},
            {'simbolo': 'IBE.MC', 'senal': false, 'motivos': ['se negocia poco']},
            {'simbolo': 'TEF.MC', 'senal': false, 'motivos': ['ya lo tengo o tengo una orden']},
            // Con una orden puesta después del cierre, el escaneo dice «ya tengo una orden»
            {
              'simbolo': 'ELE.MC',
              'senal': false,
              'motivos': ['ya lo tengo o tengo una orden', 'RSI muy alto (84)'],
            },
            {'simbolo': 'BBVA.MC', 'senal': false, 'motivos': ['ya lo tengo o tengo una orden']},
          ],
        },
        noticias: {'SAN.MC': 'Contrato'},
      );
    });

    test('cuenta las subidas fuertes, las que tenía y las que se escaparon', () {
      expect(r['error'], isNull);
      expect(r['total'], 7);
      expect(r['cogidas'], 1);
      expect(r['escapadas'], 6);
      expect(r['caidas'], 2);
      expect(r['cuenta'], {
        'descartada': 1,
        'orden': 1,
        'sin_hueco': 1,
        'filtro': 2,
        'cogida': 1,
        'fuera': 1,
      });
      // Primero las que tenían orden o señal, luego las descartadas; las que no analizo, al
      // final, y dentro de cada grupo de mayor a menor subida
      expect([for (final f in r['subidas'] as List) f['simbolo']],
          ['BBVA.MC', 'ITX.MC', 'SAN.MC', 'REP.MC', 'TEF.MC', 'ELE.MC', 'IBE.MC']);
    });

    test('la que descartó dice cuántos puntos tenía y qué le faltaba', () {
      final f = de('SAN.MC');
      expect(f['causa'], 'descartada');
      expect(f['titulo'], 'La descarté: 3,1 puntos de 4,5 (le faltaba la tendencia alcista).');
      expect(f['motivo'], 'tendencia_alcista');
      expect(
          f['explicacion'],
          'Con el cierre del 14/12/2026 tenía 3,1 puntos y para comprar hacen falta 4,5. '
          'Le faltaba: Tendencia alcista (+2,0). Le restaba: Mercado bajista (−0,5).');
      expect(f['noticia'], 'Contrato');
      expect(f['radarPuesto'], 2);
    });

    test('la que tenía orden dice por qué no entró', () {
      final f = de('BBVA.MC');
      expect(f['causa'], 'orden');
      expect(f['titulo'], 'Tenía orden a 9,950 € y no bajó hasta ahí.');
      expect(f['explicacion'], contains('el mínimo del día fue 10,150 €'));
      expect(f['explicacion'],
          contains('Tampoco la compré al momento: abrió ya en 10,200 €, por encima de mi tope'));
      expect(f['radarPuesto'], 1);
      expect(f['radarDe'], 2);
      expect(f['radarSube'], 22.0);
    });

    test('la que tenía señal pero no orden dice que no había hueco', () {
      final f = de('ITX.MC');
      expect(f['causa'], 'sin_hueco');
      expect(f['explicacion'], contains('tenía 5,5 puntos'));
      expect(f['explicacion'], contains('la cartera estaba completa'));
    });

    test('las que no analiza dicen el filtro', () {
      expect(de('IBE.MC')['causa'], 'filtro');
      expect(de('IBE.MC')['titulo'], 'No la analizo: se negocia poco.');
      expect(de('IBE.MC')['explicacion'], contains('necesito 50.000'));
      expect(de('ELE.MC')['titulo'], 'No la analizo: poca historia.');
    });

    test('las que tenía, dentro o fuera de la cartera', () {
      expect(de('TEF.MC')['causa'], 'cogida');
      expect(de('TEF.MC')['titulo'], 'La tenía en la cartera.');
      expect(de('TEF.MC')['impulso'], isNull);
      expect(de('REP.MC')['causa'], 'fuera');
    });

    test('añade lo que decidió el escáner al verla subir', () {
      expect(
          de('SAN.MC')['impulso'],
          'Tampoco la compré por impulso al verla subir: no supera el máximo de ayer (10,020 €); '
          'el volumen no acompaña (1,2 veces lo normal).');
      expect(de('ITX.MC')['impulso'],
          startsWith('Al cierre sí cumplía mis reglas de compra por impulso'));
      expect(r['impulsoAlCierre'], 1);
      expect(
          r['resumen'],
          contains(' 1 cumplía al cierre mis reglas de compra por impulso y no la cogí durante '
              'la sesión.'));
      // Lo que no analizo por liquidez tampoco lo compro por impulso: no se repite el motivo
      expect(de('IBE.MC')['impulso'], isNull);
      expect(de('IBE.MC')['explicacion'],
          endsWith('Por lo mismo tampoco la compro por impulso cuando la veo subir.'));
      // «Ya tengo una orden» no explica la sesión repasada: se quita de los motivos...
      expect(de('ELE.MC')['impulso'],
          'Tampoco la compré por impulso al verla subir: RSI muy alto (84).');
      // ...y la que tenía orden para esa sesión ya explica por qué no entró al momento
      expect(de('BBVA.MC')['impulso'], isNull);
      expect(de('REP.MC')['impulso'], isNull); // el escáner no dijo nada de ella
    });

    test('apunta el motivo que más pesó en cada descarte, suba o caiga', () {
      expect(r['motivos'], {'tendencia_alcista': 1});
      expect(r['motivosCaidas'], {'tendencia_alcista': 1});
    });

    test('hace la misma cuenta con las caídas fuertes', () {
      expect(r['cuentaCaidas'], {'descartada': 1, 'cogida': 1});
      expect(r['resumen'], contains('7 valores subieron un 3 % o más. Tenía 1 en la cartera.'));
      expect(r['resumen'], contains('Se me escaparon 6: 1 la había descartado por puntuación; '));
      expect(r['resumen'],
          contains('De lo que descarté por puntuación, 1 subió con fuerza y 1 cayó con fuerza.'));
      expect(r['resumen'], contains('De lo que tenía en la cartera, 1 cayó un 3 % o más.'));
    });
  });

  group('sin lo guardado la víspera', () {
    Map<String, dynamic> repaso({required double umbral, int huecos = 0, bool conPlan = false}) {
      final series = {
        '^IBEX': serie('^IBEX', delMartes: Vela(martes, 10.0, 10.1, 9.95, 10.05, 1000000)),
        'SAN.MC': serie('SAN.MC', delMartes: sube(10.50)),
      };
      return revisarEscapadas(
        mercado: Mercado.espana,
        simbolos: ['SAN.MC', 'BBVA.MC'],
        leer: (s) => series[s],
        indice: series['^IBEX']!,
        sesion: martes,
        pesos: pesos,
        umbral: umbral,
        retroceso: 0.25,
        liquidezMin: 50000,
        compraAlMomento: true,
        enCartera: const {},
        fueraDeCartera: const {},
        ahora: madrid(15, 18),
        // Un ranking de otro día no vale: se vuelve a calcular con las velas
        rankingPrevio: {
          'fecha': DateTime(2026, 12, 10).millisecondsSinceEpoch,
          'umbral': 9.0,
          'lista': [enRanking('SAN.MC', 8.0)],
        },
        plan: conPlan
            ? {'sesion': martes.millisecondsSinceEpoch, 'huecos': huecos, 'ordenes': const []}
            : null,
      );
    }

    test('una compra hecha esa misma sesión se dice', () {
      final series = {
        '^IBEX': serie('^IBEX', delMartes: Vela(martes, 10.0, 10.1, 9.95, 10.05, 1000000)),
        'SAN.MC': serie('SAN.MC', delMartes: sube(10.50)),
      };
      final r = revisarEscapadas(
        mercado: Mercado.espana,
        simbolos: ['SAN.MC'],
        leer: (s) => series[s],
        indice: series['^IBEX']!,
        sesion: martes,
        pesos: pesos,
        umbral: 4.5,
        retroceso: 0.25,
        liquidezMin: 50000,
        compraAlMomento: true,
        enCartera: {'SAN.MC'},
        fueraDeCartera: const {},
        compradasEnSesion: {'SAN.MC'},
        ahora: madrid(15, 18),
      );
      expect((r['subidas'] as List).single['titulo'], 'La compré esa misma sesión.');
      expect(r['escapadas'], 0);
    });

    test('vuelve a puntuarla con las velas: aquí no llegaba al umbral', () {
      final r = repaso(umbral: 4.5);
      final f = (r['subidas'] as List).single as Map;
      expect(r['conDatos'], 1); // de BBVA no hay nada guardado: ni se cuenta
      expect(r['conRanking'], isFalse);
      expect(f['causa'], 'descartada');
      expect(f['umbral'], 4.5);
      expect(f['punt'] as double, lessThan(4.5));
    });

    test('con señal y sin apunte de órdenes: precio previsto y por qué no entró', () {
      final f = (repaso(umbral: -1)['subidas'] as List).single as Map;
      expect(f['causa'], 'orden');
      expect(f['titulo'], startsWith('Tenía señal a 9,9'));
      expect(f['titulo'], endsWith('y no bajó hasta ahí.'));
    });

    test('con señal y huecos libres que fueron para otras', () {
      final f = (repaso(umbral: -1, conPlan: true, huecos: 2)['subidas'] as List).single as Map;
      expect(f['causa'], 'sin_hueco');
      expect(f['explicacion'],
          contains('los huecos libres fueron para otras con más puntuación'));
    });
  });

  test('lo que se repite en las últimas sesiones', () {
    final a = acumularEscapadas([
      {
        'cuenta': {'descartada': 2, 'filtro': 1},
        'cuentaCaidas': {'descartada': 3},
      },
      {
        'cuenta': {'descartada': 1, 'orden': 1},
        'cuentaCaidas': {'cogida': 1},
      },
    ]);
    expect(a['sesiones'], 2);
    expect(a['subidas'], {'descartada': 3, 'filtro': 1, 'orden': 1});
    expect(a['caidas'], {'descartada': 3, 'cogida': 1});
    expect(a['motivos'], isEmpty); // sesiones guardadas sin el motivo: no rompen la cuenta
  });

  test('los motivos de descarte que más se repiten, con sus subidas y sus caídas', () {
    final a = acumularEscapadas([
      {
        'motivos': {'bajo_mm200': 3, 'tendencia_alcista': 1},
        'motivosCaidas': {'bajo_mm200': 4},
      },
      {
        'motivos': {'bajo_mm200': 1, 'sobrecompra': 1},
        'motivosCaidas': {'mercado_bajista': 2, 'tendencia_alcista': 1},
      },
    ]);
    final filas = motivosQueSeRepiten(a, cuantos: 3);
    expect([for (final f in filas) '${f.condicion} ${f.suben} ${f.caen}'],
        ['bajo_mm200 4 4', 'mercado_bajista 0 2', 'tendencia_alcista 1 1']);
  });

  test('la conclusión de lo que se repite espera a tener casos y compara subidas con caídas', () {
    String de(Map<String, int> sube, Map<String, int> cae) =>
        conclusionDeEscapadas({'sesiones': 30, 'subidas': sube, 'caidas': cae});
    expect(de({}, {}), '');
    expect(de({'filtro': 4}, {'filtro': 2}), ''); // lo que no analizo no entra en la cuenta
    expect(
        de({'descartada': 2, 'cogida': 1}, {'descartada': 3}),
        'De 3 subidas fuertes de valores que analizo, tenía el valor o una señal de compra en 1; '
        'de 3 caídas fuertes, en 0. Aún son pocos casos para sacar una conclusión (hacen falta '
        'al menos 30 de cada).');
    expect(de({'descartada': 60, 'orden': 40}, {'descartada': 90, 'cogida': 10}),
        endsWith('Estoy más veces en las que suben que en las que caen: la puntuación separa '
            'algo las unas de las otras.'));
    expect(de({'descartada': 90, 'fuera': 10}, {'descartada': 60, 'sin_hueco': 40}),
        contains('la puntuación está eligiendo mal'));
    expect(de({'descartada': 90, 'orden': 10}, {'descartada': 88, 'cogida': 12}),
        contains('De 100 subidas fuertes de valores que analizo, tenía el valor o una señal de '
            'compra en 10; de 100 caídas fuertes, en 12. La diferencia no es clara'));
    expect(sesionesRepasadas(1), 'En la última sesión repasada');
    expect(sesionesRepasadas(12, conEn: false), 'últimas 12 sesiones repasadas');
  });

  test('el motivo que más pesa: lo que más resta o lo que más falta', () {
    const p = <String, double>{
      'tendencia_alcista': 2.0,
      'rsi_sano': 1.0,
      'bajo_mm200': -3.0,
      'vela_bajista': -1.5,
      'noticias_positivas': 4.0, // no es técnica: nunca es «lo que faltaba»
    };
    var m = motivoPrincipal({'bajo_mm200': true, 'vela_bajista': true}, p)!;
    expect([m.condicion, m.resta], ['bajo_mm200', true]);
    m = motivoPrincipal({'vela_bajista': true}, p)!;
    expect([m.condicion, m.resta], ['tendencia_alcista', false]); // faltan 2,0; restan 1,5
    m = motivoPrincipal({'tendencia_alcista': true}, p)!;
    expect([m.condicion, m.resta], ['rsi_sano', false]);
    expect(motivoPrincipal({'tendencia_alcista': true, 'rsi_sano': true}, p), isNull);
  });

  test('cada motivo de descarte se contrasta con lo que pasó en el histórico', () {
    Map<String, dynamic> medicion(double sube, double cae, {int dias = 120000}) => {
          'desde': 2005,
          'cualquierDiaSubePct': 6.4,
          'cualquierDiaCaePct': 6.0,
          'motivos': {
            'bajo_mm200': {'dias': dias, 'subePct': sube, 'caePct': cae},
          },
        };
    expect(
        historicoDelMotivo(medicion(8.1, 8.9), 'bajo_mm200'),
        'En el histórico desde 2005, de cada 100 veces que descarté un valor sobre todo por este '
        'motivo (120.000 casos), al día siguiente subió con fuerza 8,1 y cayó con fuerza 8,9; un '
        'día cualquiera, 6,4 y 6,0. Suben y caen con fuerza en la misma proporción que un día '
        'cualquiera: con lo que se sabía la víspera, esta subida no se distinguía de una caída.');
    expect(historicoDelMotivo(medicion(5.0, 9.0), 'bajo_mm200'), endsWith('es un descarte que protege.'));
    expect(historicoDelMotivo(medicion(9.0, 5.0), 'bajo_mm200'), endsWith('es un descarte a revisar.'));
    expect(historicoDelMotivo(medicion(9.0, 5.0, dias: 120), 'bajo_mm200'), ''); // pocos casos
    expect(historicoDelMotivo(medicion(9.0, 5.0), 'sobrecompra'), '');
    expect(historicoDelMotivo(medicion(9.0, 5.0), null), '');
    expect(historicoDelMotivo(null, 'bajo_mm200'), '');
  });

  test('el motivo se nombra según reste o falte', () {
    expect(etiquetaDeMotivo('bajo_mm200', -3.0), 'Bajo media 200');
    expect(etiquetaDeMotivo('tendencia_alcista', 2.0), 'Sin tendencia alcista');
    expect(etiquetaDeMotivo('cruce_mm14_mm50', 1.5), 'Sin cruce 14/50');
    // Si el aprendizaje le ha dado la vuelta al peso, se dice como lo que es ahora
    expect(etiquetaDeMotivo('tendencia_alcista', -0.4), 'Tendencia alcista');
    expect(etiquetaDeMotivo('mercado_bajista', 0.3), 'Le faltaba: Mercado bajista');
  });

  test('la frase sobre si veo venir las subidas se saca de las cifras', () {
    Map<String, dynamic> k(double sube, double cae, double base) => {
          'desde': 2005,
          'subidas': 1000,
          'subidasConSenalPct': sube,
          'caidasConSenalPct': cae,
          'senalPct': base,
        };
    expect(
        fraseDeCaptura(k(4.1, 3.9, 4.0)),
        startsWith('Desde 2005: de cada 100 subidas fuertes, tenía señal de compra la víspera en '
            '4,1; de cada 100 caídas fuertes, en 3,9; y doy señal 4,0 de cada 100 días. Los tres '
            'números son parecidos'));
    expect(fraseDeCaptura(k(8.0, 3.0, 4.0)), contains('algo ven venir'));
    expect(fraseDeCaptura(k(2.0, 3.0, 4.0)), contains('aparecen menos antes de las subidas'));
  });

  group('en el simulador', () {
    late Almacen al;
    late Motor motor;

    setUp(() {
      al = Almacen(Directory.systemTemp.createTempSync('escapadas').path);
      motor = Motor(al);
      al.guardarSerie(serie('^IBEX', delMartes: Vela(martes, 10.0, 10.1, 9.95, 10.05, 1000000)));
      al.guardarSerie(serie('SAN.MC', delMartes: sube(10.50)));
      al.guardarSerie(serie('TEF.MC', delMartes: sube(10.35)));
      al.guardarSerie(serie('BBVA.MC', delMartes: Vela(martes, 10.0, 10.05, 9.98, 10.02, 400000)));
    });

    Cartera carteraConTelefonica() => Cartera(
        capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5)
      ..posiciones.add(Posicion(
        simbolo: 'TEF.MC',
        empresa: 'Telefónica',
        fechaSenal: DateTime(2026, 12, 11),
        fechaEntrada: lunes,
        entrada: 10.0,
        stopInicial: 9.7,
        objetivo: 11.2,
        coste: 2002,
        puntuacion: 6,
        acciones: 200,
        condiciones: const {},
        motivos: const [],
        stop: 9.7,
        ultimoPrecio: 10.0,
      ));

    test('al cerrar la sesión avisa una vez, lo guarda y lo apunta en el diario', () {
      final c = carteraConTelefonica();
      final avisos = motor.probarEscapadas(c, madrid(15, 18));
      expect(avisos.single.tipo, 'escapadas');
      expect(avisos.single.titulo, 'Bolsa española: se me escapó una subida');
      expect(avisos.single.texto, contains('2 valores subieron un 3 % o más. Tenía 1 en la cartera.'));
      expect(avisos.single.texto, contains('Banco Santander +5,0 %: '));
      expect(avisos.single.texto, endsWith('en la pestaña Foco, vista Escapadas.'));
      final guardado = al.leerJson('escapadas_espana')!;
      expect(guardado['sesion'], martes.millisecondsSinceEpoch);
      expect(guardado['total'], 2);
      expect(guardado['escapadas'], 1);
      expect((guardado['ultimas'] as List).single['escapadas'], 1);
      expect(c.diario.first['tipo'], 'escapadas');
      expect(c.diario.first['x'], contains('En la última sesión repasada: de lo que descarté'));
      expect(c.diario.first['x'], contains('Aún son pocos casos para sacar una conclusión'));
      // La misma sesión no se repasa dos veces
      expect(motor.probarEscapadas(c, madrid(15, 19)), isEmpty);
    });

    test('la medición del histórico cuadra: cada día analizado tiene señal o un motivo', () {
      for (final simbolo in ['SAN.MC', 'TEF.MC', 'BBVA.MC', 'ITX.MC']) {
        al.guardarSerie(serie(simbolo, ruido: 0.12)); // días de hasta ±6 %
      }
      final k = medirCaptura({
        'ruta': al.ruta,
        'mercado': 'espana',
        'umbral': 4.5,
        'importe': 2000.0,
        'pesos': pesos,
      });
      expect(k['error'], isNull);
      expect(k['desde'], 2005);
      expect(k['dias'] as int, greaterThan(300));
      expect(k['subidas'] as int, greaterThan(0));
      expect(k['caidas'] as int, greaterThan(0));
      var descartados = 0, subenDescartados = 0.0;
      for (final m in (k['motivos'] as Map).values) {
        descartados += (m as Map)['dias'] as int;
        subenDescartados += (m['subePct'] as double) * (m['dias'] as int) / 100;
        expect(m['subePct'] as double, inInclusiveRange(0, 100));
        expect(m['caePct'] as double, inInclusiveRange(0, 100));
      }
      expect(descartados + (k['senales'] as int), k['dias']);
      // Las subidas fuertes son las que tenían señal más las de lo descartado
      final conSenal = (k['subidasConSenalPct'] as double) * (k['subidas'] as int) / 100;
      expect(conSenal + subenDescartados, closeTo((k['subidas'] as int).toDouble(), 1e-6));
    });

    test('con la sesión abierta repasa la anterior, y la de hoy cuando cierra', () {
      final c = carteraConTelefonica();
      // Martes a las 11: la última sesión cerrada es la del lunes, en la que nadie subió
      expect(motor.probarEscapadas(c, madrid(15, 11)), isEmpty);
      expect(al.leerJson('escapadas_espana')!['sesion'], lunes.millisecondsSinceEpoch);
      expect(al.leerJson('escapadas_espana')!['total'], 0);
      // Al cierre del martes, la del martes; y se acumulan las dos
      final avisos = motor.probarEscapadas(c, madrid(15, 18));
      expect(avisos.single.tipo, 'escapadas');
      final guardado = al.leerJson('escapadas_espana')!;
      expect(guardado['sesion'], martes.millisecondsSinceEpoch);
      expect(guardado['ultimas'], hasLength(2));
    });

    /// Lo que deja el repaso diario del histórico, con el motivo de la subida de Santander.
    void guardarMedicion() {
      final santander = (al.leerJson('escapadas_espana')!['subidas'] as List)
          .firstWhere((f) => f['simbolo'] == 'SAN.MC') as Map;
      al.guardarJson('entrenamiento_auto', {
        'captura': {
          'espana': {
            'desde': 2005,
            'subidas': 27312,
            'subidasConSenalPct': 9.4,
            'caidasConSenalPct': 8.1,
            'senalPct': 13.9,
            'cualquierDiaSubePct': 6.4,
            'cualquierDiaCaePct': 6.0,
            'motivos': {
              if (santander['motivo'] != null)
                santander['motivo'] as String: {'dias': 180138, 'subePct': 8.48, 'caePct': 8.22},
            },
          },
        },
      });
    }

    testWidgets('la vista Escapadas enseña el repaso guardado y el detalle de cada subida',
        (tester) async {
      final c = carteraConTelefonica();
      motor.probarEscapadas(c, madrid(15, 18));
      guardarMedicion();
      tester.view.physicalSize = const Size(1080, 4800);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: VistaEscapadas(almacen: al, cartera: c))));
      expect(find.text('BOLSA ESPAÑOLA · SESIÓN DEL 15/12/2026'), findsOneWidget);
      expect(find.text('Banco Santander'), findsOneWidget);
      expect(find.text('+5,0 %'), findsOneWidget);
      expect(find.textContaining('Las tenía: Telefónica +3,5 %'), findsOneWidget);
      expect(find.text('Lo que se repite · última sesión repasada'), findsOneWidget);
      expect(find.text('¿Veo venir las subidas fuertes?'), findsOneWidget);
      expect(find.textContaining('tenía señal de compra la víspera en 9,4'), findsOneWidget);
      // Al abrir la tarjeta sale la explicación y el botón del gráfico
      await tester.tap(find.text('Banco Santander'));
      await tester.pumpAndSettle();
      expect(find.text('Ver gráfico y noticias'), findsOneWidget);
      final guardado = (al.leerJson('escapadas_espana')!['subidas'] as List)
          .firstWhere((f) => f['simbolo'] == 'SAN.MC') as Map;
      expect(find.text('${guardado['explicacion']}'), findsOneWidget);
      if (guardado['motivo'] != null) {
        expect(find.textContaining('En el histórico desde 2005, de cada 100 veces'), findsOneWidget);
        expect(find.text('Por qué las descarté'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('las cinco vistas de Foco caben en un móvil estrecho y Escapadas se abre',
        (tester) async {
      final c = carteraConTelefonica();
      motor.probarEscapadas(c, madrid(15, 18));
      tester.view.physicalSize = const Size(640, 2400); // 320 puntos de ancho
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PantallaFoco(almacen: al, cartera: c))));
      for (final vista in ['Noticias', 'Radar', 'Escáner', 'Escapadas', 'Ranking']) {
        expect(find.text(vista), findsOneWidget);
      }
      await tester.tap(find.text('Escapadas'));
      await tester.pumpAndSettle();
      expect(find.text('Banco Santander'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
