/// Aprendizaje autónomo.
///
/// Cada vez que se cierra una operación:
/// 1. Se diagnostica qué pasó (lección).
/// 2. Se mide el resultado en "R" (veces el riesgo asumido).
/// 3. Las condiciones que estaban presentes ganan peso si el resultado fue
///    mejor que la media, y lo pierden si fue peor.
/// 4. Si las últimas operaciones van mal, sube el umbral (es más exigente);
///    si van bien, lo baja un poco.
library;

import '../analisis/estrategia.dart';

class Aprendizaje {
  static const tasa = 0.04; // cuánto cambia un peso en cada operación
  static const pesoMin = -5.0, pesoMax = 5.0;
  static const umbralMin = 3.0, umbralMax = 6.5;

  /// Ajusta los pesos y devuelve la nueva media de R.
  static double aprender({
    required Map<String, double> pesos,
    required Map<String, bool> condiciones,
    required double multiploR,
    required double mediaR,
  }) {
    final r = multiploR.clamp(-1.5, 3.0).toDouble();
    final sorpresa = r - mediaR; // mejor o peor de lo habitual
    condiciones.forEach((c, presente) {
      if (!presente || !pesos.containsKey(c)) return;
      pesos[c] = (pesos[c]! + tasa * sorpresa).clamp(pesoMin, pesoMax).toDouble();
    });
    return mediaR * 0.95 + r * 0.05;
  }

  /// Ajuste del umbral según las últimas operaciones (en R): más exigente si
  /// van mal, menos si van bien, y si van normal vuelve poco a poco al inicial.
  static double ajustarUmbral(double umbral, List<double> ultimasR) {
    if (ultimasR.length < 10) return umbral;
    final m = ultimasR.reduce((a, b) => a + b) / ultimasR.length;
    if (m < -0.1) return (umbral + 0.1).clamp(umbralMin, umbralMax).toDouble();
    if (m > 0.2) return (umbral - 0.1).clamp(umbralMin, umbralMax).toDouble();
    return (umbral + (umbralInicial - umbral) * 0.05).clamp(umbralMin, umbralMax).toDouble();
  }

  /// Aprende de sus previsiones de entrada: si las órdenes casi nunca llegan
  /// a su precio, pone el siguiente precio de compra más cerca del cierre; si
  /// se ejecutan casi siempre, lo baja un poco para comprar mejor. Busca que
  /// se cumplan unas dos de cada tres.
  static double ajustarRetroceso(double retroceso, {required bool ejecutada}) =>
      (ejecutada ? retroceso + 0.01 : retroceso - 0.02).clamp(0.0, 0.75).toDouble();

  /// Describe en palabras los cambios de peso más importantes.
  static List<String> cambiosDePesos(Map<String, double> antes, Map<String, double> despues,
      {double minimo = 0.005, int maximo = 5}) {
    final difs = <MapEntry<String, double>>[];
    for (final k in despues.keys) {
      final d = (despues[k] ?? 0) - (antes[k] ?? 0);
      if (d.abs() >= minimo) difs.add(MapEntry(k, d));
    }
    difs.sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    String num(double x) => x.toStringAsFixed(2).replaceAll('.', ',').replaceAll('-', '−');
    String frase(String clave) {
      final a = antes[clave] ?? 0, d = despues[clave] ?? 0;
      final nombre = '«${nombreCorto[clave] ?? clave}»';
      final String verbo;
      if (a < 0 && d < 0) {
        verbo = d > a ? 'Penalizo menos $nombre' : 'Penalizo más $nombre';
      } else if (a >= 0 && d >= 0) {
        verbo = d > a ? 'Doy más peso a $nombre' : 'Doy menos peso a $nombre';
      } else {
        verbo = d > a ? '$nombre pasa de restar a sumar' : '$nombre pasa de sumar a restar';
      }
      return '$verbo (${num(a)} → ${num(d)})';
    }

    return [for (final e in difs.take(maximo)) frase(e.key)];
  }

  /// Un resultado imposible (multiplicar o dividir el precio por 3 en pocos
  /// días) es casi siempre un error de datos: no se aprende de él.
  static bool resultadoSospechoso(double entrada, double salida) {
    final r = salida / entrada;
    return r > 3 || r < 1 / 3;
  }

  /// Explicación de por qué salió mal (o bien) una operación.
  static String leccion({
    required bool acierto,
    required String motivoSalida,
    required double variacionIbexPct,
    required Map<String, bool> condiciones,
    required Map<String, double> pesos,
  }) {
    final presentes = condiciones.entries
        .where((e) => e.value && (pesos[e.key] ?? 0) > 0)
        .map((e) => nombreCorto[e.key] ?? e.key)
        .join(', ');

    // Vendida en un stop que ya se había subido (al precio de compra o por encima)
    final enStopSubido =
        motivoSalida == 'stop subido' || motivoSalida == 'stop en precio de entrada';

    if (acierto) {
      if (motivoSalida == 'objetivo alcanzado' || motivoSalida == 'hueco sobre el objetivo') {
        return 'Acierto completo: llegó al objetivo. Refuerzo las señales que lo anticiparon: $presentes.';
      }
      if (enStopSubido) {
        return 'Acierto parcial: iba ganando más, se dio la vuelta y vendí en el stop que había '
            'ido subiendo; así conservé parte de la ganancia. '
            '${presentes.isEmpty ? '' : 'Las señales $presentes ganan algo de peso.'}';
      }
      return 'Acierto parcial ($motivoSalida). Las señales $presentes ganan algo de peso.';
    }
    if (enStopSubido) {
      return 'Sin acierto, pero sin daño: llegó a ganar lo que arriesgaba, se dio la vuelta y '
          'salí en el stop subido, cerca del precio de compra. '
          '${presentes.isEmpty ? '' : 'Apenas cambia el peso de: $presentes.'}';
    }

    final causas = <String>[];
    if (motivoSalida == 'hueco bajo el stop') {
      causas.add('abrió por debajo del stop: hubo una noticia o un evento fuera de horario');
    }
    if (variacionIbexPct <= -2) {
      causas.add('todo el mercado cayó un ${variacionIbexPct.abs().toStringAsFixed(1)} % mientras estaba dentro, '
          'así que el fallo es más del mercado que del valor');
    }
    if (motivoSalida == 'tiempo máximo') {
      causas.add('no tuvo impulso en el plazo máximo');
    }
    if (motivoSalida == 'stop subido (pérdida recortada)') {
      causas.add('subió algo y se dio la vuelta antes de ganar lo que arriesgaba; el stop, '
          'que ya había subido, recortó la pérdida');
    }
    if (condiciones['noticias_negativas'] == true) {
      causas.add('entré a pesar de noticias negativas');
    }
    if (condiciones['demasiado_estirado'] == true || condiciones['sobrecompra'] == true) {
      causas.add('compré con el precio ya muy subido');
    }
    if (condiciones['mercado_bajista'] == true) {
      causas.add('compré con el mercado en tendencia bajista');
    }
    if (causas.isEmpty) {
      causas.add('la señal técnica no se confirmó: el valor no siguió subiendo');
    }
    return 'Error: ${causas.join('; ')}. '
        '${presentes.isEmpty ? '' : 'Bajo el peso de: $presentes.'}';
  }
}
