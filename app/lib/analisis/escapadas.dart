/// Oportunidades que se escaparon.
///
/// Tras el cierre de una bolsa, repasa los valores que han subido con fuerza en la
/// sesión y, de los que el simulador no tenía, dice por qué: los descartó (y qué les
/// faltaba), tenía orden y no entró, tenía señal pero no les puso orden, o no los
/// analiza (poca liquidez, precio, poca historia). Hace lo mismo con los que han caído
/// con fuerza, para poder comparar: un filtro que deja fuera muchas subidas solo es
/// malo si no deja fuera otras tantas caídas.
library;

import 'dart:math' as math;

import '../datos/serie.dart';
import '../datos/valores.dart';
import 'escaneo.dart' show motivoOcupado, subidaFuerte;
import 'estrategia.dart';
import 'indicadores.dart';
import 'prediccion.dart' show diaRadar;

/// Motivos por los que una subida fuerte no estaba en la cartera, de "la tenía" a "ni
/// la miro".
const causasEscapada = <String, String>{
  'cogida': 'La tenía en la cartera',
  'fuera': 'La seguía fuera de la cartera',
  'orden': 'Tenía orden de compra y no entró',
  'sin_hueco': 'Tenía señal, pero no le puse orden',
  'descartada': 'La descarté por puntuación',
  'filtro': 'No la analizo',
};

/// Cada condición dicha dentro de una frase: «le faltaba ...», «le restaba ...».
const _enFrase = <String, String>{
  'tendencia_alcista': 'la tendencia alcista',
  'sobre_mm14': 'estar sobre su media de 14 sesiones',
  'cruce_mm14_mm50': 'el cruce de la media de 14 sobre la de 50',
  'rsi_sano': 'un RSI sano',
  'macd_creciente': 'el MACD creciente',
  'volumen_alto': 'el volumen alto',
  'rebote_mm50': 'el rebote en la media de 50',
  'sobrecompra': 'la sobrecompra',
  'bajo_mm200': 'estar bajo su media de 200 sesiones',
  'demasiado_estirado': 'estar demasiado estirada',
  'mercado_bajista': 'el mercado bajista',
  'vela_alcista': 'una vela alcista',
  'vela_bajista': 'una vela bajista',
  'ruptura_maximos': 'la ruptura de máximos',
  'cruce_dorado': 'el cruce dorado',
  'noticias_positivas': 'las noticias a favor',
  'noticias_negativas': 'las noticias en contra',
  'dividendo_proximo': 'el dividendo próximo',
};

/// Una condición a favor que no se cumplía, dicha en corto.
const _sinCondicion = <String, String>{
  'tendencia_alcista': 'Sin tendencia alcista',
  'sobre_mm14': 'Bajo su media de 14',
  'cruce_mm14_mm50': 'Sin cruce 14/50',
  'rsi_sano': 'Sin RSI sano',
  'macd_creciente': 'Sin MACD creciente',
  'volumen_alto': 'Sin volumen alto',
  'rebote_mm50': 'Sin rebote en la media de 50',
  'vela_alcista': 'Sin vela alcista',
  'ruptura_maximos': 'Sin ruptura de máximos',
  'cruce_dorado': 'Sin cruce dorado',
};

/// Nombre corto de un motivo de descarte según el peso de la condición: si resta, la
/// condición tal cual («Bajo media 200»); si suma, que faltaba («Sin tendencia alcista»).
String etiquetaDeMotivo(String condicion, double peso) {
  final nombre = nombreCorto[condicion] ?? condicion;
  return peso < 0 ? nombre : (_sinCondicion[condicion] ?? 'Le faltaba: $nombre');
}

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
  return neg ? '−$r' : r;
}

String _p(double x, String moneda) => '${_n(x, x.abs() < 100 ? 3 : 2)} $moneda';
String _fecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Repasa la sesión [sesion] (ya cerrada) de una bolsa.
///
/// [enCartera] y [fueraDeCartera]: valores que el simulador tenía durante esa sesión,
/// en la cartera o en las simulaciones de fuera; [compradasEnSesion], los que compró
/// ese mismo día. [rankingPrevio]: el ranking que se
/// guardó con el cierre anterior (si es de ese día se usa su puntuación, que incluye las
/// noticias; si no, se vuelve a calcular con las velas). [plan]: las órdenes que se
/// pusieron para esa sesión. [radarPrevio]: lo que decía el radar la víspera.
/// [noticias]: valores con una noticia a favor en el foco antes de la sesión.
/// [escaneo]: el escaneo de esa misma sesión, con lo que decidió de cada subida fuerte
/// (la segunda oportunidad de cogerla: comprarla por impulso al verla subir).
Map<String, dynamic> revisarEscapadas({
  required Mercado mercado,
  required Iterable<String> simbolos,
  required Serie? Function(String simbolo) leer,
  required Serie indice,
  required DateTime sesion,
  required Map<String, double> pesos,
  required double umbral,
  required double retroceso,
  required double liquidezMin,
  required bool compraAlMomento,
  required Set<String> enCartera,
  required Set<String> fueraDeCartera,
  required DateTime ahora,
  Set<String> compradasEnSesion = const {},
  Map<String, dynamic>? rankingPrevio,
  Map<String, dynamic>? plan,
  Map<String, dynamic>? radarPrevio,
  Map<String, dynamic>? escaneo,
  Map<String, String> noticias = const {},
}) {
  final usd = mercado == Mercado.eeuu;
  final moneda = usd ? r'$' : '€';
  final iSes = indice.indiceDe(sesion);
  if (iSes < 1) return {'error': 'El índice no tiene esa sesión.'};
  final anterior = indice.velas[iSes - 1].fecha;
  final bajista = mercadoBajistaEn(indice, anterior);

  // Lo que se guardó la víspera, si es de ese día
  final ranking = <String, Map>{};
  var umbralDeAyer = umbral;
  if (rankingPrevio != null &&
      (rankingPrevio['fecha'] as num?)?.toInt() == anterior.millisecondsSinceEpoch) {
    umbralDeAyer = (rankingPrevio['umbral'] as num?)?.toDouble() ?? umbral;
    for (final e in (rankingPrevio['lista'] as List?) ?? const []) {
      if (e is Map && e['simbolo'] is String) ranking[e['simbolo'] as String] = e;
    }
  }
  Map<String, Map>? ordenesDelPlan;
  var huecosDelPlan = 0;
  if (plan != null && (plan['sesion'] as num?)?.toInt() == sesion.millisecondsSinceEpoch) {
    ordenesDelPlan = {
      for (final o in (plan['ordenes'] as List?) ?? const [])
        if (o is Map && o['simbolo'] is String) o['simbolo'] as String: o
    };
    huecosDelPlan = (plan['huecos'] as num?)?.toInt() ?? 0;
  }
  final puestoRadar = <String, int>{};
  final pRadar = <String, double>{};
  var enRadar = 0;
  if (radarPrevio != null && (radarPrevio['dia'] as num?)?.toInt() == diaRadar(anterior)) {
    final lista = (radarPrevio['lista'] as List?) ?? const [];
    enRadar = lista.length;
    for (var k = 0; k < lista.length; k++) {
      final f = lista[k];
      if (f is Map && f['simbolo'] is String) {
        puestoRadar[f['simbolo'] as String] = k + 1;
        pRadar[f['simbolo'] as String] = ((f['pSube'] as num?) ?? 0).toDouble();
      }
    }
  }

  // Lo que dijo el escáner de esa sesión sobre comprarla por impulso
  final delEscaner = <String, Map>{};
  if (escaneo != null && (escaneo['sesion'] as num?)?.toInt() == sesion.millisecondsSinceEpoch) {
    for (final f in (escaneo['fuertes'] as List?) ?? const []) {
      if (f is Map && f['simbolo'] is String) delEscaner[f['simbolo'] as String] = f;
    }
  }

  /// Por qué [simbolo] no estaba en la cartera al empezar la sesión.
  Map<String, dynamic> clasificar(String simbolo, Serie s, int i) {
    final eseDia = compradasEnSesion.contains(simbolo);
    if (enCartera.contains(simbolo)) {
      return {
        'causa': 'cogida',
        'titulo': eseDia ? 'La compré esa misma sesión.' : 'La tenía en la cartera.',
        'explicacion': '',
      };
    }
    if (fueraDeCartera.contains(simbolo)) {
      return {
        'causa': 'fuera',
        'titulo': eseDia
            ? 'La compré esa misma sesión, fuera de la cartera.'
            : 'La seguía fuera de la cartera.',
        'explicacion': 'Estaba entre mis simulaciones de fuera de la cartera: tenía señal o '
            'se quedaba cerca, pero no había hueco o no llegaba al umbral. Su resultado '
            'cuenta para aprender, no para el capital.',
      };
    }
    final ind = Indicadores.de(s);
    final j = i - 1; // la víspera: lo que sabía antes de la subida
    final filtro = filtroDeCalidad(s, ind, j, liquidezMin: liquidezMin);
    if (filtro != null) {
      final liquidez = ind.liquidez20[j] ?? 0;
      final texto = switch (filtro) {
        'liquidez' => 'se negocia poco: unos ${_n(liquidez, 0)} $moneda al día, y necesito '
            '${_n(liquidezMin, 0)} para que mis compras no muevan el precio',
        'precio' => 'cotiza por debajo de ${_n(precioMinimo)} $moneda',
        'historia' => 'no tiene las 200 sesiones de historia que necesito para ver su tendencia',
        _ => 'sus datos de las últimas semanas tienen saltos que no me fío de analizar',
      };
      final corto = switch (filtro) {
        'liquidez' => 'se negocia poco',
        'precio' => 'precio demasiado bajo',
        'historia' => 'poca historia',
        _ => 'datos dudosos',
      };
      return {
        'causa': 'filtro',
        'filtro': filtro,
        'titulo': 'No la analizo: $corto.',
        'explicacion': 'No la tenía entre mis candidatas porque $texto.'
            '${filtro == 'liquidez' || filtro == 'precio' ? ' Por lo mismo tampoco la compro por impulso cuando la veo subir.' : ''}',
      };
    }

    // Lo que pensaba de ella con el cierre de la víspera
    final guardado = ranking[simbolo];
    Map<String, bool> cond;
    double punt;
    if (guardado != null && guardado['cond'] is Map) {
      cond = (guardado['cond'] as Map).map((k, v) => MapEntry(k as String, v == true));
      punt = ((guardado['punt'] as num?) ?? puntuar(cond, pesos)).toDouble();
    } else {
      cond = condicionesEn(s, ind, j, mercadoBajista: bajista, liquidezMin: liquidezMin) ?? {};
      punt = puntuar(cond, pesos);
    }
    final faltaba = [
      for (final e in pesos.entries)
        if (e.value > 0.05 && cond[e.key] != true && condicionesTecnicas.contains(e.key)) e
    ]..sort((a, b) => b.value.compareTo(a.value));
    final restaba = [
      for (final e in pesos.entries)
        if (e.value < -0.05 && cond[e.key] == true) e
    ]..sort((a, b) => a.value.compareTo(b.value));
    String nombre(MapEntry<String, double> e) =>
        '${nombreCorto[e.key] ?? e.key} (${e.value > 0 ? '+' : '−'}${_n(e.value.abs(), 1)})';
    final base = <String, dynamic>{
      'punt': punt,
      'umbral': umbralDeAyer,
      'falta': [for (final e in faltaba.take(3)) nombreCorto[e.key] ?? e.key],
      'resta': [for (final e in restaba.take(3)) nombreCorto[e.key] ?? e.key],
    };

    if (punt < umbralDeAyer) {
      final partes = <String>[
        'Con el cierre del ${_fecha(anterior)} tenía ${_n(punt, 1)} puntos y para comprar '
            'hacen falta ${_n(umbralDeAyer, 1)}.',
        if (faltaba.isNotEmpty) 'Le faltaba: ${faltaba.take(3).map(nombre).join(', ')}.',
        if (restaba.isNotEmpty) 'Le restaba: ${restaba.take(3).map(nombre).join(', ')}.',
      ];
      // El motivo que más pesa: lo que más restaba o lo que más le faltaba
      final principal = motivoPrincipal(cond, pesos);
      final porQue = principal == null
          ? 'no sumaba lo suficiente'
          : '${principal.resta ? 'le restaba' : 'le faltaba'} '
              '${_enFrase[principal.condicion] ?? (nombreCorto[principal.condicion] ?? principal.condicion).toLowerCase()}';
      final porPoco = umbralDeAyer - punt <= 1.0;
      return {
        ...base,
        'causa': 'descartada',
        if (principal != null) 'motivo': principal.condicion,
        'titulo': 'La descarté${porPoco ? ' por poco' : ''}: ${_n(punt, 1)} puntos de '
            '${_n(umbralDeAyer, 1)} ($porQue).',
        'explicacion': partes.join(' '),
      };
    }

    // Tenía señal de compra
    final atr = ind.atr14[j] ?? 0;
    final cierre = s.velas[j].cierre;
    final previsto = planOrden(cierre, atr, retroceso, usd: usd);
    final v = s.velas[i];
    final orden = ordenesDelPlan?[simbolo];
    if (ordenesDelPlan != null && orden == null) {
      return {
        ...base,
        'causa': 'sin_hueco',
        'titulo': 'Tenía señal, pero no le puse orden.',
        'explicacion': 'Con el cierre del ${_fecha(anterior)} tenía ${_n(punt, 1)} puntos (el '
            'umbral era ${_n(umbralDeAyer, 1)}), pero no le puse orden de compra: '
            '${huecosDelPlan <= 0 ? 'la cartera estaba completa' : 'los huecos libres fueron para otras con más puntuación'}.',
      };
    }
    final entrada = ((orden?['entrada'] as num?) ?? previsto.entrada).toDouble();
    if (v.minimo <= entrada) {
      return {
        ...base,
        'causa': orden == null ? 'sin_hueco' : 'orden',
        'titulo': orden == null
            ? 'Tenía señal, pero no la tenía entre mis órdenes.'
            : 'Tenía orden de compra y no llegó a ejecutarse.',
        'explicacion': 'Tenía ${_n(punt, 1)} puntos (umbral ${_n(umbralDeAyer, 1)}) y el precio '
            'pasó por mi precio de compra (${_p(entrada, moneda)}; el mínimo del día fue '
            '${_p(v.minimo, moneda)}). '
            '${orden == null ? 'No estaba entre mis órdenes de ese día: la cartera estaba completa o había otras con más puntuación.' : 'La orden no se ejecutó: se puso con la sesión ya empezada o no estaba mirando en ese momento.'}',
      };
    }
    final disparo = cierre + Riesgo.escapeMinAtr * atr, tope = cierre + Riesgo.escapeMaxAtr * atr;
    final String alMomento;
    if (!compraAlMomento) {
      alMomento = 'La compra al momento está desactivada en Configuración.';
    } else if (v.apertura > tope) {
      alMomento = 'Tampoco la compré al momento: abrió ya en ${_p(v.apertura, moneda)}, por '
          'encima de mi tope (${_p(tope, moneda)}). No persigo huecos de apertura.';
    } else if (v.maximo >= disparo) {
      alMomento = 'Pasó por mi zona de compra al momento (de ${_p(disparo, moneda)} a '
          '${_p(tope, moneda)}) y no la cogí: reviso los precios cada 5 a 20 minutos, y solo '
          'con la app o su tarea en segundo plano activas.';
    } else {
      alMomento = 'No llegó a mi nivel de compra al momento (${_p(disparo, moneda)}).';
    }
    return {
      ...base,
      'causa': 'orden',
      'titulo': 'Tenía ${orden == null ? 'señal' : 'orden'} a ${_p(entrada, moneda)} y no bajó hasta ahí.',
      'explicacion': 'Tenía ${_n(punt, 1)} puntos (umbral ${_n(umbralDeAyer, 1)}) y '
          '${orden == null ? 'mi precio de compra era' : 'una orden de compra a'} '
          '${_p(entrada, moneda)}, pero no bajó hasta ahí: el mínimo del día fue '
          '${_p(v.minimo, moneda)}. $alMomento',
    };
  }

  final subidas = <Map<String, dynamic>>[];
  final cuenta = <String, int>{}, cuentaCaidas = <String, int>{};
  final porMotivo = <String, int>{}, porMotivoCaidas = <String, int>{};
  var conDatos = 0, conSesion = 0, caidas = 0, impulsoAlCierre = 0;
  for (final simbolo in simbolos) {
    final s = leer(simbolo);
    if (s == null || s.velas.length < 30) continue;
    conDatos++;
    final i = s.indiceDe(sesion);
    if (i < 1 || s.velas[i - 1].cierre <= 0) continue;
    conSesion++;
    final varDia = (s.velas[i].cierre / s.velas[i - 1].cierre - 1) * 100;
    if (varDia.abs() < subidaFuerte || varDia.abs() > 60) continue;
    final r = clasificar(simbolo, s, i);
    final causa = r['causa'] as String;
    final motivo = r['motivo'] as String?;
    if (varDia < 0) {
      caidas++;
      cuentaCaidas[causa] = (cuentaCaidas[causa] ?? 0) + 1;
      if (motivo != null) porMotivoCaidas[motivo] = (porMotivoCaidas[motivo] ?? 0) + 1;
      continue;
    }
    cuenta[causa] = (cuenta[causa] ?? 0) + 1;
    if (motivo != null) porMotivo[motivo] = (porMotivo[motivo] ?? 0) + 1;

    // La segunda oportunidad: lo que decidió el escáner al verla subir
    String? impulso;
    final e = delEscaner[simbolo];
    final cierraElFiltro = r['filtro'] == 'liquidez' || r['filtro'] == 'precio';
    if (e != null && causa != 'cogida' && causa != 'fuera' && !cierraElFiltro) {
      final todos = [
        for (final x in (e['motivos'] as List?) ?? const [])
          if (x is String) x
      ];
      // «Ya lo tengo o tengo una orden» habla del momento del escaneo (puede ser una orden
      // puesta después del cierre, para la sesión siguiente): no explica la sesión repasada
      final fallos = todos.where((x) => x != motivoOcupado).toList();
      final cumplia = e['senal'] == true || (todos.isNotEmpty && fallos.isEmpty);
      if (cumplia) {
        // Con una orden puesta para esa sesión, lo suyo era la compra al momento (ya explicada)
        if (causa != 'orden') {
          impulsoAlCierre++;
          impulso = 'Al cierre sí cumplía mis reglas de compra por impulso (subida fuerte que '
              'supera el máximo de la víspera, con volumen), pero no la compré durante la '
              'sesión: cuando la miré todavía no las cumplía, o no estaba analizando en ese '
              'momento (repaso la bolsa cada 15 minutos, con la app o su tarea en segundo plano '
              'activas).';
        }
      } else if (fallos.isNotEmpty) {
        impulso = 'Tampoco la compré por impulso al verla subir: ${fallos.join('; ')}.';
      }
    }
    final puesto = puestoRadar[simbolo];
    subidas.add({
      ...r,
      'simbolo': simbolo,
      'empresa': nombreDe(simbolo),
      'var': varDia,
      'cierre': s.velas[i].cierre,
      if (impulso != null) 'impulso': impulso,
      if (puesto != null) 'radarPuesto': puesto,
      if (puesto != null) 'radarDe': enRadar,
      if (puesto != null) 'radarSube': pRadar[simbolo],
      if (noticias[simbolo] != null) 'noticia': noticias[simbolo],
    });
  }
  // Primero las que más enseñan (tenía orden o señal, las descarté) y al final las que ni
  // analizo; dentro de cada grupo, de mayor a menor subida
  const grupos = ['orden', 'sin_hueco', 'descartada', 'fuera', 'cogida', 'filtro'];
  subidas.sort((a, b) {
    final porGrupo =
        grupos.indexOf(a['causa'] as String).compareTo(grupos.indexOf(b['causa'] as String));
    return porGrupo != 0 ? porGrupo : (b['var'] as double).compareTo(a['var'] as double);
  });

  final total = subidas.length;
  final cogidas = cuenta['cogida'] ?? 0;
  final escapadas = total - cogidas;
  String n(String causa, String uno, String varios) {
    final k = cuenta[causa] ?? 0;
    return k == 0 ? '' : '$k ${k == 1 ? uno : varios}';
  }

  final partes = [
    n('descartada', 'la había descartado por puntuación', 'las había descartado por puntuación'),
    n('orden', 'tenía orden o señal y no entró', 'tenían orden o señal y no entraron'),
    n('sin_hueco', 'tenía señal, pero no orden', 'tenían señal, pero no orden'),
    n('fuera', 'la seguía fuera de la cartera', 'las seguía fuera de la cartera'),
    n('filtro', 'no la analizo (poca liquidez, precio o historia)',
        'no las analizo (poca liquidez, precio o historia)'),
  ].where((x) => x.isNotEmpty).toList();
  final resumen = StringBuffer();
  if (total == 0) {
    resumen.write('Ningún valor subió un ${_n(subidaFuerte, 0)} % o más.');
  } else {
    resumen.write('$total ${total == 1 ? 'valor subió' : 'valores subieron'} un '
        '${_n(subidaFuerte, 0)} % o más. ');
    resumen.write(cogidas == 0
        ? 'No tenía ninguno. '
        : 'Tenía $cogidas en la cartera. ');
    if (escapadas > 0) {
      resumen.write('Se me ${escapadas == 1 ? 'escapó' : 'escaparon'} $escapadas: '
          '${partes.join('; ')}.');
    }
  }
  if (impulsoAlCierre > 0) {
    resumen.write(' $impulsoAlCierre ${impulsoAlCierre == 1 ? 'cumplía' : 'cumplían'} al cierre mis '
        'reglas de compra por impulso y no ${impulsoAlCierre == 1 ? 'la' : 'las'} cogí durante la '
        'sesión.');
  }
  // La otra cara: de lo que dejé fuera, cuánto cayó con fuerza
  final descSube = cuenta['descartada'] ?? 0, descCae = cuentaCaidas['descartada'] ?? 0;
  if (descSube + descCae > 0) {
    resumen.write(' De lo que descarté por puntuación, $descSube '
        '${descSube == 1 ? 'subió' : 'subieron'} con fuerza y $descCae '
        '${descCae == 1 ? 'cayó' : 'cayeron'} con fuerza.');
  }
  final dentroCae = cuentaCaidas['cogida'] ?? 0;
  if (dentroCae > 0) {
    resumen.write(' De lo que tenía en la cartera, $dentroCae '
        '${dentroCae == 1 ? 'cayó' : 'cayeron'} un ${_n(subidaFuerte, 0)} % o más.');
  }
  // Lo que no se puede repasar: valores sin la vela de esa sesión
  final sinSesion = conDatos - conSesion;
  if (sinSesion > 0) {
    resumen.write(' De $sinSesion ${sinSesion == 1 ? 'valor' : 'valores'} no tengo los datos de '
        'esa sesión (no cotizaron o no se descargaron): no sé si subieron.');
  }

  return {
    'mercado': mercado.name,
    'etiqueta': nombreMercado(mercado),
    'sesion': sesion.millisecondsSinceEpoch,
    'anterior': anterior.millisecondsSinceEpoch,
    'hora': ahora.millisecondsSinceEpoch,
    'conDatos': conDatos,
    'conSesion': conSesion,
    'subidas': subidas,
    'total': total,
    'cogidas': cogidas,
    'escapadas': escapadas,
    'caidas': caidas,
    'cuenta': cuenta,
    'cuentaCaidas': cuentaCaidas,
    'motivos': porMotivo,
    'motivosCaidas': porMotivoCaidas,
    'impulsoAlCierre': impulsoAlCierre,
    'conEscaner': delEscaner.isNotEmpty,
    'conRanking': ranking.isNotEmpty,
    'conPlan': ordenesDelPlan != null,
    'resumen': resumen.toString(),
  };
}

/// Suma las cuentas por causa de las últimas sesiones repasadas: subidas fuertes que no
/// tenía y, al lado, caídas fuertes con la misma causa.
Map<String, dynamic> acumularEscapadas(List sesiones) {
  final sube = <String, int>{}, cae = <String, int>{};
  final motivosSube = <String, int>{}, motivosCae = <String, int>{};
  void sumar(Map<String, int> total, Object? parte) {
    if (parte is! Map) return;
    parte.forEach((k, v) {
      if (k is String && v is num) total[k] = (total[k] ?? 0) + v.toInt();
    });
  }

  var n = 0;
  for (final s in sesiones) {
    if (s is! Map) continue;
    n++;
    sumar(sube, s['cuenta']);
    sumar(cae, s['cuentaCaidas']);
    sumar(motivosSube, s['motivos']);
    sumar(motivosCae, s['motivosCaidas']);
  }
  return {
    'sesiones': n,
    'subidas': sube,
    'caidas': cae,
    'motivos': motivosSube,
    'motivosCaidas': motivosCae,
  };
}

/// Un motivo principal de descarte con las subidas y las caídas fuertes que dejó fuera.
class MotivoRepetido {
  final String condicion;
  final int suben, caen;
  const MotivoRepetido(this.condicion, this.suben, this.caen);
}

/// Los motivos principales de descarte que más se repiten en lo acumulado
/// ([acumularEscapadas]), de más a menos casos.
List<MotivoRepetido> motivosQueSeRepiten(Map<String, dynamic> acumulado, {int cuantos = 5}) {
  final sube = (acumulado['motivos'] as Map?) ?? const {};
  final cae = (acumulado['motivosCaidas'] as Map?) ?? const {};
  final filas = [
    for (final k in {...sube.keys, ...cae.keys})
      MotivoRepetido(k as String, (sube[k] as num?)?.toInt() ?? 0, (cae[k] as num?)?.toInt() ?? 0)
  ]..sort((a, b) {
      final porTotal = (b.suben + b.caen).compareTo(a.suben + a.caen);
      return porTotal != 0 ? porTotal : a.condicion.compareTo(b.condicion);
    });
  return filas.take(cuantos).toList();
}

/// Lo que dice el histórico de un motivo de descarte ([medicion] es lo que devuelve la
/// medición diaria de una bolsa, `medirCaptura`): los días en que un valor se quedó
/// fuera sobre todo por [motivo], cuántas veces subió o cayó con fuerza al día
/// siguiente, comparado con un día cualquiera. Vacío si no hay datos bastantes.
String historicoDelMotivo(Map? medicion, String? motivo) {
  final m = motivo == null ? null : (medicion?['motivos'] as Map?)?[motivo];
  if (medicion == null || m is! Map) return '';
  final dias = (m['dias'] as num?)?.toInt() ?? 0;
  final sube = (m['subePct'] as num?)?.toDouble() ?? 0;
  final cae = (m['caePct'] as num?)?.toDouble() ?? 0;
  final baseSube = (medicion['cualquierDiaSubePct'] as num?)?.toDouble() ?? 0;
  final baseCae = (medicion['cualquierDiaCaePct'] as num?)?.toDouble() ?? 0;
  if (dias < 300 || cae <= 0 || baseSube <= 0 || baseCae <= 0) return '';
  final proporcion = (sube / cae) / (baseSube / baseCae);
  final String lectura;
  if (proporcion > 1.2) {
    lectura = 'Por este motivo se quedan fuera más subidas que caídas de lo normal: es un '
        'descarte a revisar.';
  } else if (proporcion < 1 / 1.2) {
    lectura = 'Por este motivo se quedan fuera más caídas que subidas de lo normal: es un '
        'descarte que protege.';
  } else {
    lectura = 'Suben y caen con fuerza en la misma proporción que un día cualquiera: con lo '
        'que se sabía la víspera, esta subida no se distinguía de una caída.';
  }
  return 'En el histórico desde ${medicion['desde']}, de cada 100 veces que descarté un valor '
      'sobre todo por este motivo (${_n(dias.toDouble(), 0)} casos), al día siguiente subió con '
      'fuerza ${_n(sube, 1)} y cayó con fuerza ${_n(cae, 1)}; un día cualquiera, '
      '${_n(baseSube, 1)} y ${_n(baseCae, 1)}. $lectura';
}

/// «En la última sesión repasada» o «En las últimas N sesiones repasadas».
String sesionesRepasadas(int n, {bool conEn = true}) => n == 1
    ? '${conEn ? 'En la ' : ''}última sesión repasada'
    : '${conEn ? 'En las ' : ''}últimas $n sesiones repasadas';

/// Lo que se saca en claro de lo acumulado ([acumularEscapadas]): de las subidas
/// fuertes de valores que analizo, en cuántas tenía el valor o una señal de compra, y lo
/// mismo con las caídas fuertes. Si la puntuación elige bien, estará más veces en las
/// que suben que en las que caen. Con pocos casos no concluye nada.
String conclusionDeEscapadas(Map<String, dynamic> acumulado) {
  int suma(Map m, List<String> causas) {
    var t = 0;
    for (final k in causas) {
      t += (m[k] as num?)?.toInt() ?? 0;
    }
    return t;
  }

  final sube = (acumulado['subidas'] as Map?) ?? const {};
  final cae = (acumulado['caidas'] as Map?) ?? const {};
  const conSenal = ['cogida', 'fuera', 'orden', 'sin_hueco'];
  final sSi = suma(sube, conSenal), cSi = suma(cae, conSenal);
  final nS = sSi + suma(sube, const ['descartada']), nC = cSi + suma(cae, const ['descartada']);
  if (nS + nC == 0) return '';
  final base = 'De $nS ${nS == 1 ? 'subida fuerte' : 'subidas fuertes'} de valores que analizo, '
      'tenía el valor o una señal de compra en $sSi; de $nC '
      '${nC == 1 ? 'caída fuerte' : 'caídas fuertes'}, en $cSi.';
  if (nS < 30 || nC < 30) {
    return '$base Aún son pocos casos para sacar una conclusión (hacen falta al menos 30 de '
        'cada).';
  }
  final pS = sSi / nS, pC = cSi / nC;
  final p = (sSi + cSi) / (nS + nC);
  final margen = 2 * math.sqrt(p * (1 - p) * (1 / nS + 1 / nC));
  if (pS - pC > margen) {
    return '$base Estoy más veces en las que suben que en las que caen: la puntuación separa '
        'algo las unas de las otras.';
  }
  if (pC - pS > margen) {
    return '$base Estoy más veces en las que caen que en las que suben: la puntuación está '
        'eligiendo mal, y es lo primero que hay que revisar.';
  }
  return '$base La diferencia no es clara: la puntuación no distingue las que van a subir con '
      'fuerza de las que van a caer con fuerza.';
}
