// El foco de noticias, de principio a fin y sin red: titulares → valores en el
// foco con análisis y plan → seguimiento del precio → aprendizaje.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/datos/almacen.dart';
import 'package:simulador_ibex/datos/serie.dart';
import 'package:simulador_ibex/noticias/foco.dart';
import 'package:simulador_ibex/noticias/fuentes.dart';

/// Serie inventada de [n] sesiones laborables que acaba en [fin].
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
    velas.add(Vela(f, a, math.max(a, c) * 1.004, math.min(a, c) * 0.996, c, 200000));
  }
  return Serie(simbolo, velas, []);
}

void main() {
  test('una noticia de contrato pone en el foco a la ganadora y a su rival, y luego aprende', () async {
    final dir = Directory.systemTemp.createTempSync('foco');
    final al = Almacen(dir.path);
    final viernes = DateTime(2026, 12, 11);
    for (final (s, p) in [('TLGO.MC', 4.0), ('CAF.MC', 40.0), ('^IBEX', 15000.0)]) {
      al.guardarSerie(serie(s, viernes, 320, p, semilla: s.length));
    }
    final vig = Vigilancia(al);
    final ahora = DateTime(2026, 12, 12, 10, 30); // sábado: la última vela (viernes) está completa
    Titular t(String titulo, String medio, {int minutos = 20}) => Titular(
        titulo, '', 'https://ejemplo.test/${titulo.hashCode}', medio, 'es',
        ahora.subtract(Duration(minutes: minutos)));

    var pedidos = <String>{};
    final r = await vig.ciclo(
      ahora: ahora,
      refrescar: (s) async => pedidos = s,
      titularesDePrueba: [
        t('Renfe adjudica a Talgo el contrato de 30 trenes de alta velocidad', 'Expansión'),
        t('Talgo se adjudica el macrocontrato del AVE de Renfe', 'Cinco Días', minutos: 10),
        t('El tiempo en Madrid este fin de semana', 'El País'),
      ],
    );
    expect(r.titularesNuevos, 3);
    expect(pedidos, {'TLGO.MC', 'CAF.MC'});
    final entradas = vig.entradas();
    final talgo = entradas.firstWhere((e) => e.simbolo == 'TLGO.MC');
    final caf = entradas.firstWhere((e) => e.simbolo == 'CAF.MC');
    expect(talgo.tipo, 'contrato_ganado');
    expect(talgo.signo, 1);
    expect(talgo.medios, ['Expansión', 'Cinco Días']);
    expect(talgo.fuerza, closeTo(1.25, 1e-9)); // la cuentan dos medios
    expect(talgo.precioRef, isNotNull);
    expect(talgo.sesionRef, viernes);
    expect(talgo.analisis, contains('Cotiza a'));
    expect(talgo.conclusion, contains('Plan: compra con orden limitada'));
    expect(talgo.entrada, isNotNull);
    expect(talgo.stop! < talgo.entrada! && talgo.objetivo! > talgo.entrada!, isTrue);
    expect(caf.via, 'rival');
    expect(caf.signo, -1);
    expect(caf.conclusion, contains('Talgo'));
    // Va primero la noticia directa
    expect(entradas.first.simbolo, 'TLGO.MC');

    // El mismo titular no se procesa dos veces
    final r2 = await vig.ciclo(
        ahora: ahora.add(const Duration(minutes: 20)),
        refrescar: (_) async {},
        titularesDePrueba: [t('Talgo se adjudica el macrocontrato del AVE de Renfe', 'Cinco Días')]);
    expect(r2.titularesNuevos, 0);
    expect(r2.nuevas, isEmpty);

    // Pasan cinco sesiones: Talgo sube un 2 % diario y el índice no se mueve
    final p0 = talgo.precioRef!;
    for (final s in ['TLGO.MC', 'CAF.MC', '^IBEX']) {
      final x = al.leerReciente(s)!;
      var c = x.velas.last.cierre;
      for (var k = 0; k < 5; k++) {
        final f = DateTime(2026, 12, 14 + k);
        final a = c;
        if (s == 'TLGO.MC') c = c * 1.02;
        x.velas.add(Vela(f, a, math.max(a, c), math.min(a, c), c, 300000));
      }
      al.guardarReciente(x);
    }
    final r3 = await vig.ciclo(
        ahora: DateTime(2026, 12, 19, 12), refrescar: (_) async {}, soloSeguir: true);
    final despues = vig.entradas().firstWhere((e) => e.simbolo == 'TLGO.MC');
    expect(despues.r1, closeTo(2.0, 1e-6));
    expect(despues.r3, closeTo((math.pow(1.02, 3) - 1) * 100, 1e-6));
    expect(despues.x3, closeTo(despues.r3!, 1e-6)); // el índice no se movió
    expect(despues.r5, isNotNull);
    expect(despues.cerrada, isTrue);
    expect(despues.precioRef, p0);
    expect(r3.lecciones.any((l) => l.contains('Talgo') && l.contains('Acerté')), isTrue);
    final exp = Vigilancia.experienciaDe(vig.leerTodo());
    expect(exp['contrato_ganado']!.total3, 1);
    expect(exp['contrato_ganado']!.media3, greaterThan(5));
    // A la rival (CAF, −1) no le pasó nada: ni acierto ni fallo relevante
    expect(exp['contrato_ganado_rival']!.total3, 1);
  });

  test('la experiencia da más peso a los casos recientes', () {
    final e = Experiencia();
    for (var i = 0; i < 40; i++) {
      e.aprender(3, -1);
    }
    for (var i = 0; i < 40; i++) {
      e.aprender(3, 2);
    }
    // La media simple sería +0,5; al pesar más lo reciente queda claramente por encima
    expect(e.media3, greaterThan(1.0));
    expect(e.total3, 80);
    // Un salto imposible (error de datos) no se aprende
    e.aprender(3, 400);
    expect(e.total3, 80);
  });

  test('entiende los canales RSS, Atom y el de la CNMV', () {
    const f = Fuente('x', 'Medio', 'https://ejemplo.test/rss');
    final rss = interpretarCanal('''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel><title>Canal</title>
<item><title>Talgo gana un contrato &amp; sube</title><link>https://ejemplo.test/1</link>
<description><![CDATA[<p>Resumen <b>con</b> etiquetas</p>]]></description>
<pubDate>Tue, 15 Dec 2026 07:10:00 +0100</pubDate></item>
</channel></rss>''', f);
    expect(rss.single.titulo, 'Talgo gana un contrato & sube');
    expect(rss.single.resumen, 'Resumen con etiquetas');
    expect(rss.single.fecha!.toUtc(), DateTime.utc(2026, 12, 15, 6, 10));

    final atom = interpretarCanal('''<?xml version="1.0"?>
<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Nvidia beats estimates</title>
<link rel="alternate" href="https://ejemplo.test/2"/><updated>2026-12-15T06:10:00Z</updated>
<summary>Texto</summary></entry></feed>''', f);
    expect(atom.single.enlace, 'https://ejemplo.test/2');
    expect(atom.single.fecha!.toUtc(), DateTime.utc(2026, 12, 15, 6, 10));

    const cnmv = Fuente('cnmv', 'CNMV', 'https://www.cnmv.es/x', oficial: true);
    final c = interpretarCanal('''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"><Channel><title>CNMV</title><item><Title>TALGO, S.A.</Title>
<link><![CDATA[https://www.cnmv.es/r?nreg=1]]></link>
<pubDate>Tue, 15 Dec 2026 07:10:37 GMT</pubDate>
<description><![CDATA[<p><b>08:10  15/12/2026  </b> Sobre negocio y situación financiera<BR/><BR/>La sociedad comunica la adjudicación de un contrato</p>]]></description>
</item></Channel></rss>''', cnmv);
    expect(c.single.titulo,
        'TALGO, S.A.: Sobre negocio y situación financiera. La sociedad comunica la adjudicación de un contrato');
    expect(c.single.oficial, isTrue);
  });
}
