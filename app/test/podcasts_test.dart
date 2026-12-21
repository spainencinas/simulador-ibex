// Podcasts de bolsa: lectura de los canales, valores que nombra cada episodio, medición
// de lo que pasó después y revisión mensual de podcasts nuevos.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/noticias/podcasts.dart';
import 'package:simulador_ibex/simulador/modelos.dart';
import 'package:simulador_ibex/simulador/motor.dart';
import 'package:simulador_ibex/ui/foco.dart' show PantallaFoco;
import 'package:simulador_ibex/ui/podcasts.dart';

const _dias = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _meses = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Fecha como la escriben los canales: "Tue, 15 Dec 2026 07:10:00 GMT".
String rfc(DateTime t) {
  final u = t.toUtc();
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${_dias[u.weekday - 1]}, ${dos(u.day)} ${_meses[u.month - 1]} ${u.year} '
      '${dos(u.hour)}:${dos(u.minute)}:00 GMT';
}

class Ep {
  final String titulo, notas;
  final DateTime fecha;
  final String duracion;
  const Ep(this.titulo, this.fecha, {this.notas = '', this.duracion = '25:30'});
}

String canal(List<Ep> eps, {String idioma = 'es'}) => '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:content="http://purl.org/rss/1.0/modules/content/">
<channel><title>Canal de prueba</title><language>$idioma</language><link>https://ejemplo.test</link>
${eps.map((e) => '<item><title>${e.titulo}</title><description><![CDATA[${e.notas}]]></description>'
            '<pubDate>${rfc(e.fecha)}</pubDate><itunes:duration>${e.duracion}</itunes:duration>'
            '<link>https://ejemplo.test/${e.fecha.millisecondsSinceEpoch}</link>'
            '<enclosure url="https://ejemplo.test/${e.fecha.millisecondsSinceEpoch}.mp3" length="1" type="audio/mpeg"/></item>').join('\n')}
</channel></rss>''';

const prueba = Podcast('prueba', 'Podcast de prueba', 'Autor', 'https://ejemplo.test/canal.xml',
    idioma: 'es', diario: true);

/// Sesiones de lunes a viernes hasta [fin], con el cierre que diga [cierre] (posición 0 =
/// la más antigua).
Serie serie(String simbolo, DateTime fin, int n, double Function(DateTime dia) cierre) {
  final fechas = <DateTime>[];
  var d = DateTime(fin.year, fin.month, fin.day);
  while (fechas.length < n) {
    if (d.weekday <= 5) fechas.add(d);
    d = DateTime(d.year, d.month, d.day - 1);
  }
  final velas = [
    for (final f in fechas.reversed)
      Vela(f, cierre(f), cierre(f) * 1.002, cierre(f) * 0.998, cierre(f), 500000)
  ];
  return Serie(simbolo, velas, const []);
}

void main() {
  final lunes = DateTime.utc(2026, 11, 2, 9); // 10:00 en Madrid, con la bolsa abierta

  group('lectura de un canal', () {
    const pie = '<p>Síguenos en Instagram y escúchanos en Apple Podcasts.</p>'
        '<p>Patrocinado por Banco Santander.</p><p>Esto no es una recomendación de inversión.</p>';
    final eps = [
      Ep('Repsol e Indra en las claves de la semana', lunes,
          notas: '<p>Repasamos los resultados de Iberdrola.</p>$pie', duracion: '01:02:03'),
      Ep('Cómo afecta la inflación a tu cartera', lunes.subtract(const Duration(days: 1)), notas: pie),
      Ep('¿Está cara Nvidia?', lunes.subtract(const Duration(days: 2)),
          notas: '<p>Hablamos de Nvidia y de AMD.</p>$pie', duracion: '1800'),
      Ep('Entrevista a un gestor', lunes.subtract(const Duration(days: 3)), notas: pie),
      Ep('Consultorio de bolsa', lunes.subtract(const Duration(days: 4)),
          notas: '<p>Preguntas sobre Telefónica | Inditex | ACS constructora</p>$pie'),
      Ep('Fondos indexados', lunes.subtract(const Duration(days: 5)), notas: pie),
    ];

    test('saca los valores del título y de las notas, sin lo que se repite en todos', () {
      final r = interpretarPodcast(canal(eps), prueba);
      expect(r, hasLength(6));
      expect(r[0].enTitulo, ['IDR.MC', 'REP.MC']);
      expect(r[0].enNotas, ['IBE.MC']); // el patrocinador (Santander) se repite: fuera
      expect(r[0].valores, ['IDR.MC', 'REP.MC', 'IBE.MC']);
      expect(r[0].duracion, 3723);
      expect(r[0].fecha.toUtc(), lunes);
      expect(r[0].enlace, 'https://ejemplo.test/${lunes.millisecondsSinceEpoch}');
      expect(r[0].notas, 'Repasamos los resultados de Iberdrola.');
      // «Apple Podcasts» e «Instagram» no son hablar de Apple ni de Meta
      expect(r[1].valores, isEmpty);
      expect(r[1].notas, isEmpty);
      expect(r[2].enTitulo, ['NVDA']);
      expect(r[2].enNotas, ['AMD']);
      expect(r[2].duracion, 1800);
      expect(r[4].enNotas, ['ACS.MC', 'ITX.MC', 'TEF.MC']);
    });

    test('entiende un canal cortado a medias: se queda con los episodios enteros', () {
      final texto = canal(eps);
      final corte = texto.indexOf('Entrevista a un gestor') + 30;
      final r = interpretarPodcast(texto.substring(0, corte), prueba);
      expect(r, hasLength(3));
      expect(r.last.enTitulo, ['NVDA']);
      expect(() => interpretarPodcast('<html>esto no es un canal', prueba), throwsFormatException);
    });

    test('las notas se parten en frases y líneas, sin enlaces', () {
      expect(
          segmentosDeNotas('<p>Hoy: Repsol. Mañana, Indra.</p>Más en https://ejemplo.test/x '
              '<br/>📈 Suscríbete | Aviso legal'),
          ['Hoy:', 'Repsol.', 'Mañana, Indra.', 'Más en', 'Suscríbete', 'Aviso legal']);
      // Con un solo episodio a la vista no se puede saber qué se repite: no se quita nada
      expect(quitarRepetido([
        ['Hablamos de Repsol.', 'Síguenos en Instagram']
      ]), ['Hablamos de Repsol. Síguenos en']);
      // Las frases que no acaban en un signo se separan con un punto
      expect(quitarRepetido([
        ['Telefónica', 'Inditex', '¿Y ACS?', 'Al final']
      ]), ['Telefónica. Inditex. ¿Y ACS? Al final']);
    });

    test('el idioma del canal sale de su cabecera', () {
      expect(idiomaDelCanal(canal(eps)), 'es');
      expect(idiomaDelCanal(canal(eps, idioma: 'en-US')), 'en');
      expect(idiomaDelCanal('<rss><channel><title>x</title></channel></rss>'), '');
    });

    test('la descarga se corta al llegar al tope y se entiende lo que ha llegado', () async {
      final muchos = [
        for (var k = 0; k < 400; k++)
          Ep('Episodio $k sobre Repsol', lunes.subtract(Duration(hours: k)),
              notas: '<p>${'Texto de relleno del episodio $k. ' * 12}</p>')
      ];
      final bytes = utf8.encode(canal(muchos));
      expect(bytes.length, greaterThan(200000));
      var enviados = 0;
      final cliente = MockClient.streaming((peticion, _) async {
        expect(peticion.headers['If-None-Match'], '"v1"');
        Stream<List<int>> trozos() async* {
          for (var a = 0; a < bytes.length; a += 8000) {
            enviados = a + 8000;
            yield bytes.sublist(a, a + 8000 > bytes.length ? bytes.length : a + 8000);
          }
        }

        return http.StreamedResponse(trozos(), 200, headers: {'etag': '"v2"'});
      });
      final r = await leerPodcast(prueba, cliente: cliente, etag: '"v1"', maxBytes: 40000);
      expect(r.bytes, inInclusiveRange(40000, 64000));
      expect(enviados, lessThan(120000)); // no se ha bajado el canal entero
      expect(r.episodios.length, inInclusiveRange(20, 40));
      expect(r.episodios.first.enTitulo, ['REP.MC']);
      expect(r.etag, '"v2"');
      expect(r.idioma, 'es');

      final sinCambios = await leerPodcast(prueba,
          cliente: MockClient((_) async => http.Response('', 304)), etag: '"v2"');
      expect(sinCambios.sinCambios, isTrue);
      expect(sinCambios.etag, '"v2"');
      await expectLater(
          leerPodcast(prueba, cliente: MockClient((_) async => http.Response('no', 404))),
          throwsException);
    });
  });

  group('lo que pasó después', () {
    test('la sesión de referencia es la primera que cierra con el episodio ya publicado', () {
      DateTime ref(String s, DateTime t) => Escucha.diaDeReferencia(s, t);
      expect(ref('REP.MC', DateTime.utc(2026, 11, 2, 9)), DateTime(2026, 11, 2)); // 10:00 Madrid
      expect(ref('REP.MC', DateTime.utc(2026, 11, 2, 17)), DateTime(2026, 11, 3)); // 18:00 Madrid
      expect(ref('NVDA', DateTime.utc(2026, 11, 2, 20)), DateTime(2026, 11, 2)); // 15:00 Nueva York
      expect(ref('NVDA', DateTime.utc(2026, 11, 2, 21, 30)), DateTime(2026, 11, 3)); // 16:30
    });

    test('el exceso descuenta lo que el valor ya venía haciendo', () {
      final fin = DateTime(2026, 12, 11);
      final dias = <DateTime, int>{};
      final indice = serie('^IBEX', fin, 320, (_) => 100.0);
      for (var k = 0; k < indice.velas.length; k++) {
        dias[indice.velas[k].fecha] = k;
      }
      // Un valor que sube un 0,1 % cada sesión: a 20 sesiones bate al índice un 2 % siempre
      final constante = serie('SAN.MC', fin, 320, (d) => 10 * _potencia(1.001, dias[d]!));
      expect(excesoSobreLoNormal(constante, indice, 280, 20), closeTo(0, 0.01));
      // El mismo, con un salto del 5 % justo después: eso sí es fuera de lo normal
      final conSalto =
          serie('SAN.MC', fin, 320, (d) => 10 * _potencia(1.001, dias[d]!) * (dias[d]! > 280 ? 1.05 : 1));
      expect(excesoSobreLoNormal(conSalto, indice, 280, 20), closeTo(5.1, 0.15));
      expect(excesoSobreLoNormal(conSalto, indice, 310, 20), isNull); // aún no han pasado 20
      // Un salto imposible es un error de datos: no se mide
      final roto = serie('SAN.MC', fin, 320, (d) => dias[d]! > 280 ? 30.0 : 10.0);
      expect(excesoSobreLoNormal(roto, indice, 280, 5), isNull);
    });

    test('a las 5 y a las 20 sesiones se mide cada mención y el podcast va teniendo historial',
        () async {
      final al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
      final fin = DateTime(2026, 12, 11);
      final referencia = DateTime(2026, 11, 2);
      al.guardarSerie(serie('^IBEX', fin, 320, (_) => 100.0));
      // Repsol: plana, y un 1 % diario en las cinco sesiones siguientes a la mención
      al.guardarSerie(serie('REP.MC', fin, 320, (d) {
        var sesiones = 0;
        for (var x = referencia; x.isBefore(d); x = DateTime(x.year, x.month, x.day + 1)) {
          if (x.weekday <= 5) sesiones++;
        }
        return 10 * _potencia(1.01, sesiones > 5 ? 5 : sesiones);
      }));
      final escucha = Escucha(al);
      final contenido = {
        'prueba': canal([
          Ep('Repsol, a examen', lunes),
          Ep('Repsol otra vez, el mismo día', lunes.add(const Duration(hours: 2))),
          Ep('Mercados hoy', lunes.subtract(const Duration(days: 1))),
        ])
      };

      // El día de la mención: se apunta (una vez, aunque salga en dos episodios)
      final r1 = await escucha.ciclo(
          ahora: DateTime.utc(2026, 11, 2, 19), lista: const [prueba], canalesDePrueba: contenido);
      expect(r1.nuevos.map((e) => e.titulo),
          ['Repsol otra vez, el mismo día', 'Repsol, a examen', 'Mercados hoy']);
      expect(r1.leidos, 1);
      expect(r1.nombres, {'prueba': 'Podcast de prueba'});
      var j = al.leerJson('podcasts')!;
      expect(j['sucesos'], hasLength(1));
      expect((j['sucesos'] as List).single['s'], 'REP.MC');
      expect((j['sucesos'] as List).single['t'], true);
      expect(Escucha.masNombrados(Escucha.episodiosDe(j), DateTime.utc(2026, 11, 2, 19)).single.key,
          'REP.MC');

      // Al volver a leer lo mismo no hay nada nuevo
      final r2 = await escucha.ciclo(
          ahora: DateTime.utc(2026, 11, 2, 20), lista: const [prueba], canalesDePrueba: contenido);
      expect(r2.nuevos, isEmpty);
      expect(al.leerJson('podcasts')!['sucesos'], hasLength(1));

      // Seis sesiones después: medido a 5 (+5,1 % frente al índice)
      final r3 = await escucha.ciclo(ahora: DateTime.utc(2026, 11, 10, 19), soloSeguir: true);
      expect(r3.lecciones, isEmpty);
      j = al.leerJson('podcasts')!;
      var h = Escucha.historialDe(j);
      expect(h['prueba']!.n5, 1);
      expect(h['prueba']!.media5, closeTo(5.1, 0.02));
      expect(h['_todos']!.n5, 1);
      expect(h['_espana']!.favor5, 1);
      expect(h['prueba']!.n20, 0);
      expect(Escucha.fraseDeLoMedido(h['_todos']),
          'Desde que sigo los podcasts: 1 mención medida a 5 sesiones, con +5,1 % de media frente al '
          'índice y a lo normal del valor (a favor el 100 % de las veces). A 20 sesiones todavía no '
          'hay ningún caso medido.');

      // Pasadas 20 sesiones: medido del todo, lección para el diario y fuera de la lista
      final r4 = await escucha.ciclo(ahora: DateTime.utc(2026, 12, 11, 19), soloSeguir: true);
      expect(r4.lecciones.single,
          'Repsol: «prueba» lo nombró el 2/11; 20 sesiones después ha hecho +5,1 % frente a su '
          'índice y a lo que venía haciendo.');
      j = al.leerJson('podcasts')!;
      h = Escucha.historialDe(j);
      expect(h['prueba']!.n20, 1);
      expect(h['prueba']!.media20, closeTo(5.1, 0.02));
      expect(j['sucesos'], isEmpty);
      // Los episodios de hace más de tres semanas ya no se guardan
      expect(j['episodios'], isEmpty);
    });
  });

  group('en el simulador', () {
    late Almacen al;
    late Motor motor;
    setUp(() {
      al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
      motor = Motor(al);
    });

    Cartera carteraConRepsol() =>
        Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5)
          ..posiciones.add(Posicion(
            simbolo: 'REP.MC',
            empresa: 'Repsol',
            fechaSenal: DateTime(2026, 10, 29),
            fechaEntrada: DateTime(2026, 10, 30),
            entrada: 14.0,
            stopInicial: 13.4,
            objetivo: 16.4,
            coste: 1401,
            puntuacion: 6,
            acciones: 100,
            condiciones: const {},
            motivos: const [],
            stop: 13.4,
            ultimoPrecio: 14.0,
          ));

    test('avisa cuando un podcast habla de un valor de la cartera, una vez al día', () async {
      final c = carteraConRepsol();
      final id = podcasts.first.id;
      final ahora = DateTime.utc(2026, 11, 2, 12);
      final avisos = await motor.probarPodcasts(c, ahora, {
        id: canal([
          Ep('Repsol presenta resultados', lunes),
          Ep('¿Qué hacemos con Nvidia?', lunes.subtract(const Duration(hours: 3))),
        ])
      });
      expect(avisos.single.tipo, 'podcasts');
      expect(avisos.single.titulo, 'Podcasts: hablan de Repsol');
      expect(avisos.single.texto,
          startsWith('Repsol: «Repsol presenta resultados» (${podcasts.first.nombre}).'));
      expect(avisos.single.texto, contains('no el audio'));
      // Nvidia no está en la cartera: sale en la vista, no en el aviso
      expect(Escucha(al).episodios().map((e) => e.valores), [
        ['REP.MC'],
        ['NVDA']
      ]);

      // Otro episodio sobre Repsol el mismo día: se guarda, pero no vuelve a avisar
      final masTarde = await motor.probarPodcasts(c, ahora.add(const Duration(hours: 2)), {
        id: canal([Ep('Repsol: qué dicen los analistas', lunes.add(const Duration(hours: 4)))])
      });
      expect(masTarde, isEmpty);
      expect(Escucha(al).episodios(), hasLength(3));
      // Al día siguiente, sí
      final manana = await motor.probarPodcasts(c, ahora.add(const Duration(days: 1)), {
        id: canal([Ep('Repsol y el precio del crudo', lunes.add(const Duration(hours: 23)))])
      });
      expect(manana.single.titulo, 'Podcasts: hablan de Repsol');
      expect(manana.single.texto, startsWith('Repsol: «Repsol y el precio del crudo»'));
    });

    test('sin nada en la cartera no avisa, pero lo guarda', () async {
      final c = Cartera(capitalInicial: 10000, importePorOperacion: 2000, maxOperaciones: 5);
      final avisos = await motor.probarPodcasts(
          c, DateTime.utc(2026, 11, 2, 12), {podcasts.first.id: canal([Ep('Repsol sube', lunes)])});
      expect(avisos, isEmpty);
      expect(Escucha(al).episodios(), hasLength(1));
    });

    testWidgets('la vista Podcasts enseña lo aprendido, los episodios y los podcasts que lee',
        (tester) async {
      final c = carteraConRepsol();
      final ahora = DateTime.now();
      await tester.runAsync(() => motor.probarPodcasts(c, ahora, {
            podcasts.first.id: canal([
              Ep('Repsol presenta resultados', ahora.subtract(const Duration(hours: 2)),
                  notas: '<p>También hablamos de Iberdrola.</p>'),
              Ep('Semana de bancos centrales', ahora.subtract(const Duration(hours: 5))),
            ])
          }));
      tester.view.physicalSize = const Size(1080, 90000); // todo de una vez
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: VistaPodcasts(almacen: al, cartera: c))));
      expect(find.textContaining('Cada día leo los canales de ${podcasts.length} podcasts'),
          findsOneWidget);
      expect(find.text('Lo que he aprendido de los podcasts'), findsOneWidget);
      expect(find.textContaining('71.475 veces'), findsOneWidget);
      expect(find.text('HABLAN DE LO QUE TIENES O VAS A COMPRAR'), findsOneWidget);
      expect(find.text('Repsol presenta resultados'), findsNWidgets(2));
      expect(find.text('Repsol · 1'), findsOneWidget);
      expect(find.textContaining('Y 1 episodio más de estos 3 días'), findsOneWidget);
      expect(find.text('PODCASTS QUE LEO (1 DE ${podcasts.length} LEÍDOS)'), findsOneWidget);
      expect(find.textContaining('La primera revisión la hago en el próximo análisis.'),
          findsOneWidget);
      expect(find.text(podcasts.last.nombre), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('las vistas de Foco caben en un móvil estrecho y Podcasts se abre',
        (tester) async {
      final c = carteraConRepsol();
      tester.view.physicalSize = const Size(640, 2400); // 320 puntos de ancho
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PantallaFoco(almacen: al, cartera: c))));
      for (final vista in [
        'Noticias', 'Podcasts', 'Vídeos', 'Radar', 'Escáner', 'Escapadas', 'Ranking'
      ]) {
        expect(find.text(vista), findsOneWidget);
      }
      await tester.tap(find.text('Podcasts'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que he aprendido de los podcasts'), findsOneWidget);
      // Tocar la que ya está elegida no la quita
      await tester.tap(find.text('Podcasts'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que he aprendido de los podcasts'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('revisión mensual de podcasts nuevos', () {
    final ahora = DateTime.utc(2027, 1, 20, 10);
    Ep ep(String t, int diasAtras, {String notas = ''}) =>
        Ep(t, ahora.subtract(Duration(days: diasAtras, hours: 3)), notas: notas);

    test('se queda con los que están activos, en español o inglés y hablan de varios valores',
        () {
      String? motivo(List<Ep> eps, {String? idioma = 'es'}) =>
          motivoParaNoSeguir(interpretarPodcast(canal(eps), prueba), ahora, idioma: idioma);
      final bueno = [
        ep('Repsol tras los resultados', 1),
        ep('Las cuentas de Iberdrola', 3),
        ep('Semana de bancos centrales', 5),
        ep('Inditex y el consumo', 8),
        ep('Lo que viene en 2027', 12),
      ];
      expect(motivo(bueno), isNull);
      // El idioma: el del canal si es español o inglés; el de la lista si no lo dice
      expect(idiomaDePodcast('', 'es'), 'es');
      expect(idiomaDePodcast('en', 'es'), 'en');
      expect(idiomaDePodcast('fr', 'es'), isNull);
      expect(motivo(bueno, idioma: null), 'idioma');
      // En inglés hay cientos y se pide más: cuatro episodios y seis valores distintos
      expect(motivo(bueno, idioma: 'en'), 'valores');
      final enIngles = [
        ep('Nvidia and AMD after earnings', 1),
        ep('Tesla after the deliveries', 4),
        ep('Apple and Microsoft at the top', 7),
        ep('Broadcom and the AI trade', 10),
        ep('What the Fed means for stocks', 13),
      ];
      expect(motivo(enIngles, idioma: 'en'), isNull);
      expect(motivo(enIngles.sublist(1), idioma: 'en'), 'valores'); // solo cuatro valores
      // Nombrar siempre a la misma empresa no es hablar de bolsa
      expect(motivo([for (var k = 1; k <= 6; k++) ep('Repsol, día $k', k)]), 'valores');
      expect(motivo([ep('Repsol', 40), ep('Iberdrola', 50), ep('Inditex', 60)]), 'parado');
      expect(motivo([ep('Ahorro', 1), ep('Hipotecas', 2), ep('Repsol', 3), ep('Fondos', 4)]),
          'valores');
      expect(fraseDeMotivo('valores', 1), '1 no habla lo bastante de los valores que sigo');
      expect(fraseDeMotivo('parado', 3), '3 no publican desde hace un mes');
      // Treinta episodios en día y medio: lo hace una máquina
      expect(
          motivo([
            for (var k = 0; k < 32; k++)
              Ep('Repsol, parte $k', ahora.subtract(Duration(hours: k)))
          ]),
          'maquina');
      expect(publicaADiario(interpretarPodcast(canal(bueno), prueba), ahora), isFalse);
      expect(
          publicaADiario(
              interpretarPodcast(canal([for (var k = 0; k < 9; k++) ep('Bolsa $k', k)]), prueba), ahora),
          isTrue);
    });

    test('mira las listas, lee los que no conocía y empieza a seguir los que lo merecen',
        () async {
      final al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
      final conocida = revisadosEnLaInvestigacion.first;
      final listas = {
        'es/1412': [conocida, 111, 222],
        'es/1490': [333],
        'us/1412': [444],
        'us/1490': <int>[],
      };
      final canales = {
        'https://nuevo.test/111.xml': canal([
          ep('Repsol tras los resultados', 1),
          ep('Las cuentas de Iberdrola', 2),
          ep('Semana de bancos centrales', 3),
          ep('Inditex y el consumo', 5),
          ep('Telefónica, a examen', 6),
          ep('Lo que viene en 2027', 9),
        ]),
        'https://nuevo.test/222.xml': canal([ep('Repsol', 1), ep('Iberdrola', 2), ep('Inditex', 3)],
            idioma: 'fr'),
        'https://nuevo.test/333.xml': canal([ep('Repsol', 70), ep('Iberdrola', 80), ep('Inditex', 90)]),
        'https://nuevo.test/444.xml': canal([
          ep('Nvidia and AMD after earnings', 1),
          ep('Tesla after the deliveries', 4),
          ep('Apple and Microsoft at the top', 7),
          ep('Broadcom and the AI trade', 10),
          ep('What the Fed means for stocks', 13),
        ], idioma: 'en'),
      };
      final pedidas = <String>[];
      final cliente = MockClient((peticion) async {
        final u = peticion.url.toString();
        pedidas.add(u);
        http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);
        for (final l in listas.entries) {
          final partes = l.key.split('/');
          if (u.contains('/${partes[0]}/rss/toppodcasts/') && u.contains('genre=${partes[1]}/')) {
            return json({
              'feed': {
                'entry': [
                  for (final id in l.value)
                    {
                      'id': {
                        'attributes': {'im:id': '$id'}
                      }
                    }
                ]
              }
            });
          }
        }
        if (u.contains('/lookup')) {
          final pedidasAhora = (peticion.url.queryParameters['id'] ?? '').split(',');
          return json({
            'results': [
              for (final id in [111, 222, 333, 444])
                if (pedidasAhora.contains('$id'))
                {
                  'collectionId': id,
                  'collectionName': id == 111 ? 'Bolsa Nueva' : (id == 444 ? 'Stocks Daily' : 'Otro $id'),
                  'artistName': 'Autor $id',
                  'feedUrl': 'https://nuevo.test/$id.xml',
                }
            ]
          });
        }
        final c = canales[u];
        return c == null ? http.Response('no', 404) : http.Response.bytes(utf8.encode(c), 200);
      });
      final escucha = Escucha(al);

      // La primera revisión, en el primer ciclo con red
      expect(Escucha.proximaRevision(const {}), isNull);
      final r1 = await escucha.ciclo(ahora: ahora, lista: const [], cliente: cliente);
      expect(pedidas.where((u) => u.contains('toppodcasts')), hasLength(4));
      // A Apple solo se le pregunta por las fichas que no se conocían
      final consulta = pedidas.singleWhere((u) => u.contains('/lookup'));
      expect(consulta, isNot(contains('$conocida')));
      for (final id in [111, 222, 333, 444]) {
        expect(consulta, contains('$id'));
      }
      expect(r1.descubiertos.map((p) => '${p.id} ${p.nombre} ${p.idioma} ${p.diario}'),
          ['apple_111 Bolsa Nueva es true', 'apple_444 Stocks Daily en false']);
      expect(
          r1.revision,
          'Revisión mensual de podcasts: he mirado 4 que no conocía en las listas de los más '
          'escuchados (España y Estados Unidos). Empiezo a seguir 2: Bolsa Nueva, Stocks Daily. '
          'Los demás: 1 no está en español ni en inglés; 1 no publica desde hace un mes.');
      // Y en el mismo ciclo ya lee sus episodios
      expect(r1.leidos, 2);
      expect(r1.nuevos.map((e) => e.titulo),
          containsAll(['Repsol tras los resultados', 'Nvidia and AMD after earnings']));
      var j = al.leerJson('podcasts')!;
      expect(Escucha.halladosDe(j).map((p) => p.id), ['apple_111', 'apple_444']);
      expect(Escucha.podcastsDe(j), hasLength(fuentesDeEscucha.length + 2));
      expect((j['descartados'] as Map).keys, containsAll(['222', '333']));
      expect(j['revisionEnCurso'], isNull);
      expect(j['revisionResumen'], r1.revision);
      expect(Escucha.proximaRevision(j), ahora.toLocal().add(const Duration(days: 30)));
      expect(fraseDelArchivo(Escucha.halladosDe(j).first), startsWith('Lo encontré yo'));

      // Hasta dentro de un mes no se vuelve a mirar
      pedidas.clear();
      final r1b = await escucha.ciclo(
          ahora: ahora.add(const Duration(days: 10)), lista: const [], cliente: cliente);
      expect(pedidas.where((u) => u.contains('apple.com')), isEmpty);
      expect(r1b.revision, isNull);
      expect(r1b.descubiertos, isEmpty);

      // Al mes siguiente no hay nada nuevo en las listas
      pedidas.clear();
      final r2 = await escucha.ciclo(
          ahora: ahora.add(const Duration(days: 31)), lista: const [], cliente: cliente);
      expect(pedidas.where((u) => u.contains('/lookup')), isEmpty);
      expect(r2.descubiertos, isEmpty);
      expect(r2.revision, startsWith('Revisión mensual de podcasts: no hay ninguno nuevo'));

      // Y al otro, los que hallé llevan dos meses sin publicar: se dejan de seguir (y
      // no se vuelven a mirar enseguida aunque sigan en las listas)
      pedidas.clear();
      final r3 = await escucha.ciclo(
          ahora: ahora.add(const Duration(days: 75)), lista: const [], cliente: cliente);
      expect(r3.retirados, ['Bolsa Nueva', 'Stocks Daily']);
      expect(r3.descubiertos, isEmpty);
      expect(pedidas.where((u) => u.contains('/lookup')), isEmpty);
      final j3 = al.leerJson('podcasts')!;
      expect(Escucha.halladosDe(j3), isEmpty);
      expect((j3['descartados'] as Map).keys, containsAll(['111', '444']));
    });

    test('mira cuatro por pasada y añade como mucho seis al mes; el resto, al siguiente',
        () async {
      final al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
      final fichas = [for (var k = 1; k <= 8; k++) 900 + k];
      var hoy = ahora;
      // Todos publican lo mismo: cuatro episodios recientes que nombran valores que sigo
      String suCanal() => canal([
            Ep('Repsol tras los resultados', hoy.subtract(const Duration(days: 1))),
            Ep('Las cuentas de Iberdrola', hoy.subtract(const Duration(days: 2))),
            Ep('Inditex y el consumo', hoy.subtract(const Duration(days: 3))),
            Ep('Telefónica, a examen', hoy.subtract(const Duration(days: 5))),
          ]);
      final cliente = MockClient((peticion) async {
        final u = peticion.url.toString();
        http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);
        if (u.contains('toppodcasts')) {
          final esta = u.contains('/es/') && u.contains('genre=1412/');
          return json({
            'feed': {
              'entry': [
                if (esta)
                  for (final id in fichas)
                    {
                      'id': {
                        'attributes': {'im:id': '$id'}
                      }
                    }
              ]
            }
          });
        }
        if (u.contains('/lookup')) {
          final pedidas = (peticion.url.queryParameters['id'] ?? '').split(',');
          return json({
            'results': [
              for (final id in fichas)
                if (pedidas.contains('$id'))
                  {
                    'collectionId': id,
                    'collectionName': 'Nuevo $id',
                    'artistName': 'Autor',
                    'feedUrl': 'https://nuevo.test/$id.xml',
                  }
            ]
          });
        }
        return http.Response.bytes(utf8.encode(suCanal()), 200);
      });
      final escucha = Escucha(al);

      final r1 = await escucha.ciclo(ahora: hoy, lista: const [], cliente: cliente);
      expect(r1.revision, isNull); // aún quedan por mirar
      expect(r1.descubiertos, hasLength(4));
      expect((al.leerJson('podcasts')!['revisionEnCurso'] as Map)['cola'], hasLength(4));

      hoy = ahora.add(const Duration(hours: 1));
      final r2 = await escucha.ciclo(ahora: hoy, lista: const [], cliente: cliente);
      expect(r2.descubiertos, hasLength(2));
      expect(r2.revision, contains('he mirado 8 que no conocía'));
      expect(r2.revision, contains('Empiezo a seguir 6: Nuevo 901, Nuevo 902'));
      expect(
          r2.revision,
          endsWith('Los demás: 2 valen, pero ya no caben más este mes (los miro en la próxima '
              'revisión).'));
      final j = al.leerJson('podcasts')!;
      expect(Escucha.halladosDe(j), hasLength(Escucha.maxAnadidos));
      expect(j['descartados'], isEmpty);
      expect(j['revisionEnCurso'], isNull);

      // Al mes siguiente les toca a los dos que se quedaron fuera
      hoy = ahora.add(const Duration(days: 31));
      final r3 = await escucha.ciclo(ahora: hoy, lista: const [], cliente: cliente);
      expect(r3.descubiertos.map((p) => p.id), ['apple_907', 'apple_908']);
      expect(r3.revision, contains('he mirado 2 que no conocía'));
      expect(Escucha.halladosDe(al.leerJson('podcasts')!), hasLength(8));
    });

    test('si Apple no contesta, lo vuelve a intentar al día siguiente sin romper nada', () async {
      final al = Almacen(Directory.systemTemp.createTempSync('podcasts').path);
      var llamadas = 0;
      final cliente = MockClient((_) async {
        llamadas++;
        return http.Response('fuera de servicio', 503);
      });
      final escucha = Escucha(al);
      final r = await escucha.ciclo(ahora: ahora, lista: const [], cliente: cliente);
      expect(r.revision, isNull);
      expect(llamadas, 1);
      final j = al.leerJson('podcasts')!;
      expect(j['revisionError'], contains('503'));
      // Una hora después no insiste; al día siguiente, sí
      await escucha.ciclo(
          ahora: ahora.add(const Duration(hours: 1)), lista: const [], cliente: cliente);
      expect(llamadas, 1);
      await escucha.ciclo(
          ahora: ahora.add(const Duration(hours: 25)), lista: const [], cliente: cliente);
      expect(llamadas, 2);
    });
  });

  test('la lista de podcasts de la app está bien formada', () {
    expect(podcasts.length, greaterThan(40));
    expect({for (final p in podcasts) p.id}, hasLength(podcasts.length));
    expect({for (final p in podcasts) p.url}, hasLength(podcasts.length));
    for (final p in podcasts) {
      expect(Uri.parse(p.url).scheme, 'https', reason: p.nombre);
      expect(['es', 'en'], contains(p.idioma));
      expect(p.nombre, isNotEmpty);
      expect(fraseDelArchivo(p), isNotEmpty);
    }
    expect(podcasts.where((p) => p.idioma == 'es').length, greaterThan(15));
    expect(podcasts.where((p) => p.idioma == 'en').length, greaterThan(15));
    expect(revisadosEnLaInvestigacion.length, greaterThan(700));
    expect(DateTime.parse(fechaDeLaLista), DateTime(2026, 12, 17));
  });
}

double _potencia(double base, int n) {
  var r = 1.0;
  for (var k = 0; k < n; k++) {
    r *= base;
  }
  return r;
}
