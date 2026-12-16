import 'package:flutter/material.dart';

import '../analisis/escaneo.dart' show subidaFuerte;
import '../analisis/escapadas.dart';
import '../analisis/estrategia.dart' show pesosIniciales;
import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

/// Lo que dice el repaso diario del histórico sobre si las señales ven venir las
/// subidas fuertes: de cada 100 subidas (y caídas) fuertes, cuántas tenían señal la
/// víspera, y cada cuánto se da señal.
String fraseDeCaptura(Map k) {
  String p(String clave) => numero((k[clave] as num).toDouble(), 1);
  final sube = (k['subidasConSenalPct'] as num).toDouble();
  final cae = (k['caidasConSenalPct'] as num).toDouble();
  final base = (k['senalPct'] as num).toDouble();
  final String lectura;
  if (sube > base * 1.25 && sube > cae * 1.25) {
    lectura = 'Mis señales aparecen más antes de las subidas fuertes que un día cualquiera y '
        'que antes de las caídas: algo ven venir.';
  } else if (sube < base * 0.8) {
    lectura = 'Mis señales aparecen menos antes de las subidas fuertes que un día cualquiera: '
        'no están hechas para cazar el salto de un día, sino tendencias de varias semanas.';
  } else {
    lectura = 'Los tres números son parecidos: mis señales no distinguen la víspera de una '
        'subida fuerte de un día cualquiera. Las subidas de un día las mueven sobre todo las '
        'noticias.';
  }
  return 'Desde ${k['desde']}: de cada 100 subidas fuertes, tenía señal de compra la víspera '
      'en ${p('subidasConSenalPct')}; de cada 100 caídas fuertes, en ${p('caidasConSenalPct')}; '
      'y doy señal ${p('senalPct')} de cada 100 días. $lectura';
}

/// Subidas fuertes que el simulador no tenía, con el motivo de cada una (una de las
/// vistas de la pestaña Foco).
class VistaEscapadas extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;
  const VistaEscapadas({super.key, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final repasos = [
      for (final m in Mercado.values) almacen.leerJson('escapadas_${m.name}'),
    ].whereType<Map<String, dynamic>>().toList();
    final captura = almacen.leerJson('entrenamiento_auto')?['captura'] as Map?;

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Vacio('Al cerrar cada bolsa repaso los valores que han subido un '
          '${numero(subidaFuerte, 0)} % o más sin que los tuviera, y digo de cada uno por qué: '
          'lo descarté (y qué le faltaba), tenía orden y no entró, o no lo analizo. Hago la '
          'misma cuenta con los que han caído, porque un descarte solo es un error si deja '
          'fuera más subidas que caídas.'),
      if (repasos.isEmpty)
        const Vacio('Todavía no hay ningún repaso: el primero sale al cerrar la bolsa.'),
      for (final r in repasos) ..._bolsa(context, r, captura?[r['mercado']] as Map?),
    ]);
  }

  List<Widget> _bolsa(BuildContext context, Map<String, dynamic> r, Map? captura) {
    final sesion = DateTime.fromMillisecondsSinceEpoch((r['sesion'] as num).toInt());
    final subidas =
        ((r['subidas'] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    final escapadas = subidas.where((f) => f['causa'] != 'cogida').toList();
    final cogidas = subidas.where((f) => f['causa'] == 'cogida').toList();
    final acumulado = acumularEscapadas((r['ultimas'] as List?) ?? const []);
    final sube = (acumulado['subidas'] as Map).cast<String, int>();
    final cae = (acumulado['caidas'] as Map).cast<String, int>();
    final conclusion = conclusionDeEscapadas(acumulado);
    final motivos = motivosQueSeRepiten(acumulado);

    return [
      Seccion('${r['etiqueta']} · sesión del ${fmtFecha(sesion)}'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Dato('Subieron fuerte', '${r['total']}', color: verde)),
              Expanded(child: Dato('Las tenía', '${r['cogidas']}')),
              Expanded(
                  child: Dato('Se me escaparon', '${r['escapadas']}',
                      color: (r['escapadas'] as num) > 0 ? ambar : null)),
            ]),
            const SizedBox(height: 10),
            Text('${r['resumen']}', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text('He repasado los ${r['conSesion']} valores de esta bolsa que sigo y que tenían '
                'datos de esa sesión.',
                style: const TextStyle(fontSize: 12, color: gris)),
          ]),
        ),
      ),
      for (final f in escapadas) _tarjeta(context, f, captura),
      if (cogidas.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
              'Las tenía: ${cogidas.map((f) => '${f['empresa']} +${numero((f['var'] as num).toDouble(), 1)} %').join(', ')}.',
              style: const TextStyle(fontSize: 12, color: gris)),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                'Lo que se repite · '
                '${sesionesRepasadas(acumulado['sesiones'] as int, conEn: false)}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text(
                'Por cada motivo: cuántas subieron con fuerza y, al lado, cuántas cayeron con '
                'fuerza.',
                style: TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 8),
            for (final causa in causasEscapada.keys)
              if ((sube[causa] ?? 0) + (cae[causa] ?? 0) > 0)
                _fila(causasEscapada[causa]!, sube[causa] ?? 0, cae[causa] ?? 0),
            if (conclusion.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(conclusion, style: const TextStyle(fontSize: 13)),
            ],
            if (motivos.isNotEmpty) ...[
              const Divider(height: 18),
              const Text('Por qué las descarté', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text(
                  'El motivo que más pesó en cada descarte: cuántas de esas subieron con fuerza '
                  'y cuántas cayeron con fuerza.',
                  style: TextStyle(fontSize: 12, color: gris)),
              const SizedBox(height: 8),
              for (final m in motivos) ...[
                _fila(
                    etiquetaDeMotivo(m.condicion,
                        cartera.pesos[m.condicion] ?? pesosIniciales[m.condicion] ?? 0),
                    m.suben,
                    m.caen),
                if (_historicoCorto(captura, m.condicion).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_historicoCorto(captura, m.condicion),
                        style: const TextStyle(fontSize: 12, color: gris)),
                  ),
              ],
            ],
            if (captura != null && ((captura['subidas'] as num?) ?? 0) > 0) ...[
              const Divider(height: 18),
              const Text('¿Veo venir las subidas fuertes?',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(fraseDeCaptura(captura), style: const TextStyle(fontSize: 13)),
            ],
          ]),
        ),
      ),
    ];
  }

  /// En pocas palabras, lo que pasó en el histórico con lo descartado por un motivo.
  String _historicoCorto(Map? captura, String motivo) {
    final m = (captura?['motivos'] as Map?)?[motivo];
    if (m is! Map || ((m['dias'] as num?) ?? 0) < 300) return '';
    return 'En el histórico: de cada 100 descartes por esto, al día siguiente subieron con '
        'fuerza ${numero((m['subePct'] as num).toDouble(), 1)} y cayeron con fuerza '
        '${numero((m['caePct'] as num).toDouble(), 1)}.';
  }

  /// Una fila de la cuenta: motivo, subidas fuertes y caídas fuertes.
  Widget _fila(String texto, int suben, int caen) {
    Widget cuenta(IconData icono, Color color, int n) => Expanded(
          flex: 2,
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Icon(icono, color: color, size: 22),
            Text('$n', style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Expanded(flex: 5, child: Text(texto, style: const TextStyle(fontSize: 13))),
        cuenta(Icons.arrow_drop_up, verde, suben),
        cuenta(Icons.arrow_drop_down, rojo, caen),
      ]),
    );
  }

  Widget _tarjeta(BuildContext context, Map<String, dynamic> f, Map? captura) {
    final causa = f['causa'] as String;
    final historico = historicoDelMotivo(captura, f['motivo'] as String?);
    final (IconData icono, Color color) = switch (causa) {
      'descartada' => (Icons.rule, ambar),
      'orden' => (Icons.shopping_cart_outlined, ambar),
      'sin_hueco' => (Icons.inventory_2_outlined, ambar),
      'fuera' => (Icons.science_outlined, gris),
      _ => (Icons.visibility_off_outlined, gris),
    };
    final puesto = (f['radarPuesto'] as num?)?.toInt();
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(icono, color: color),
        title: Row(children: [
          Expanded(child: Text(f['empresa'] as String, overflow: TextOverflow.ellipsis)),
          Text('+${numero((f['var'] as num).toDouble(), 1)} %',
              style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
        ]),
        subtitle: Text('${f['titulo']}', style: const TextStyle(fontSize: 12)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ('${f['explicacion']}'.isNotEmpty)
            Text('${f['explicacion']}', style: const TextStyle(fontSize: 13)),
          if (historico.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(historico, style: const TextStyle(fontSize: 13)),
          ],
          if (f['impulso'] != null) ...[
            const SizedBox(height: 6),
            Text('${f['impulso']}', style: const TextStyle(fontSize: 13)),
          ],
          if (puesto != null) ...[
            const SizedBox(height: 6),
            Text(
                puesto <= 3
                    ? 'El radar sí la había señalado la víspera entre las que más papeletas '
                        'tenían de moverse con fuerza (puesto $puesto de ${f['radarDe']}; '
                        'subida fuerte: ${numero(((f['radarSube'] as num?) ?? 0).toDouble(), 0)} %).'
                    : 'El radar la tenía en el puesto $puesto de ${f['radarDe']} '
                        '(subida fuerte: ${numero(((f['radarSube'] as num?) ?? 0).toDouble(), 0)} %).',
                style: const TextStyle(fontSize: 12, color: gris)),
          ],
          if (f['noticia'] != null) ...[
            const SizedBox(height: 6),
            Text(
                'Antes de la sesión se había publicado una noticia a su favor que tengo en el '
                'foco: ${f['noticia']}.',
                style: const TextStyle(fontSize: 12, color: gris)),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () =>
                  abrirDetalle(context, almacen, f['simbolo'] as String, cartera: cartera),
              child: const Text('Ver gráfico y noticias'),
            ),
          ),
        ],
      ),
    );
  }
}
