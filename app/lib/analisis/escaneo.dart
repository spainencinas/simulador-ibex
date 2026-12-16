/// Escaneo de una bolsa entera con análisis y conclusiones.
///
/// Para cada valor con datos de la sesión mira cuánto sube o baja, el volumen,
/// las velas y patrones, la tendencia, soportes y resistencias. De los que se
/// mueven con fuerza escribe un análisis, una conclusión y si los compraría.
/// Al final resume la sesión de toda la bolsa.
library;

import 'dart:math' as math;

import '../datos/horario.dart';
import '../datos/serie.dart';
import '../datos/valores.dart';
import 'estrategia.dart';
import 'indicadores.dart';
import 'patrones.dart';

String _n(double x, [int dec = 2]) {
  final neg = x < 0;
  final partes = x.abs().toStringAsFixed(dec).split('.');
  final ent = partes[0];
  final buf = StringBuffer();
  for (var i = 0; i < ent.length; i++) {
    if (i > 0 && (ent.length - i) % 3 == 0) buf.write('.');
    buf.write(ent[i]);
  }
  final r = dec > 0 ? '$buf,${partes[1]}' : buf.toString();
  return neg ? '-$r' : r;
}

String _p(double x, String moneda) => '${_n(x, x.abs() < 10 ? 3 : 2)} $moneda';
String _v(double pct) => '${pct >= 0 ? '+' : ''}${_n(pct, 1)} %';

/// Subida mínima del día para considerarla "fuerte".
const subidaFuerte = 3.0;

/// Motivo para no comprar por impulso un valor que ya está en la cartera o con orden.
const motivoOcupado = 'ya lo tengo o tengo una orden';

Map<String, dynamic> escanearBolsa({
  required Mercado mercado,
  required Iterable<String> simbolos,
  required Serie? Function(String simbolo) leer,
  required Serie? indice,
  required double liquidezMin,
  required Set<String> ocupados,
  required DateTime ahora,
}) {
  final moneda = mercado == Mercado.eeuu ? r'$' : '€';
  final h = horaMercado(mercado, ahora);
  final hoy = DateTime(h.year, h.month, h.day);
  final sesion = indice?.ultima?.fecha ?? hoy;
  final enCurso = !velaCompletaEn(mercado, sesion, ahora);
  // Parte de la sesión transcurrida, para comparar el volumen de hoy con lo normal
  var fraccion = 1.0;
  if (enCurso && sesion == hoy) {
    final apertura = minutoApertura(mercado);
    final cierre = mercado == Mercado.espana ? 17 * 60 + 30 : 16 * 60;
    final minuto = h.hour * 60 + h.minute;
    fraccion = ((minuto - apertura) / (cierre - apertura)).clamp(0.1, 1.0).toDouble();
  }
  final bajista = indice != null && mercadoBajistaEn(indice, sesion);
  double? varIndice;
  if (indice != null && indice.velas.length >= 2) {
    final iv = indice.velas.length - 1;
    final previo = indice.velas[iv - 1].cierre;
    if (previo > 0) varIndice = (indice.velas[iv].cierre / previo - 1) * 100;
  }

  var suben = 0, bajan = 0, n = 0;
  double sumaVar = 0;
  final fuertes = <Map<String, dynamic>>[];
  final caidas = <Map<String, dynamic>>[];
  final alcistas = <Map<String, dynamic>>[];
  final bajistas = <Map<String, dynamic>>[];

  for (final simbolo in simbolos) {
    final s = leer(simbolo);
    if (s == null || s.velas.length < 30) continue;
    final i = s.velas.length - 1;
    final v = s.velas[i], ant = s.velas[i - 1];
    if (v.fecha != sesion || ant.cierre <= 0) continue;
    final varDia = (v.cierre / ant.cierre - 1) * 100;
    n++;
    sumaVar += varDia;
    if (varDia > 0) suben++;
    if (varDia < 0) bajan++;

    final ind = Indicadores.de(s);
    final patrones = patronesEn(s, ind, i);
    final conSentido = patrones.where((p) => !p.neutral).toList();
    final pAlc = conSentido.where((p) => p.alcista).map((p) => p.nombre).toList();
    final pBaj = conSentido.where((p) => !p.alcista).map((p) => p.nombre).toList();
    if (pAlc.isNotEmpty) {
      alcistas.add({'simbolo': simbolo, 'empresa': nombreDe(simbolo), 'var': varDia, 'patrones': pAlc});
    }
    if (pBaj.isNotEmpty) {
      bajistas.add({'simbolo': simbolo, 'empresa': nombreDe(simbolo), 'var': varDia, 'patrones': pBaj});
    }

    if (varDia <= -subidaFuerte) {
      caidas.add({'simbolo': simbolo, 'empresa': nombreDe(simbolo), 'var': varDia});
      continue;
    }
    if (varDia < subidaFuerte) continue;

    // --- Análisis del valor que sube con fuerza
    final volMedio = i >= 20
        ? s.velas.sublist(i - 20, i).map((x) => x.volumen).reduce((a, b) => a + b) / 20
        : 0.0;
    final volRel = volMedio > 0 ? v.volumen / (volMedio * fraccion) : 0.0;
    final liquidez = ind.liquidez20[i - 1] ?? 0;
    final rsi = ind.rsi14[i] ?? 50;
    final mm14 = ind.mm14[i], mm50 = ind.mm50[i], mm200 = ind.mm200[i];
    final atr = ind.atr14[i - 1];
    final rompeAyer = v.cierre > ant.maximo;
    final distMm14 = mm14 != null && mm14 > 0 ? (v.cierre / mm14 - 1) * 100 : 0.0;

    // Soporte y resistencia cercanos
    double maxPrevio = 0;
    for (var k = math.max(0, i - 60); k < i; k++) {
      maxPrevio = math.max(maxPrevio, s.velas[k].maximo);
    }
    final resistencias = [
      if (mm50 != null && mm50 > v.cierre) mm50,
      if (mm200 != null && mm200 > v.cierre) mm200,
      if (maxPrevio > v.cierre) maxPrevio,
    ]..sort();
    final resistencia = resistencias.isEmpty ? null : resistencias.first;
    final soporte = mm14 != null && mm14 < v.cierre ? math.max(mm14, v.minimo) : v.minimo;

    final analisis = StringBuffer()
      ..write('Sube un ${_n(varDia, 1)} % hasta ${_p(v.cierre, moneda)} '
          '(máximo del día ${_p(v.maximo, moneda)}). ')
      ..write(volMedio > 0
          ? 'Volumen ${_n(volRel, 1)} veces lo normal${enCurso ? ' para esta hora' : ''}. '
          : '')
      ..write(patrones.isEmpty
          ? 'Sin patrón de velas claro. '
          : 'Velas y patrones: ${patrones.map((p) => '${p.nombre} (${p.explicacion})').join('; ')}. ')
      ..write(mm200 == null
          ? 'Poca historia para ver la tendencia de fondo. '
          : v.cierre > mm200
              ? 'Por encima de su media de 200 sesiones (${_p(mm200, moneda)}): tendencia de fondo alcista. '
              : 'Por debajo de su media de 200 sesiones (${_p(mm200, moneda)}): tendencia de fondo bajista. ')
      ..write(mm50 == null
          ? ''
          : 'Media de 50 sesiones en ${_p(mm50, moneda)} (${v.cierre > mm50 ? 'la supera' : 'aún por debajo'}). ')
      ..write('RSI ${_n(rsi, 0)}${rsi > 70 ? ', sobrecomprado' : rsi < 30 ? ', sobrevendido' : ''}. ')
      ..write('Soporte cercano ${_p(soporte, moneda)}'
          '${resistencia == null ? ', sin resistencias cercanas (máximos recientes)' : ', resistencia ${_p(resistencia, moneda)}'}.');

    // Reglas de compra por subida fuerte (ruptura con volumen)
    final fallos = <String>[];
    if (ocupados.contains(simbolo)) fallos.add(motivoOcupado);
    if (v.cierre < precioMinimo) fallos.add('cotiza por debajo de ${_n(precioMinimo)} $moneda');
    if (liquidez < liquidezMin) {
      fallos.add('se negocia poco (${_n(liquidez, 0)} $moneda al día; '
          'necesito ${_n(liquidezMin, 0)} para que mi compra no mueva el precio)');
    }
    if (!rompeAyer) fallos.add('no supera el máximo de ayer (${_p(ant.maximo, moneda)})');
    if (volMedio > 0 && volRel < 1.5) fallos.add('el volumen no acompaña (${_n(volRel, 1)} veces lo normal)');
    if (varDia > 25) fallos.add('subida excesiva: suele ser una OPA o un error en los datos');
    if (rsi > 80) fallos.add('RSI muy alto (${_n(rsi, 0)})');
    if (distMm14 > 15) fallos.add('demasiado alejado de su media de 14 (${_n(distMm14, 0)} %)');
    if (atr == null || atr <= 0) fallos.add('sin datos suficientes de volatilidad');
    final senal = fallos.isEmpty;

    final String conclusion;
    if (senal && mm200 != null && v.cierre < mm200) {
      conclusion = 'Ruptura con volumen, pero dentro de una tendencia de fondo bajista: '
          'compra por impulso de más riesgo'
          '${resistencia == null ? '' : ', con resistencia cerca en ${_p(resistencia, moneda)}'}.';
    } else if (senal) {
      conclusion = 'Ruptura alcista con volumen a favor de la tendencia: señal de compra por impulso.';
    } else if (mm200 != null && v.cierre < mm200) {
      conclusion = 'Rebote dentro de una tendencia de fondo bajista. Mientras no supere '
          '${_p(resistencia ?? mm200, moneda)} es más probable que sea un rebote pasajero que un cambio de tendencia.';
    } else if (volMedio > 0 && volRel < 1) {
      conclusion = 'Subida con poco volumen: poco fiable.';
    } else if (rsi > 75 || distMm14 > 8) {
      conclusion = 'Muy estirado a corto plazo: es fácil que recoja beneficios en los próximos días.';
    } else {
      conclusion = 'Subida dentro de una tendencia alcista: candidato a vigilar en las próximas sesiones.';
    }

    fuertes.add({
      'simbolo': simbolo,
      'empresa': nombreDe(simbolo),
      'var': varDia,
      'cierre': v.cierre,
      'maximo': v.maximo,
      'minimo': v.minimo,
      'maximoAyer': ant.maximo,
      'volRel': volRel,
      'rsi': rsi,
      'sobreMedia200': mm200 != null && v.cierre > mm200,
      'atr': atr,
      'patrones': patrones.map((p) => p.nombre).toList(),
      'analisis': analisis.toString(),
      'conclusion': conclusion,
      'senal': senal,
      'motivos': fallos,
    });
  }

  fuertes.sort((a, b) => (b['var'] as double).compareTo(a['var'] as double));
  caidas.sort((a, b) => (a['var'] as double).compareTo(b['var'] as double));

  // --- Conclusión de la bolsa
  final etiqueta = nombreMercado(mercado);
  final indiceNombre = nombreDe(indiceDe(mercado));
  final media = n == 0 ? 0.0 : sumaVar / n;
  final amplitud = n == 0 ? 0.5 : suben / n;
  final tono = amplitud >= 0.65
      ? 'sesión alcista y amplia: suben la mayoría de los valores'
      : amplitud <= 0.35
          ? 'sesión bajista y amplia: bajan la mayoría de los valores'
          : 'sesión mixta, sin una dirección clara';
  final fondo = bajista
      ? 'El $indiceNombre sigue por debajo de su media de 200 sesiones: entorno de fondo bajista, '
          'así que el simulador es más exigente para comprar.'
      : 'El $indiceNombre está por encima de su media de 200 sesiones: entorno de fondo alcista.';
  final senales = fuertes.where((f) => f['senal'] == true).map((f) => f['empresa']).toList();
  final conclusion = StringBuffer()
    ..write('${enCurso ? 'Sesión en curso' : 'Sesión cerrada'}: $suben valores suben y $bajan bajan '
        '(media ${_v(media)}).')
    ..write(varIndice == null ? ' ' : ' El $indiceNombre ${_v(varIndice)}. ')
    ..write(fuertes.isEmpty
        ? 'Ninguno sube más de un ${_n(subidaFuerte, 0)} %. '
        : '${fuertes.length} suben más de un ${_n(subidaFuerte, 0)} %: '
            '${fuertes.take(4).map((f) => '${f['empresa']} ${_v(f['var'] as double)}').join(', ')}. ')
    ..write(caidas.isEmpty ? '' : '${caidas.length} caen más de un ${_n(subidaFuerte, 0)} %. ')
    ..write('Patrones de velas alcistas en ${alcistas.length} valores y bajistas en ${bajistas.length}. ')
    ..write('Conclusión: $tono. $fondo')
    ..write(senales.isEmpty
        ? ' Ninguna subida cumple mis reglas de compra por impulso.'
        : ' Señales de compra por impulso: ${senales.join(', ')}.');

  return {
    'mercado': mercado.name,
    'etiqueta': etiqueta,
    'hora': ahora.millisecondsSinceEpoch,
    'sesion': sesion.millisecondsSinceEpoch,
    'enCurso': enCurso,
    'analizados': n,
    'suben': suben,
    'bajan': bajan,
    'mediaVar': media,
    'indiceVar': varIndice,
    'bajista': bajista,
    'conclusion': conclusion.toString(),
    'fuertes': fuertes,
    'caidas': caidas,
    'patronesAlcistas': alcistas,
    'patronesBajistas': bajistas,
  };
}
