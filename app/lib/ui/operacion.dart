import 'package:flutter/material.dart';

import '../analisis/estrategia.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'historial.dart' show filasDeStop, fmtDiaMes;

String _conSigno(double x) => '${signo(x)}${pct(x)}';

/// Cómo se compró, en pocas palabras (vacío si fue una orden normal).
String comoSeCompro({required bool ruptura, required String origen, required bool intradia}) {
  if (ruptura) return 'por una subida fuerte';
  if (origen == 'noticia') return 'por una noticia';
  if (origen == 'escape') return 'al momento, al ver que se iba hacia arriba';
  if (intradia) return 'a mitad de sesión';
  return '';
}

/// Las subidas del stop de una operación abierta, una por línea: «03/11 · de 13,40 € a
/// 13,72 €». Si son muchas, la primera y las cuatro últimas.
List<String> subidasDelStop(Posicion p) {
  final mon = monedaDe(p.simbolo);
  final lineas = <String>[];
  var antes = p.stopInicial;
  for (final x in p.cambiosStop) {
    lineas.add('${fmtDiaMes(x.fecha)} · de ${fmtPrecio(antes, mon)} a ${fmtPrecio(x.stop, mon)}');
    antes = x.stop;
  }
  if (lineas.length <= 6) return lineas;
  return [lineas.first, '…', ...lineas.sublist(lineas.length - 4)];
}

/// Lo que explica la ficha de una operación abierta sobre su stop: si se ha movido,
/// qué pasa si se vende ahí y con qué cierre volvería a subir.
String fraseDelStop(Posicion p) {
  final mon = monedaDe(p.simbolo);
  // Con el objetivo móvil el stop puede seguir subiendo más allá del objetivo de hoy
  final proximo = cierreParaSubirElStop(
      entrada: p.entrada,
      stopInicial: p.stopInicial,
      stopActual: p.stop,
      objetivo: p.objetivoMovil ? p.entrada + 40 * (p.entrada - p.stopInicial) : p.objetivo,
      usd: p.enDolares);
  final siVende = p.resultadoPctSiVendeA(p.stop);
  final enEuros = p.coste * siVende / 100;
  final resultado = '${_conSigno(siVende)} (${signo(enEuros)}${euros(enEuros)})';
  if (!p.stopSubido) {
    return 'El stop sigue donde lo puse al comprar: si el precio baja hasta ahí, vendo y la '
        'operación acaba en $resultado. '
        '${proximo == null ? '' : 'Empezará a subir cuando una sesión cierre en ${fmtPrecio(proximo, mon)} o más. '}'
        'Sube la mitad de lo que suba el valor; cuando la operación gana lo que arriesga, pasa '
        'al precio de compra, y desde que gana ${numero(Riesgo.stopDesde2, 0)} veces lo '
        'arriesgado sube tres cuartos. Nunca lo bajo.';
  }
  final veces = p.cambiosStop.length;
  return 'He subido el stop ${veces <= 1 ? 'una vez' : '$veces veces'}; nunca lo bajo. Si el '
      'precio se da la vuelta y baja hasta ahí, vendo y la operación acaba en $resultado; con '
      'el stop inicial habría sido ${_conSigno(p.resultadoPctSiVendeA(p.stopInicial))}. '
      '${proximo == null ? 'Ya no sube más antes de llegar al objetivo.' : 'Volverá a subir cuando una sesión cierre en ${fmtPrecio(proximo, mon)} o más.'}';
}

/// Cuántas sesiones lleva una operación abierta y cuántas le quedan de plazo. Con
/// [movil] (las reglas de la 0.7.8), cumplido el plazo sigue mientras vaya ganando.
String fraseDelPlazo(int sesiones, int plazo, {bool movil = false}) {
  final quedan = plazo - sesiones;
  const salvo = ' Salvo que vaya ganando: entonces la mantengo mientras siga cerrando por '
      'encima del precio de compra (como mucho hasta la sesión ${Riesgo.sesionesTope}).';
  if (movil && quedan <= 0) {
    return 'Lleva $sesiones sesiones: ha cumplido su plazo de $plazo y la mantengo porque va '
        'ganando. La vendo el día que cierre por debajo del precio de compra (o en la sesión '
        '${Riesgo.sesionesTope}, como mucho); mientras tanto la protege su stop.';
  }
  if (sesiones <= 0) {
    return 'El plazo es de $plazo sesiones y aún no ha cerrado ninguna desde la compra: si en '
        'esas $plazo no toca el stop ni el objetivo, vendo al cierre de la última.'
        '${movil ? salvo : ''}';
  }
  final lleva = 'Lleva $sesiones ${sesiones == 1 ? 'sesión' : 'sesiones'} de un plazo de $plazo';
  return (quedan <= 1
          ? '$lleva: si en la próxima no toca el stop ni el objetivo, vendo al cierre.'
          : '$lleva: si en las $quedan que quedan no toca el stop ni el objetivo, vendo al '
              'cierre de la última.') +
      (movil ? salvo : '');
}

/// Las subidas del objetivo de una operación abierta, una por línea (como las del stop).
List<String> subidasDelObjetivo(Posicion p) {
  final mon = monedaDe(p.simbolo);
  final lineas = <String>[];
  var antes = p.objetivoInicial;
  for (final x in p.cambiosObjetivo) {
    lineas.add('${fmtDiaMes(x.fecha)} · de ${fmtPrecio(antes, mon)} a ${fmtPrecio(x.stop, mon)}');
    antes = x.stop;
  }
  if (lineas.length <= 6) return lineas;
  return [lineas.first, '…', ...lineas.sublist(lineas.length - 4)];
}

/// Lo que explica la ficha sobre el objetivo (el precio de venta) de una operación abierta.
String fraseDelObjetivo(Posicion p) {
  if (!p.objetivoMovil) {
    return 'El objetivo de esta operación es fijo: si el precio llega, vendo.';
  }
  final margen = numero(Riesgo.objetivoMargen, 0);
  const cuando = 'mientras el valor sigue con buen ritmo (cierra por encima de su media de 14 '
      'sesiones y esa media va subiendo)';
  if (!p.objetivoSubido) {
    return 'El objetivo no es fijo: $cuando lo voy subiendo, para dejar correr la ganancia. '
        'Lo dejo a $margen veces lo arriesgado por encima del último cierre. Nunca lo bajo.';
  }
  final veces = p.cambiosObjetivo.length;
  return 'He subido el objetivo ${veces <= 1 ? 'una vez' : '$veces veces'} (el inicial era '
      '${fmtPrecio(p.objetivoInicial, monedaDe(p.simbolo))}): $cuando lo dejo a $margen veces '
      'lo arriesgado por encima del último cierre. Nunca lo bajo.';
}

/// Ficha de un valor · operación abierta: entrada, stop inicial y modificado, objetivo
/// (la salida prevista), plazo y cada subida del stop.
class DatosDePosicion extends StatelessWidget {
  final Posicion p;
  const DatosDePosicion(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    final mon = monedaDe(p.simbolo);
    final plazo = p.plazo;
    final como = comoSeCompro(ruptura: p.ruptura, origen: p.origen, intradia: p.intradia);
    final subidas = subidasDelStop(p);
    final subidasObjetivo = subidasDelObjetivo(p);
    const pequena = TextStyle(fontSize: 13);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Dato(p.real ? 'Tu compra' : 'Entrada',
                    '${fmtPrecio(p.precioCompra, mon)}\n${fmtFecha(p.fechaEntrada)}')),
            Expanded(
                child: Dato('Ahora', '${fmtPrecio(p.ultimoPrecio, mon)}\n${_conSigno(p.resultadoPct)}',
                    color: colorDe(p.resultadoPct))),
            Expanded(
                child: Dato('Resultado', '${signo(p.resultadoEur)}${euros(p.resultadoEur)}',
                    color: colorDe(p.resultadoEur))),
          ]),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Dato(
                    'Stop inicial',
                    '${fmtPrecio(p.stopInicial, mon)}\n'
                        '${_conSigno(p.resultadoPctSiVendeA(p.stopInicial))}',
                    color: rojo)),
            Expanded(
                child: Dato(
                    'Stop modificado',
                    p.stopSubido
                        ? '${fmtPrecio(p.stop, mon)}\n${_conSigno(p.resultadoPctSiVendeA(p.stop))}'
                        : 'No se ha\nmovido',
                    // Rojo si vendiendo ahí aún pierde; verde si ya asegura ganancia
                    color: p.stopSubido ? colorDe(p.resultadoPctSiVendeA(p.stop)) : null)),
            Expanded(
                child: Dato(
                    p.objetivoSubido ? 'Objetivo subido' : 'Objetivo (salida)',
                    '${fmtPrecio(p.objetivo, mon)}\n'
                        '${_conSigno(p.resultadoPctSiVendeA(p.objetivo))}',
                    color: verde)),
          ]),
          const SizedBox(height: 10),
          Text(
              p.real
                  ? 'Compraste ${p.acciones} acciones por ${euros(p.coste)} (sin las comisiones '
                      'de tu bróker). Las sigo con las reglas del simulador y te aviso con alarma; '
                      'no vendo por ti. ${fraseDelPlazo(p.sesiones, plazo, movil: p.objetivoMovil)}'
                  : 'Compré ${p.acciones} acciones por ${euros(p.coste)}, comisiones incluidas'
                      '${como.isEmpty ? '' : ' ($como)'}. '
                      '${fraseDelPlazo(p.sesiones, plazo, movil: p.objetivoMovil)}',
              style: pequena),
          const SizedBox(height: 8),
          Text(fraseDelStop(p), style: pequena),
          if (subidas.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Subidas del stop', style: TextStyle(fontSize: 11, color: gris)),
            for (final s in subidas)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(s, style: pequena),
              ),
          ],
          const SizedBox(height: 8),
          Text(fraseDelObjetivo(p), style: pequena),
          if (subidasObjetivo.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Subidas del objetivo', style: TextStyle(fontSize: 11, color: gris)),
            for (final s in subidasObjetivo)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(s, style: pequena),
              ),
          ],
          const SizedBox(height: 8),
          const Text(
              'Los porcentajes son lo que ganaría o perdería la operación vendiendo a ese precio, '
              'con comisiones.',
              style: TextStyle(fontSize: 12, color: gris)),
        ]),
      ),
    );
  }
}

/// Ficha de un valor · operación cerrada: entrada, salida, resultado y lo que hizo el stop.
class DatosDeOperacion extends StatelessWidget {
  final Operacion o;
  const DatosDeOperacion(this.o, {super.key});

  @override
  Widget build(BuildContext context) {
    final mon = o.moneda == 'USD' ? r'$' : '€';
    final como = comoSeCompro(ruptura: o.ruptura, origen: o.origen, intradia: o.intradia);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Dato('Entrada', '${fmtPrecio(o.entrada, mon)}\n${fmtFecha(o.fechaEntrada)}')),
            Expanded(
                child: Dato('Salida', '${fmtPrecio(o.salida, mon)}\n${fmtFecha(o.fechaSalida)}')),
            Expanded(
                child: Dato('Resultado',
                    '${signo(o.resultadoEur)}${euros(o.resultadoEur)}\n${_conSigno(o.resultadoPct)}',
                    color: colorDe(o.resultadoEur))),
          ]),
          const SizedBox(height: 12),
          ...filasDeStop(o),
          if (o.objetivoSubido) ...[
            const SizedBox(height: 8),
            Text(
                'Objetivo inicial ${fmtPrecio(o.objetivoInicial!, mon)}; al vender estaba subido a '
                '${fmtPrecio(o.objetivo, mon)}'
                '${o.cambiosObjetivo.isEmpty ? '' : ' (${o.cambiosObjetivo.length == 1 ? 'una subida' : '${o.cambiosObjetivo.length} subidas'})'}.',
                style: const TextStyle(fontSize: 13)),
          ],
          const SizedBox(height: 10),
          Text(
              '${o.acciones} acciones${como.isEmpty ? '' : ' (compradas $como)'}. Duró '
              '${o.sesiones} ${o.sesiones == 1 ? 'sesión' : 'sesiones'} y se vendió por: '
              '${o.motivoSalida}.',
              style: const TextStyle(fontSize: 13)),
          if (o.leccion.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Lo que he aprendido', style: TextStyle(fontSize: 11, color: gris)),
            const SizedBox(height: 2),
            Text(o.leccion, style: const TextStyle(fontSize: 13)),
          ],
        ]),
      ),
    );
  }
}
