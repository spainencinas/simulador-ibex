/// Reglas de decisión: condiciones, pesos y plan de cada operación.
///
/// Cada condición suma o resta puntos según su peso. Los pesos NO son fijos:
/// el módulo de aprendizaje los va ajustando con cada operación cerrada.
library;

import 'dart:math' as math;

import '../datos/serie.dart';
import 'indicadores.dart';
import 'patrones.dart';

/// Parámetros de gestión del riesgo
class Riesgo {
  static const multiplicadorAtrStop = 2.0; // stop = entrada - 2 x ATR
  // Objetivo y plazo de las compras por señal técnica. Hasta la 0.7.5 eran 2 veces lo
  // arriesgado y 20 sesiones; desde que el stop sube con el precio se deja correr más
  // (investigacion/LEEME.md: «Ajustar el stop en función de la subida»).
  static const ratioBeneficioRiesgo = 4.0; // objetivo = 4 veces lo arriesgado
  static const sesionesMaximas = 40; // si no se mueve, vende
  // Cambio de un valor que ha perdido fuerza por otro que la tiene: solo con la cartera
  // llena, tras estas sesiones dentro, si su puntuación ha bajado del umbral y el otro
  // le saca al menos esta ventaja
  static const rotarDesde = 5;
  static const rotarVentaja = 1.0;
  // Las operaciones abiertas con versiones anteriores conservan su plazo de entonces
  static const sesionesAnteriores = 20;
  // Las compras por subida fuerte y por noticias (en prueba) no se han medido con el
  // objetivo nuevo: se quedan como estaban
  static const ratioOtrasCompras = 2.0;
  static const sesionesRuptura = 20;
  static const comision = 0.001; // 0,10 % por compra y por venta
  static const deslizamiento = 0.0005; // 0,05 %
  static const comisionCambio = 0.0015; // 0,15 % al cambiar euros por dólares y al revés

  // Compra al momento: un valor con orden de compra que no baja a mi precio y se va
  // hacia arriba se compra en cuanto supera el cierre anterior en escapeMinAtr × ATR
  // (media subida normal de un día). Por encima de escapeMaxAtr × ATR ya no se
  // persigue: en el histórico, cada décima de ATR que se llega tarde cuesta un 0,2 %.
  static const escapeMinAtr = 0.5;
  static const escapeMaxAtr = 1.0;
  static const escapeRetrasoAtr = 0.10; // en el repaso del histórico: lo que tardo en verlo

  // Stop que sube en función de la subida (R = lo que arriesga la operación):
  //  - desde el primer cierre por encima de la compra, el stop sube stopAntes veces lo
  //    que haya subido el mejor cierre;
  //  - cuando la operación gana 1R, el stop pasa al precio de compra (ya no pierde) y
  //    sigue subiendo stopRitmo por cada 1 que suba el mejor cierre;
  //  - se mueve en escalones de stopPaso × R, y nunca baja.
  // Medido señal a señal desde 2005 (investigacion/LEEME.md): subir el stop antes de
  // ganar 1R resta algo frente a no tocarlo, tanto más cuanto más pegado se lleva; a la
  // mitad de lo que sube el valor es un término medio que recorta las pérdidas sin sacar
  // de las operaciones a la primera. Junto con el objetivo más lejano, el conjunto da
  // más que la regla de la 0.7.5 en las dos bolsas y en las dos mitades del periodo.
  static const stopAntes = 0.5;
  static const stopRitmo = 0.5;
  static const stopPaso = 0.1;
  // Desde que la operación gana stopDesde2 veces lo arriesgado, el stop sube más
  // deprisa: stopRitmo2 por cada 1 que suba el mejor cierre (versión 0.7.8). Medido,
  // subirlo más deprisa antes resta bastante; desde aquí apenas cuesta.
  static const stopDesde2 = 4.0;
  static const stopRitmo2 = 0.75;

  // Objetivo que sube con el valor (versión 0.7.8, compras por señal técnica): al cierre
  // de cada sesión en que el valor sigue con buen ritmo (cierra sobre su media de 14
  // sesiones y esa media sube), el precio de venta pasa a quedar al menos a
  // objetivoMargen veces lo arriesgado por encima del cierre (en escalones de
  // objetivoPaso veces lo arriesgado, para no moverlo por céntimos). Y al acabar el
  // plazo no se vende mientras la operación vaya ganando al cierre (como mucho,
  // sesionesTope). Medido señal a señal desde 2005 (investigacion/LEEME.md: «Objetivo
  // que sube con el valor»).
  static const objetivoMargen = 3.0;
  static const objetivoPaso = 0.5;
  static const sesionesTope = 120;
}

/// El nivel al que una forma de llevar el stop lo pone cuando el mejor cierre desde la
/// compra es [mejorCierre]. Con R = lo que arriesga la operación ([entrada] −
/// [stopInicial]) y g = lo que gana en ese mejor cierre, en veces R:
///  - mientras g < 1, el stop sube poco a poco desde el inicial:
///    stop inicial + [factor] × (2 − [distancia]) × g^[potencia] × R
///    (con [potencia] 0 no se mueve hasta que gana 1R; con 1 sube en proporción a lo que
///    sube el precio; con 2 o 3, despacio al principio y más deprisa al acercarse a 1R);
///  - al ganar 1R queda a [distancia] × R del cierre (con 1, en el precio de compra);
///  - desde ahí sube [ritmo] por cada 1 que sube el mejor cierre (1 = a la par);
///  - con [ritmo2], a partir de que gana [desde2] × R sube a ese otro ritmo (para
///    subirlo más deprisa cuando la operación ya ha subido mucho);
///  - con [paso] > 0 se mueve en escalones de [paso] × R (se queda en el escalón de abajo).
/// Devuelve el nivel sin redondear; quien lo usa se queda con el más alto que haya tenido.
double nivelDeStop({
  required double entrada,
  required double stopInicial,
  required double mejorCierre,
  required double potencia,
  double factor = 1.0,
  double distancia = 1.0,
  double ritmo = 1.0,
  double paso = 0.0,
  double desde2 = 2.0,
  double? ritmo2,
}) {
  final riesgo = entrada - stopInicial;
  if (riesgo <= 0) return stopInicial;
  final g = (mejorCierre - entrada) / riesgo;
  double nivel;
  if (g >= 1 - 1e-9) {
    final tramo1 = ritmo2 == null || g <= desde2 ? g : desde2;
    final tramo2 = ritmo2 == null || g <= desde2 ? 0.0 : g - desde2;
    nivel = entrada + (1 - distancia + ritmo * (tramo1 - 1) + (ritmo2 ?? 0) * tramo2) * riesgo;
  } else if (g <= 0 || potencia <= 0) {
    return stopInicial;
  } else {
    nivel = stopInicial + factor * (2 - distancia) * math.pow(g, potencia) * riesgo;
  }
  if (paso > 0) {
    final escalon = paso * riesgo;
    nivel = stopInicial + ((nivel - stopInicial) / escalon + 1e-9).floorToDouble() * escalon;
  }
  return nivel;
}

/// El stop que le toca a una operación al cerrar una sesión a [cierre]: desde el primer
/// cierre por encima de la compra sube en función de lo que haya subido el valor (la
/// regla de [Riesgo.stopAntes], [Riesgo.stopRitmo] y [Riesgo.stopPaso]); nunca baja.
/// Como el nivel solo crece con el cierre, basta mirar el cierre de cada sesión y
/// quedarse con el stop más alto.
double stopDeSeguimiento({
  required double entrada,
  required double stopInicial,
  required double stopActual,
  required double cierre,
  bool usd = false,
}) {
  final riesgo = entrada - stopInicial;
  if (riesgo <= 0) return stopActual;
  final nuevo = redondearPrecio(
      nivelDeStop(
          entrada: entrada,
          stopInicial: stopInicial,
          mejorCierre: cierre,
          potencia: 1.0,
          factor: Riesgo.stopAntes,
          ritmo: Riesgo.stopRitmo,
          paso: Riesgo.stopPaso,
          desde2: Riesgo.stopDesde2,
          ritmo2: Riesgo.stopRitmo2),
      usd: usd);
  return nuevo > stopActual ? nuevo : stopActual;
}

/// ¿Sigue el valor con buen ritmo de subida al cierre de la sesión [i]? Cierra por
/// encima de su media de 14 sesiones y esa media está más alta que 5 sesiones antes.
bool sigueConRitmo(Serie s, Indicadores ind, int i) {
  if (i < 5 || i >= s.velas.length) return false;
  final m = ind.mm14[i], antes = ind.mm14[i - 5];
  return m != null && antes != null && s.velas[i].cierre > m && m > antes;
}

/// Dónde queda el objetivo móvil de una operación cuando el valor cierra a [cierre] con
/// buen ritmo: a [margen] veces lo arriesgado por encima del cierre, en escalones de
/// [paso] veces lo arriesgado contados desde la compra (se queda en el de abajo). Sin
/// redondear; quien lo usa se queda con el más alto que haya tenido.
double nivelDeObjetivo({
  required double entrada,
  required double stopInicial,
  required double cierre,
  double margen = Riesgo.objetivoMargen,
  double paso = Riesgo.objetivoPaso,
}) {
  final riesgo = entrada - stopInicial;
  var nivel = cierre + margen * riesgo;
  if (paso > 0 && riesgo > 0) {
    final escalon = paso * riesgo;
    nivel = entrada + ((nivel - entrada) / escalon + 1e-9).floorToDouble() * escalon;
  }
  return nivel;
}

/// Lo que decide el simulador al cierre de una sesión de una operación abierta.
class RevisionAlCierre {
  /// Se acabó el plazo y no toca seguir: se vende al cierre.
  final bool vender;
  final double stop, objetivo;
  const RevisionAlCierre(this.vender, this.stop, this.objetivo);
}

/// La revisión de cada cierre (la misma en el simulador y en los repasos del histórico):
///  1. Plazo: cumplidas [plazo] sesiones se vende, salvo que la operación lleve el
///     objetivo móvil ([movil]) y vaya ganando al cierre; entonces sigue, como mucho
///     hasta [Riesgo.sesionesTope].
///  2. Objetivo: con [movil], si el valor sigue con buen ritmo ([conRitmo]) el objetivo
///     sube hasta quedar a [Riesgo.objetivoMargen] veces lo arriesgado del cierre (en
///     escalones de [Riesgo.objetivoPaso]; se queda en el de abajo).
///  3. Stop: el de [stopDeSeguimiento]. Ni el stop ni el objetivo bajan nunca.
RevisionAlCierre revisarAlCierre({
  required double entrada,
  required double stopInicial,
  required double stop,
  required double objetivo,
  required double cierre,
  required int sesiones,
  required int plazo,
  required bool conRitmo,
  bool movil = true,
  bool usd = false,
}) {
  if (sesiones >= plazo && !(movil && cierre > entrada && sesiones < Riesgo.sesionesTope)) {
    return RevisionAlCierre(true, stop, objetivo);
  }
  var nuevoObjetivo = objetivo;
  if (movil && conRitmo && entrada > stopInicial) {
    final o = redondearPrecio(
        nivelDeObjetivo(entrada: entrada, stopInicial: stopInicial, cierre: cierre),
        usd: usd);
    if (o > nuevoObjetivo) nuevoObjetivo = o;
  }
  final nuevoStop = stopDeSeguimiento(
      entrada: entrada, stopInicial: stopInicial, stopActual: stop, cierre: cierre, usd: usd);
  return RevisionAlCierre(false, nuevoStop, nuevoObjetivo);
}

/// El cierre más bajo con el que el stop de una operación volvería a subir, con la
/// misma regla que [stopDeSeguimiento]. Devuelve null si ya no puede subir antes de
/// llegar al objetivo (o si la operación no arriesga nada).
double? cierreParaSubirElStop({
  required double entrada,
  required double stopInicial,
  required double stopActual,
  required double objetivo,
  bool usd = false,
}) {
  final riesgo = entrada - stopInicial;
  if (riesgo <= 0 || objetivo <= entrada) return null;
  bool sube(double cierre) =>
      stopDeSeguimiento(
          entrada: entrada,
          stopInicial: stopInicial,
          stopActual: stopActual,
          cierre: cierre,
          usd: usd) >
      stopActual + 1e-12;
  // El primer cierre (de vigésima en vigésima de lo arriesgado) con el que sube...
  var bajo = entrada;
  double? alto;
  for (var k = 1; entrada + k * riesgo * 0.05 <= objetivo + 1e-9; k++) {
    final c = entrada + k * riesgo * 0.05;
    if (sube(c)) {
      alto = c;
      break;
    }
    bajo = c;
  }
  if (alto == null) return null;
  // ...y, entre ese y el anterior, el punto justo
  var a = bajo, b = alto;
  for (var k = 0; k < 40; k++) {
    final medio = (a + b) / 2;
    if (sube(medio)) {
      b = medio;
    } else {
      a = medio;
    }
  }
  // Al céntimo (o milésima) de arriba, que es como cotiza
  final dec = usd ? 2 : (b < 1 ? 4 : (b < 10 ? 3 : 2));
  final f = math.pow(10, dec).toDouble();
  var precio = (b * f - 1e-6).ceil() / f;
  for (var k = 0; k < 3 && !sube(precio); k++) {
    precio = ((precio * f).round() + 1) / f;
  }
  // Si para subirlo hay que cerrar en el objetivo, antes se habrá vendido ahí
  return precio >= objetivo - 1e-9 ? null : precio;
}

const pesosIniciales = <String, double>{
  // Técnicas (se pueden comprobar en el histórico)
  'tendencia_alcista': 2.0,
  'sobre_mm14': 1.0,
  'cruce_mm14_mm50': 1.5,
  'rsi_sano': 1.0,
  'macd_creciente': 1.0,
  'volumen_alto': 1.0,
  'rebote_mm50': 1.0,
  'sobrecompra': -2.0,
  'bajo_mm200': -3.0,
  'demasiado_estirado': -1.5,
  'mercado_bajista': -2.0,
  // Velas japonesas y patrones de precio
  'vela_alcista': 1.0,
  'vela_bajista': -1.5,
  'ruptura_maximos': 1.0,
  'cruce_dorado': 0.5,
  // Solo en tiempo real
  'noticias_positivas': 1.0,
  'noticias_negativas': -2.5,
  'dividendo_proximo': 0.5,
};

const umbralInicial = 4.5;

const condicionesTecnicas = [
  'tendencia_alcista',
  'sobre_mm14',
  'cruce_mm14_mm50',
  'rsi_sano',
  'macd_creciente',
  'volumen_alto',
  'rebote_mm50',
  'sobrecompra',
  'bajo_mm200',
  'demasiado_estirado',
  'mercado_bajista',
  'vela_alcista',
  'vela_bajista',
  'ruptura_maximos',
  'cruce_dorado',
];

/// Filtros de calidad: un valor solo se puede comprar si cuesta al menos
/// 0,20, se negocia lo suficiente y no ha tenido saltos de precio imposibles
/// (más del 50 % en un día) en el último mes, que suelen ser errores de datos.
const precioMinimo = 0.20;

/// Liquidez mínima por defecto (dinero negociado al día de media).
const liquidezMinima = 50000.0;

/// Liquidez mínima a la medida de las operaciones: que cada compra sea como
/// mucho una décima parte de lo que se negocia en un día (y nunca menos de
/// 15.000 al día).
double liquidezMinimaPara(double importePorOperacion) =>
    math.max(15000.0, importePorOperacion * 10);

const descripcion = <String, String>{
  'tendencia_alcista': 'Tendencia de fondo alcista (sobre la media de 200 y subiendo)',
  'sobre_mm14': 'Precio por encima de la media de 14 días',
  'cruce_mm14_mm50': 'La media de 14 acaba de cruzar al alza la de 50',
  'rsi_sano': 'RSI con fuerza y sin sobrecompra (45-70)',
  'macd_creciente': 'MACD positivo y ganando impulso',
  'volumen_alto': 'Volumen por encima de lo normal',
  'rebote_mm50': 'Rebote sobre la media de 50 días',
  'sobrecompra': 'RSI en sobrecompra (más de 75)',
  'bajo_mm200': 'Precio por debajo de la media de 200 días',
  'demasiado_estirado': 'Precio más de un 8 % sobre la media de 14',
  'mercado_bajista': 'Mercado bajista (el índice está bajo su media de 200 días)',
  'vela_alcista': 'Vela de giro alcista (martillo, envolvente, estrella de la mañana...)',
  'vela_bajista': 'Vela de giro bajista (envolvente bajista, estrella fugaz...)',
  'ruptura_maximos': 'Rompe el máximo de las últimas 20 sesiones',
  'cruce_dorado': 'Cruce dorado reciente (media de 50 sobre la de 200)',
  'noticias_positivas': 'Noticias recientes positivas',
  'noticias_negativas': 'Noticias recientes negativas',
  'dividendo_proximo': 'Dividendo atractivo en los próximos 15 días',
};

const nombreCorto = <String, String>{
  'tendencia_alcista': 'Tendencia alcista',
  'sobre_mm14': 'Sobre media 14',
  'cruce_mm14_mm50': 'Cruce 14/50',
  'rsi_sano': 'RSI sano',
  'macd_creciente': 'MACD creciente',
  'volumen_alto': 'Volumen alto',
  'rebote_mm50': 'Rebote media 50',
  'sobrecompra': 'Sobrecompra',
  'bajo_mm200': 'Bajo media 200',
  'demasiado_estirado': 'Muy estirado',
  'mercado_bajista': 'Mercado bajista',
  'vela_alcista': 'Vela alcista',
  'vela_bajista': 'Vela bajista',
  'ruptura_maximos': 'Ruptura de máximos',
  'cruce_dorado': 'Cruce dorado',
  'noticias_positivas': 'Noticias +',
  'noticias_negativas': 'Noticias -',
  'dividendo_proximo': 'Dividendo próximo',
};

/// Por qué un valor no se analiza en la vela [i], o null si pasa los filtros de
/// calidad: 'historia' (menos de 200 sesiones), 'precio' (cotiza demasiado bajo),
/// 'liquidez' (se negocia poco) o 'datos' (saltos anormales en las últimas semanas).
String? filtroDeCalidad(Serie s, Indicadores ind, int i, {double liquidezMin = liquidezMinima}) {
  if (i < 200 || ind.mm200[i] == null || ind.atr14[i] == null) return 'historia';
  final v = s.velas;
  if (v[i].cierre < precioMinimo) return 'precio';
  final liquidez = ind.liquidez20[i];
  if (liquidez == null || liquidez < liquidezMin) return 'liquidez';
  for (var k = i - 29; k <= i; k++) {
    final anterior = v[k - 1].cierre;
    if (anterior <= 0) return 'datos';
    final r = v[k].cierre / anterior;
    if (r > 1.5 || r < 0.5) return 'datos';
  }
  return null;
}

/// Condiciones técnicas en la vela [i]. Devuelve null si no hay historia
/// suficiente o si el valor no pasa los filtros de calidad ([filtroDeCalidad]).
/// [mercadoBajista]: el índice de su bolsa está bajo su media de 200 días.
Map<String, bool>? condicionesEn(Serie s, Indicadores ind, int i,
    {bool mercadoBajista = false, double liquidezMin = liquidezMinima}) {
  if (filtroDeCalidad(s, ind, i, liquidezMin: liquidezMin) != null) return null;
  final v = s.velas;
  final c = v[i].cierre;
  double val(List<double?> l, int k) => (k >= 0 ? l[k] : null) ?? double.nan;

  final rsi = val(ind.rsi14, i);
  final hist = val(ind.macdHist, i);
  final histAnt = val(ind.macdHist, i - 1);
  final mm50 = val(ind.mm50, i);

  bool tocoMm50 = false;
  for (var k = i - 2; k <= i; k++) {
    final m = ind.mm50[k];
    if (m != null && v[k].minimo <= m * 1.01) tocoMm50 = true;
  }

  return {
    'tendencia_alcista': c > ind.mm200[i]! && (ind.pendMm200[i] ?? 0) > 0,
    'sobre_mm14': c > val(ind.mm14, i),
    'cruce_mm14_mm50':
        ind.cruceAlcista[i] || ind.cruceAlcista[i - 1] || ind.cruceAlcista[i - 2],
    'rsi_sano': rsi >= 45 && rsi <= 70,
    'macd_creciente': hist > 0 && hist > histAnt,
    'volumen_alto': (ind.volRel[i] ?? 0) > 1.2,
    'rebote_mm50': tocoMm50 && c > mm50 && c > v[i - 1].cierre,
    'sobrecompra': rsi > 75,
    'bajo_mm200': c < ind.mm200[i]!,
    'demasiado_estirado': (ind.distMm14[i] ?? 0) > 0.08,
    'mercado_bajista': mercadoBajista,
    ..._condicionesDePatrones(s, ind, i),
  };
}

Map<String, bool> _condicionesDePatrones(Serie s, Indicadores ind, int i) {
  final r = resumenPatrones(patronesEn(s, ind, i));
  return {
    'vela_alcista': r.velaAlcista,
    'vela_bajista': r.velaBajista,
    'ruptura_maximos': r.rupturaMaximos,
    'cruce_dorado': r.cruceDorado,
  };
}

/// ¿El índice está por debajo de su media de 200 sesiones en esa fecha
/// (o en la última sesión anterior)?
bool mercadoBajistaEn(Serie indice, DateTime fecha) {
  if (indice.velas.length < 200) return false;
  var i = indice.velas.length - 1;
  while (i > 0 && indice.velas[i].fecha.isAfter(fecha)) {
    i--;
  }
  if (i < 199) return false;
  double suma = 0;
  for (var k = i - 199; k <= i; k++) {
    suma += indice.velas[k].cierre;
  }
  return indice.velas[i].cierre < suma / 200;
}

double puntuar(Map<String, bool> cond, Map<String, double> pesos) {
  double p = 0;
  cond.forEach((k, v) {
    if (v) p += pesos[k] ?? 0;
  });
  return p;
}

/// El motivo que más pesa en un descarte.
class MotivoDescarte {
  final String condicion;

  /// true: es una condición en contra que se cumple (resta puntos); false: es una
  /// condición a favor que no se cumple (le faltan esos puntos).
  final bool resta;
  const MotivoDescarte(this.condicion, this.resta);
}

final _tecnicas = condicionesTecnicas.toSet();

/// Por qué un valor se queda sin llegar al umbral, dicho con una sola condición: la
/// que más resta de las que se cumplen o, si pesa más, la técnica a favor de más peso
/// que no se cumple. Devuelve null si no hay ninguna.
MotivoDescarte? motivoPrincipal(Map<String, bool> cond, Map<String, double> pesos) {
  String? falta, resta;
  var pesoFalta = 0.05, pesoResta = -0.05;
  for (final e in pesos.entries) {
    final cumple = cond[e.key] == true;
    if (cumple) {
      if (e.value < pesoResta) {
        resta = e.key;
        pesoResta = e.value;
      }
    } else if (e.value > pesoFalta && _tecnicas.contains(e.key)) {
      falta = e.key;
      pesoFalta = e.value;
    }
  }
  if (resta != null && (falta == null || -pesoResta >= pesoFalta)) {
    return MotivoDescarte(resta, true);
  }
  return falta == null ? null : MotivoDescarte(falta, false);
}

class Plan {
  final double entrada, stop, objetivo;
  Plan(this.entrada, this.stop, this.objetivo);
  double get riesgoPct => (entrada - stop) / entrada * 100;
  double get beneficioPct => (objetivo - entrada) / entrada * 100;
}

Plan planDesde(double entrada, double atr) {
  final stop = entrada - Riesgo.multiplicadorAtrStop * atr;
  final objetivo = entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop);
  return Plan(entrada, stop, objetivo);
}

/// Retroceso inicial del precio de compra: la orden se pone a
/// cierre − 0,25 × ATR (un poco por debajo del cierre). El aprendizaje lo
/// ajusta según cuántas órdenes se ejecutan.
const retrocesoInicial = 0.25;

/// Redondea un precio a los decimales con los que cotiza.
double redondearPrecio(double x, {bool usd = false}) {
  final dec = usd ? 2 : (x < 1 ? 4 : (x < 10 ? 3 : 2));
  final f = math.pow(10, dec).toDouble();
  return (x * f).round() / f;
}

/// Plan fijado la víspera: precio de compra (orden limitada), stop y objetivo.
/// La orden solo se ejecuta si al día siguiente el precio baja hasta ese
/// precio, y se compra exactamente a ese precio, nunca más barato.
Plan planOrden(double cierre, double atr, double retroceso, {bool usd = false}) {
  final entrada = redondearPrecio(cierre - retroceso * atr, usd: usd);
  final stop = redondearPrecio(entrada - Riesgo.multiplicadorAtrStop * atr, usd: usd);
  final objetivo = redondearPrecio(
      entrada + Riesgo.ratioBeneficioRiesgo * (entrada - stop),
      usd: usd);
  return Plan(entrada, stop, objetivo);
}

List<String> motivos(Map<String, bool> cond, Map<String, double> pesos) => [
      for (final e in cond.entries)
        if (e.value && (pesos[e.key] ?? 0) != 0)
          '${(pesos[e.key] ?? 0) > 0 ? '+' : '−'} ${descripcion[e.key] ?? e.key}'
    ];
