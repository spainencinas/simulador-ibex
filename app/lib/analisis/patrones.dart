/// Patrones de velas japonesas y patrones de precio.
library;

import 'dart:math' as math;

import '../datos/serie.dart';
import 'indicadores.dart';

class Patron {
  final String clave;
  final String nombre;
  final bool alcista;
  final String explicacion;
  final bool neutral; // p. ej. el doji: indecisión
  const Patron(this.clave, this.nombre, this.alcista, this.explicacion, {this.neutral = false});
}

double _cuerpo(Vela v) => (v.cierre - v.apertura).abs();
double _rango(Vela v) => v.maximo - v.minimo;
double _sombraSup(Vela v) => v.maximo - math.max(v.apertura, v.cierre);
double _sombraInf(Vela v) => math.min(v.apertura, v.cierre) - v.minimo;
bool _sube(Vela v) => v.cierre > v.apertura;
bool _baja(Vela v) => v.cierre < v.apertura;

/// Patrones que aparecen en la vela [i] (y las anteriores).
List<Patron> patronesEn(Serie s, Indicadores ind, int i) {
  final v = s.velas;
  if (i < 21) return const [];
  final h = v[i], a = v[i - 1], b = v[i - 2];
  final r = _rango(h);
  final lista = <Patron>[];
  if (r <= 0) return lista;

  // ¿Viene de bajar o de subir? (rentabilidad de las 5 sesiones anteriores)
  final antes = v[i - 6].cierre > 0 ? v[i - 1].cierre / v[i - 6].cierre - 1 : 0.0;
  final veniaBajando = antes < -0.02 || (ind.mm14[i - 1] != null && a.cierre < ind.mm14[i - 1]!);
  final veniaSubiendo = antes > 0.02 || (ind.mm14[i - 1] != null && a.cierre > ind.mm14[i - 1]!);

  // --- Velas alcistas
  if (veniaBajando &&
      _sombraInf(h) >= 2 * _cuerpo(h) &&
      _sombraSup(h) <= 0.35 * math.max(_cuerpo(h), r * 0.1) &&
      _cuerpo(h) <= 0.4 * r) {
    lista.add(const Patron('martillo', 'Martillo', true,
        'mecha inferior larga: los compradores rechazaron los precios bajos'));
  }
  if (veniaBajando &&
      _baja(a) &&
      _sube(h) &&
      h.apertura <= a.cierre &&
      h.cierre >= a.apertura &&
      _cuerpo(h) > _cuerpo(a)) {
    lista.add(const Patron('envolvente_alcista', 'Envolvente alcista', true,
        'la vela de hoy envuelve a la bajista de ayer: giro a favor de los compradores'));
  }
  if (_baja(b) &&
      _cuerpo(b) >= 0.6 * _rango(b) &&
      _cuerpo(a) <= 0.3 * math.max(_rango(a), 1e-9) &&
      _sube(h) &&
      h.cierre > (b.apertura + b.cierre) / 2) {
    lista.add(const Patron('estrella_manana', 'Estrella de la mañana', true,
        'caída, pausa y fuerte subida: patrón clásico de giro alcista'));
  }
  if (_baja(a) &&
      _sube(h) &&
      h.apertura < a.cierre &&
      h.cierre > (a.apertura + a.cierre) / 2 &&
      h.cierre < a.apertura) {
    lista.add(const Patron('pauta_penetrante', 'Pauta penetrante', true,
        'abre por debajo y recupera más de la mitad de la caída de ayer'));
  }
  if (_sube(h) &&
      _sube(a) &&
      _sube(b) &&
      h.cierre > a.cierre &&
      a.cierre > b.cierre &&
      _cuerpo(h) >= 0.5 * r &&
      _cuerpo(a) >= 0.5 * _rango(a) &&
      _cuerpo(b) >= 0.5 * _rango(b)) {
    lista.add(const Patron('tres_soldados', 'Tres soldados blancos', true,
        'tres sesiones seguidas de subidas firmes'));
  }
  if (_sube(h) && _cuerpo(h) >= 0.9 * r) {
    lista.add(const Patron('marubozu_alcista', 'Marubozu alcista', true,
        'cierra en máximos casi sin mechas: dominio total de los compradores'));
  }

  // --- Velas bajistas
  if (veniaSubiendo &&
      _sube(a) &&
      _baja(h) &&
      h.apertura >= a.cierre &&
      h.cierre <= a.apertura &&
      _cuerpo(h) > _cuerpo(a)) {
    lista.add(const Patron('envolvente_bajista', 'Envolvente bajista', false,
        'la vela de hoy envuelve a la alcista de ayer: giro a favor de los vendedores'));
  }
  if (veniaSubiendo &&
      _sombraSup(h) >= 2 * _cuerpo(h) &&
      _sombraInf(h) <= 0.35 * math.max(_cuerpo(h), r * 0.1) &&
      _cuerpo(h) <= 0.4 * r) {
    lista.add(const Patron('estrella_fugaz', 'Estrella fugaz', false,
        'mecha superior larga: los vendedores rechazaron los precios altos'));
  }
  if (_sube(b) &&
      _cuerpo(b) >= 0.6 * _rango(b) &&
      _cuerpo(a) <= 0.3 * math.max(_rango(a), 1e-9) &&
      _baja(h) &&
      h.cierre < (b.apertura + b.cierre) / 2) {
    lista.add(const Patron('estrella_atardecer', 'Estrella del atardecer', false,
        'subida, pausa y fuerte caída: patrón clásico de giro bajista'));
  }
  if (_cuerpo(h) <= 0.1 * r) {
    lista.add(const Patron('doji', 'Doji', true, 'indecisión: compradores y vendedores empatan',
        neutral: true));
  }

  // --- Patrones de precio
  double maxAnt = 0, minAnt = double.infinity;
  for (var k = i - 20; k < i; k++) {
    maxAnt = math.max(maxAnt, v[k].maximo);
    minAnt = math.min(minAnt, v[k].minimo);
  }
  if (h.cierre > maxAnt) {
    lista.add(const Patron('ruptura_maximos', 'Ruptura de máximos de 20 sesiones', true,
        'cierra por encima del máximo del último mes'));
  }
  if (h.cierre < minAnt) {
    lista.add(const Patron('ruptura_minimos', 'Pierde los mínimos de 20 sesiones', false,
        'cierra por debajo del mínimo del último mes'));
  }
  if (h.minimo > a.maximo) {
    lista.add(const Patron('hueco_alcista', 'Hueco alcista', true,
        'abre y cotiza por encima del máximo de ayer sin tocarlo'));
  }
  if (h.maximo < a.minimo) {
    lista.add(const Patron('hueco_bajista', 'Hueco bajista', false,
        'cotiza por debajo del mínimo de ayer sin tocarlo'));
  }
  for (var k = math.max(1, i - 4); k <= i; k++) {
    final m50 = ind.mm50[k], m200 = ind.mm200[k], m50a = ind.mm50[k - 1], m200a = ind.mm200[k - 1];
    if (m50 == null || m200 == null || m50a == null || m200a == null) continue;
    if (m50 > m200 && m50a <= m200a) {
      lista.add(const Patron('cruce_dorado', 'Cruce dorado', true,
          'la media de 50 sesiones acaba de cruzar por encima de la de 200'));
      break;
    }
    if (m50 < m200 && m50a >= m200a) {
      lista.add(const Patron('cruce_muerte', 'Cruce de la muerte', false,
          'la media de 50 sesiones acaba de cruzar por debajo de la de 200'));
      break;
    }
  }
  final rsiAnt = ind.rsi14[i - 1], rsiHoy = ind.rsi14[i];
  if (rsiAnt != null && rsiHoy != null && rsiAnt < 30 && rsiHoy > rsiAnt && _sube(h)) {
    lista.add(const Patron('rebote_sobreventa', 'Rebote desde sobreventa', true,
        'el RSI venía por debajo de 30 y empieza a girar al alza'));
  }
  return lista;
}

const _velasAlcistas = {
  'martillo',
  'envolvente_alcista',
  'estrella_manana',
  'pauta_penetrante',
  'tres_soldados',
};
const _velasBajistas = {'envolvente_bajista', 'estrella_fugaz', 'estrella_atardecer'};

/// Resumen de los patrones para las reglas de compra.
({bool velaAlcista, bool velaBajista, bool rupturaMaximos, bool cruceDorado}) resumenPatrones(
    List<Patron> p) {
  final claves = p.map((x) => x.clave).toSet();
  return (
    velaAlcista: claves.any(_velasAlcistas.contains),
    velaBajista: claves.any(_velasBajistas.contains),
    rupturaMaximos: claves.contains('ruptura_maximos'),
    cruceDorado: claves.contains('cruce_dorado'),
  );
}
