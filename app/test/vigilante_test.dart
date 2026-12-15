// El vigilante de noticias de la app tiene que entender los titulares
// exactamente igual que la versión con la que se hizo la investigación.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:simulador_ibex/noticias/vigilante.dart';

void main() {
  final v = Vigilante.propio;

  Map<String, Hecho> hechos(String titulo, {String idioma = 'es', bool economica = false}) => {
        for (final h in v.analizar(titulo, idioma: idioma, economica: economica)) h.simbolo: h
      };

  test('entiende los titulares igual que la investigación', () {
    // Ejemplos escritos a mano y cientos de titulares de prensa en «esqueleto»: las palabras
    // que el vigilante no mira van cambiadas por «x», así que se entienden igual que el
    // original sin reproducir su texto.
    final ejemplos =
        jsonDecode(File('test/datos/titulares_oro.json').readAsStringSync()) as List;
    expect(ejemplos.length, greaterThan(300));
    final fallos = <String>[];
    for (final e0 in ejemplos) {
      final e = e0 as Map<String, dynamic>;
      final obtenido = v.analizar(e['t'] as String,
          resumen: e['r'] as String, idioma: e['i'] as String, economica: e['e'] == true);
      final esperado = (e['h'] as List).cast<Map<String, dynamic>>();
      String linea(String s, String tipo, String nombre, num signo, String via, num fuerza,
              bool ya, String de, bool posible) =>
          '$s|$tipo|$nombre|${signo.toInt()}|$via|${fuerza.toStringAsFixed(3)}|$ya|$de|$posible';
      final a = [
        for (final h in obtenido)
          linea(h.simbolo, h.tipo, h.nombre, h.signo, h.via, h.fuerza, h.ya, h.de, h.posible)
      ].join('\n');
      final b = [
        for (final h in esperado)
          linea(h['simbolo'] as String, h['tipo'] as String, h['nombre'] as String,
              h['signo'] as num, h['via'] as String, h['fuerza'] as num, h['ya'] as bool,
              h['de'] as String, h['posible'] as bool)
      ].join('\n');
      if (a != b) fallos.add('«${e['t']}»\n  app:\n$a\n  investigación:\n$b');
    }
    expect(fallos, isEmpty, reason: fallos.take(5).join('\n\n'));
  });

  test('contrato de trenes: quien gana, quien pierde y los dos mientras se decide', () {
    var h = hechos('Renfe adjudica a Talgo 30 trenes AVE por 1.218 M€ frente a CAF');
    expect(h['TLGO.MC']!.tipo, 'contrato_ganado');
    expect(h['TLGO.MC']!.signo, 1);
    expect(h['CAF.MC']!.signo, -1);

    h = hechos('CAF y Talgo se disputan el gran contrato ferroviario de Renfe');
    expect(h['TLGO.MC']!.tipo, 'contrato_pendiente');
    expect(h['CAF.MC']!.tipo, 'contrato_pendiente');
    expect(h['CAF.MC']!.signo, 0);

    // Solo se nombra a la ganadora: su competidora entra en el foco de rebote
    h = hechos('Talgo se adjudica el macrocontrato de trenes AVE de Renfe');
    expect(h['TLGO.MC']!.signo, 1);
    expect(h['CAF.MC']!.via, 'rival');
    expect(h['CAF.MC']!.signo, -1);
  });

  test('accidente de tren: pone en el foco a los fabricantes aunque no se les nombre', () {
    final h = hechos('Suben a 41 los muertos por el descarrilamiento de dos trenes en Córdoba');
    expect(h.keys.toSet(), {'TLGO.MC', 'CAF.MC'});
    expect(h['TLGO.MC']!.via, 'sector');
    expect(h['TLGO.MC']!.signo, -1);
  });

  test('no confunde nombres corrientes con empresas', () {
    expect(hechos('El Ebro se desborda a su paso por Zaragoza'), isEmpty);
    expect(hechos('La CAF sanciona a la selección de Senegal'), isEmpty);
    expect(hechos('Sin prisa pero sin pausa: así avanza la reforma'), isEmpty);
    expect(hechos('El día que el AVE llegó a Sevilla'), isEmpty);
    expect(hechos('Meta de inflación del 2%: el BCE mantiene el rumbo'), isEmpty);
  });

  test('factores generales: tipos de interés y petróleo', () {
    var h = hechos('El BCE baja los tipos de interés un cuarto de punto');
    expect(h['SAN.MC']!.signo, -1);
    expect(h['COL.MC']!.signo, 1);
    h = hechos('El petróleo se dispara un 6% tras el ataque');
    expect(h['REP.MC']!.signo, 1);
    expect(h['IAG.MC']!.signo, -1);
  });

  test('el sentido de un factor se lee de la palabra que tiene pegada, no de otra del titular', () {
    // Lo que falló con noticias reales: «petróleo al alza y la inflación a la baja»
    var h = hechos('La bolsa duda con el petróleo al alza y la inflación a la baja');
    expect(h['REP.MC']!.tipo, 'macro_petroleo_sube');
    expect(h['IAG.MC']!.signo, -1);
    h = hechos('El oro sube y el petróleo cae');
    expect(h['REP.MC']!.tipo, 'macro_petroleo_baja');
    // Quien cae es la bolsa, no el petróleo
    expect(hechos('La bolsa cae por el petróleo'), isEmpty);
    expect(hechos('El Ibex cae a mínimos con el petróleo disparado'), isEmpty);
    // Un «no» o un «descarta» delante anula la frase
    expect(hechos('Lagarde descarta más bajadas de tipos este año'), isEmpty);
    expect(
        hechos('El BCE mantiene los tipos y avisa de que no habrá bajada de tipos hasta el verano'),
        isEmpty);
    expect(hechos('Trump anuncia una pausa en los aranceles a México')['ACX.MC']!.signo, 1);
  });

  test('una recomendación tiene que venir de un analista, no de la propia empresa', () {
    // Lo que falló: el presidente del banco hablando de su acción
    var h = hechos(
        'El presidente del Sabadell cree que la acción tiene mucho potencial de revalorización',
        economica: true);
    expect(h['SAB.MC']!.tipo, 'mencion');
    expect(hechos('Bankinter confía en su potencial de revalorización en bolsa')['BKT.MC']!.tipo,
        'mencion');
    // Con una casa de análisis delante sí lo es
    h = hechos('Citi ve un potencial del 20% en las acciones de Sabadell', economica: true);
    expect(h['SAB.MC']!.tipo, 'recomendacion_mejora');
    h = hechos('Bankinter hace caja con Indra y apuesta por el dividendo de Endesa y Redeia');
    expect(h['ELE.MC']!.tipo, 'recomendacion_mejora');
    expect(h['BKT.MC']!.tipo, 'mencion');
    // «Empieza a vender pisos» no es un consejo de venta
    expect(hechos('Metrovacesa empieza a vender una promoción de viviendas en Málaga')['MVC.MC']!.tipo,
        'mencion');
  });

  test('lo que «podría» pasar queda marcado como posible', () {
    var h = hechos('Un accionista podría verse obligado a presentar una oferta por la totalidad de Logista');
    expect(h['LOG.MC']!.tipo, 'opa');
    expect(h['LOG.MC']!.posible, isTrue);
    expect(h['LOG.MC']!.nombreMostrado, 'OPA o compra de la empresa (sin confirmar)');
    h = hechos('BBVA lanza una opa sobre Banco Sabadell');
    expect(h['SAB.MC']!.posible, isFalse);
    // En «opa por Talgo» la comprada es Talgo (el «por» es de la frase, no de quien compra)
    expect(hechos('Un fondo lanza una opa por Talgo')['TLGO.MC']!.tipo, 'opa');
    h = hechos('La compra de Aedas por Neinor recibe luz verde');
    expect(h['AEDAS.MC']!.tipo, 'opa');
    // «May» con mayúscula es el mes, no «puede que»
    h = hechos('On May 2 Tesla acquires a battery startup', idioma: 'en');
    expect(h['TSLA']!.posible, isFalse);
    h = hechos('Alphabet may make takeover bid for a software group', idioma: 'en');
    expect(h['GOOGL']!.posible, isTrue);
  });

  test('las frases con «al» y «del» también se reconocen', () {
    expect(hechos('Indra revisa al alza sus previsiones para 2026')['IDR.MC']!.tipo,
        'resultados_buenos');
    expect(hechos('Ebro Foods sale del Ibex')['EBRO.MC']!.tipo, 'indice_sale');
    expect(hechos('Las obras del delta del Ebro empezarán en marzo'), isEmpty);
    expect(hechos('Inmobiliaria del Sur gana un 20% más')['ISUR.MC']!.tipo, 'resultados_buenos');
  });

  test('palabras: sin acentos y separando al y del', () {
    expect(palabras('Adjudicación al 8,5% del capital'),
        ['Adjudicacion', 'a', 'el', '8', '5', '%', 'de', 'el', 'capital']);
  });
}
