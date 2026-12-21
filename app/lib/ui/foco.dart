import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../noticias/foco.dart';
import '../noticias/vigilante.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';
import 'escapadas.dart';
import 'mercado.dart';
import 'oportunidades.dart';
import 'podcasts.dart';

String _hace(DateTime d) {
  final dif = DateTime.now().difference(d);
  if (dif.inMinutes < 1) return 'ahora mismo';
  if (dif.inMinutes < 60) return 'hace ${dif.inMinutes} min';
  if (dif.inHours < 24) return 'hace ${dif.inHours} h';
  return 'hace ${dif.inDays} d';
}

String _cuando(DateTime d) {
  final hoy = DateTime.now();
  final hora = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (d.year == hoy.year && d.month == hoy.month && d.day == hoy.day) return 'hoy a las $hora';
  return 'el ${fmtFecha(d)} a las $hora';
}

Color _colorSigno(int s) => s > 0 ? verde : (s < 0 ? rojo : ambar);
IconData _iconoSigno(int s) =>
    s > 0 ? Icons.arrow_upward : (s < 0 ? Icons.arrow_downward : Icons.hourglass_empty);
String _textoSigno(int s) => s > 0 ? 'Le beneficia' : (s < 0 ? 'Le perjudica' : 'A vigilar');

Future<void> _abrir(String enlace) async {
  if (enlace.isEmpty) return;
  try {
    await launchUrl(Uri.parse(enlace), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _Etiqueta extends StatelessWidget {
  final String texto;
  const _Etiqueta(this.texto);

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(texto, softWrap: false, maxLines: 1));
}

/// Pestaña Foco: las noticias que pueden mover valores, los podcasts de bolsa, los
/// vídeos de YouTube, el radar de movimientos fuertes, el escáner del mercado, las
/// subidas que se escaparon y el ranking.
class PantallaFoco extends StatefulWidget {
  final Almacen almacen;
  final Cartera cartera;
  const PantallaFoco({super.key, required this.almacen, required this.cartera});

  @override
  State<PantallaFoco> createState() => _PantallaFocoState();
}

class _Vista {
  final int valor;
  final String nombre;
  const _Vista(this.valor, this.nombre);
}

class _PantallaFocoState extends State<PantallaFoco> {
  int _vista = 0;

  // Siete vistas en dos filas (cuatro y tres), para que quepan sin apretarse
  static const _filas = [
    [_Vista(0, 'Noticias'), _Vista(5, 'Podcasts'), _Vista(6, 'Vídeos'), _Vista(1, 'Radar')],
    [_Vista(2, 'Escáner'), _Vista(4, 'Escapadas'), _Vista(3, 'Ranking')],
  ];

  Widget _fila(BuildContext context, List<_Vista> vistas) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              textStyle: WidgetStatePropertyAll(
                  Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13, letterSpacing: 0)),
              padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4))),
          segments: [
            for (final v in vistas) ButtonSegment(value: v.valor, label: _Etiqueta(v.nombre))
          ],
          selected: vistas.any((v) => v.valor == _vista) ? {_vista} : const <int>{},
          // (tocar la que ya está elegida no la quita)
          onSelectionChanged: (s) {
            if (s.isNotEmpty) setState(() => _vista = s.first);
          },
        ),
      );

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
            child: Column(children: [
              _fila(context, _filas[0]),
              const SizedBox(height: 6),
              _fila(context, _filas[1]),
            ]),
          ),
        ),
        Expanded(
          child: switch (_vista) {
            0 => VistaNoticias(almacen: widget.almacen, cartera: widget.cartera),
            1 => VistaRadar(almacen: widget.almacen, cartera: widget.cartera),
            2 => VistaEscaner(almacen: widget.almacen, cartera: widget.cartera),
            4 => VistaEscapadas(almacen: widget.almacen, cartera: widget.cartera),
            5 => VistaPodcasts(almacen: widget.almacen, cartera: widget.cartera),
            6 => VistaPodcasts(almacen: widget.almacen, cartera: widget.cartera, videos: true),
            _ => PantallaOportunidades(almacen: widget.almacen, cartera: widget.cartera),
          },
        ),
      ]);
}

// ---------------------------------------------------------------------------
// Noticias: valores en el foco
// ---------------------------------------------------------------------------
class VistaNoticias extends StatefulWidget {
  final Almacen almacen;
  final Cartera cartera;
  const VistaNoticias({super.key, required this.almacen, required this.cartera});

  @override
  State<VistaNoticias> createState() => _VistaNoticiasState();
}

class _VistaNoticiasState extends State<VistaNoticias> {
  int? _filtro; // null = todo; 1, -1, 0

  @override
  Widget build(BuildContext context) {
    final todo = Vigilancia(widget.almacen).leerTodo();
    final ahora = DateTime.now();
    final entradas = Vigilancia.ordenar(Vigilancia.entradasDe(todo), ahora);
    final exp = Vigilancia.experienciaDe(todo);
    final lectura = (todo['lectura'] as num?)?.toInt();
    final resumen = (todo['resumen'] as Map?) ?? const {};
    final noticias = ((todo['noticias'] as List?) ?? const []).cast<Map>();

    final abiertas = entradas
        .where((e) => !e.cerrada && ahora.difference(e.ultima).inHours <= 96)
        .where((e) => _filtro == null || e.signo == _filtro)
        .toList();
    final directas = abiertas.where((e) => e.directa || e.via == 'rival').take(40).toList();
    // Los efectos de sector y los factores generales se agrupan por noticia
    final grupos = <String, List<EntradaFoco>>{};
    for (final e in abiertas.where((e) => e.via == 'sector' || e.via == 'macro')) {
      (grupos['${e.tipo}|${e.de}'] ??= []).add(e);
    }
    final medidas = entradas.where((e) => e.x3 != null && e.signo != 0).take(20).toList();

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const Vacio(
          'Leo sin parar la prensa económica (Expansión, Cinco Días, Intereconomía, New York '
          'Times, CNBC…) y los comunicados a la CNMV. Cuando una noticia puede mover un valor '
          '—o a sus competidores— lo pongo aquí con su análisis y un plan.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Text(
            lectura == null
                ? 'Todavía no he leído noticias. Pulsa actualizar en «Hoy».'
                : 'Última lectura ${_cuando(DateTime.fromMillisecondsSinceEpoch(lectura))} · '
                    '${resumen['leidas'] ?? 0} fuentes respondieron'
                    '${((resumen['falladas'] as num?) ?? 0) > 0 ? ' y ${resumen['falladas']} no' : ''} · '
                    '${resumen['titulares'] ?? 0} titulares leídos',
            style: const TextStyle(fontSize: 11, color: gris)),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(spacing: 6, children: [
          for (final (valor, texto) in [
            (null, 'Todo'),
            (1, 'Beneficia'),
            (-1, 'Perjudica'),
            (0, 'A vigilar'),
          ])
            ChoiceChip(
              label: Text(texto, style: const TextStyle(fontSize: 12)),
              visualDensity: VisualDensity.compact,
              selected: _filtro == valor,
              onSelected: (_) => setState(() => _filtro = valor),
            ),
        ]),
      ),
      Seccion('En el foco (${directas.length})'),
      if (directas.isEmpty)
        const Vacio('Ahora mismo no hay ninguna noticia reciente que señale a un valor concreto.'),
      for (final e in directas) _TarjetaFoco(e: e, almacen: widget.almacen, cartera: widget.cartera),
      if (grupos.isNotEmpty) const Seccion('Sectores y factores generales'),
      for (final g in grupos.values)
        _TarjetaGrupo(lista: g, almacen: widget.almacen, cartera: widget.cartera),
      if (medidas.isNotEmpty) ...[
        const Seccion('Qué pasó después (3 sesiones)'),
        const Vacio('Frente a su índice. Así aprendo qué tipos de noticia mueven de verdad el precio.'),
        Card(
          child: Column(children: [
            for (final e in medidas)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: Icon(e.aFavor! > 0 ? Icons.check_circle : Icons.cancel,
                    color: e.aFavor! > 0 ? verde : rojo, size: 20),
                title: Text('${e.empresa} · ${e.nombre}', style: const TextStyle(fontSize: 13)),
                subtitle: Text(
                    '${_textoSigno(e.signo)} · ${fmtFecha(e.desde)} · valor ${signo(e.r3!)}${pct(e.r3!)}',
                    style: const TextStyle(fontSize: 11, color: gris)),
                trailing: Text('${signo(e.x3!)}${pct(e.x3!)}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: colorDe(e.x3!))),
                onTap: () =>
                    abrirDetalle(context, widget.almacen, e.simbolo, cartera: widget.cartera),
              ),
          ]),
        ),
      ],
      if (exp.isNotEmpty) ..._experiencia(exp),
      ..._historico(),
      if (noticias.isNotEmpty) const Seccion('Últimas noticias con efecto en algún valor'),
      for (final n in noticias.take(30)) _FilaNoticia(n: n.cast<String, dynamic>()),
    ]);
  }

  /// Lo medido en la prensa de 2019 a 2026 con el mismo vigilante.
  List<Widget> _historico() {
    final h = Vigilante.propio.historico;
    if (h.isEmpty) return const [];
    final filas = h.entries.toList()
      ..sort((a, b) => ((b.value['casos'] as num)).compareTo(a.value['casos'] as num));
    Widget celda(num x) => SizedBox(
        width: 64,
        child: Text('${signo(x)}${numero(x.toDouble(), 2)} %',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colorDe(x))));
    return [
      const Seccion('Qué hizo la bolsa tras cada tipo de noticia (2019-2026)'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Expanded(child: Text('Tipo de noticia (casos)', style: TextStyle(fontSize: 11, color: gris))),
              SizedBox(
                  width: 64,
                  child: Text('Reacción', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: gris))),
              SizedBox(
                  width: 64,
                  child: Text('Después', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: gris))),
            ]),
            for (final f in filas.take(16))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(
                      child: Text('${nombreTipoNoticia(f.key)} (${f.value['casos']})',
                          style: const TextStyle(fontSize: 12))),
                  celda(f.value['reaccion'] as num),
                  celda(f.value['deriva3'] as num),
                ]),
              ),
            const SizedBox(height: 6),
            const Text(
                'Medido con titulares de prensa de las empresas españolas y el mismo vigilante que '
                'lleva la app, frente al IBEX 35. «Reacción»: el día de la noticia y el siguiente. '
                '«Después»: las tres sesiones posteriores, que es lo que aún puede aprovechar quien '
                'llega tarde.',
                style: TextStyle(fontSize: 11, color: gris)),
          ]),
        ),
      ),
    ];
  }

  List<Widget> _experiencia(Map<String, Experiencia> exp) {
    final filas = exp.entries.where((e) => e.value.total3 >= 3).toList()
      ..sort((a, b) => b.value.total3.compareTo(a.value.total3));
    if (filas.isEmpty) return const [];
    return [
      const Seccion('Lo que voy aprendiendo de cada tipo de noticia'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final f in filas.take(12))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(
                      child: Text(nombreTipoNoticia(f.key), style: const TextStyle(fontSize: 13))),
                  Text('${f.value.total3} casos · ', style: const TextStyle(fontSize: 12, color: gris)),
                  Text('${signo(f.value.media3)}${pct(f.value.media3)}',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colorDe(f.value.media3))),
                ]),
              ),
            const SizedBox(height: 6),
            const Text(
                'Media a 3 sesiones a favor de lo previsto y frente al índice. Los casos '
                'recientes pesan más.',
                style: TextStyle(fontSize: 11, color: gris)),
          ]),
        ),
      ),
    ];
  }
}

/// Nombre legible de un tipo de noticia (para las tablas de aprendizaje).
String nombreTipoNoticia(String tipo) {
  const nombres = {
    'contrato_ganado': 'Contrato o pedido conseguido',
    'contrato_perdido': 'Contrato perdido o anulado',
    'contrato_pendiente': 'Concurso o contrato pendiente',
    'opa': 'OPA o compra de la empresa',
    'compra_empresa': 'Compra otra empresa',
    'resultados_buenos': 'Resultados mejores',
    'resultados_malos': 'Resultados peores',
    'recomendacion_mejora': 'Mejora de recomendación',
    'recomendacion_rebaja': 'Rebaja de recomendación',
    'sancion': 'Sanción, demanda o investigación',
    'legal_favorable': 'Aprobación o fallo favorable',
    'regulatorio_negativo': 'Revés regulatorio',
    'accidente': 'Accidente o incidente grave',
    'operacion_frustrada': 'Operación frustrada',
    'laboral': 'Huelga o recorte de plantilla',
    'ampliacion': 'Ampliación o venta de acciones',
    'bajistas': 'Apuestas bajistas',
    'recompra': 'Recompra o entrada de inversores',
    'insolvencia': 'Problemas graves de deuda',
    'indice_entra': 'Entrada en un índice',
    'indice_sale': 'Salida de un índice',
    'negocio': 'Acuerdo, inversión o lanzamiento',
    'directiva': 'Cambio en la dirección',
    'ya_sube': 'Ya subía con fuerza',
    'ya_baja': 'Ya caía con fuerza',
    'atencion': 'Muchas noticias a la vez',
  };
  for (final sufijo in ['_rival', '_sector']) {
    if (tipo.endsWith(sufijo)) {
      final base = nombres[tipo.substring(0, tipo.length - sufijo.length)];
      if (base != null) return '$base (${sufijo == '_rival' ? 'de un rival' : 'en su sector'})';
    }
  }
  if (tipo.startsWith('macro_')) {
    final p = tipo.split('_');
    if (p.length >= 3) {
      return '${Vigilante.propio.nombreDeOrigen(p[1])}: ${p[2] == 'sube' ? 'al alza' : 'a la baja'}';
    }
  }
  return nombres[tipo] ?? tipo;
}

class _TarjetaFoco extends StatelessWidget {
  final EntradaFoco e;
  final Almacen almacen;
  final Cartera cartera;
  const _TarjetaFoco({required this.e, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final color = _colorSigno(e.signo);
    final primero = e.titulares.isEmpty ? null : e.titulares.first;
    final moneda = monedaDe(e.simbolo);
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(_iconoSigno(e.signo), color: color),
        title: Row(children: [
          Expanded(
              child: Text(e.empresa,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          if (e.oficial)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Text('CNMV', style: TextStyle(fontSize: 10, color: ambar)),
            ),
        ]),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_textoSigno(e.signo)} · ${e.nombre}${e.ya ? ' · el precio ya se ha movido' : ''}',
              style: TextStyle(fontSize: 12, color: color)),
          if (primero != null)
            Text('${primero['t']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12)),
          Text(
              '${e.medios.take(2).join(', ')}${e.medios.length > 2 ? ' y ${e.medios.length - 2} más' : ''}'
              ' · ${_hace(e.ultima)}',
              style: const TextStyle(fontSize: 11, color: gris)),
        ]),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e.via == 'rival')
            Text('Está aquí de rebote: la noticia es de ${nombreDe(e.de)}, su competidora.',
                style: const TextStyle(fontSize: 12, color: ambar)),
          const Text('Noticias', style: TextStyle(fontSize: 11, color: gris)),
          for (final t in e.titulares)
            InkWell(
              onTap: () => _abrir('${t['e'] ?? ''}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('· ${t['t']} (${t['f']})',
                    style: const TextStyle(fontSize: 13, decoration: TextDecoration.underline)),
              ),
            ),
          if (e.analisis.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Cómo está el valor', style: TextStyle(fontSize: 11, color: gris)),
            const SizedBox(height: 2),
            Text(e.analisis, style: const TextStyle(fontSize: 13)),
          ],
          if (e.conclusion.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Conclusión y plan', style: TextStyle(fontSize: 11, color: gris)),
            const SizedBox(height: 2),
            Text(e.conclusion, style: const TextStyle(fontSize: 13)),
          ],
          if (e.entrada != null && e.stop != null && e.objetivo != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Dato('Compra (límite)', fmtPrecio(e.entrada!, moneda))),
              Expanded(child: Dato('Stop loss', fmtPrecio(e.stop!, moneda), color: rojo)),
              Expanded(child: Dato('Objetivo', fmtPrecio(e.objetivo!, moneda), color: verde)),
            ]),
          ],
          if (e.simulacion.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Simulador: ${e.simulacion}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ambar)),
          ],
          if (e.r1 != null) ...[
            const SizedBox(height: 8),
            const Text('Desde que salió la noticia', style: TextStyle(fontSize: 11, color: gris)),
            const SizedBox(height: 2),
            Row(children: [
              Expanded(child: Dato('1 sesión', '${signo(e.r1!)}${pct(e.r1!)}', color: colorDe(e.r1!))),
              Expanded(
                  child: Dato('3 sesiones', e.r3 == null ? '—' : '${signo(e.r3!)}${pct(e.r3!)}',
                      color: e.r3 == null ? null : colorDe(e.r3!))),
              Expanded(
                  child: Dato('5 sesiones', e.r5 == null ? '—' : '${signo(e.r5!)}${pct(e.r5!)}',
                      color: e.r5 == null ? null : colorDe(e.r5!))),
            ]),
          ] else if (e.precioRef != null) ...[
            const SizedBox(height: 6),
            Text('Precio al salir la noticia: ${fmtPrecio(e.precioRef!, moneda)}',
                style: const TextStyle(fontSize: 11, color: gris)),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => abrirDetalle(context, almacen, e.simbolo, cartera: cartera),
              child: const Text('Ver gráfico y noticias'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TarjetaGrupo extends StatelessWidget {
  final List<EntradaFoco> lista;
  final Almacen almacen;
  final Cartera cartera;
  const _TarjetaGrupo({required this.lista, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final e = lista.first;
    final origen = Vigilante.propio.nombreDeOrigen(e.de);
    final primero = e.titulares.isEmpty ? null : e.titulares.first;
    final favor = lista.where((x) => x.signo > 0).toList();
    final contra = lista.where((x) => x.signo < 0).toList();
    final dudosos = lista.where((x) => x.signo == 0).toList();

    Widget fila(String titulo, List<EntradaFoco> l, Color color) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, style: TextStyle(fontSize: 11, color: color)),
            Wrap(spacing: 6, children: [
              for (final x in l.take(14))
                ActionChip(
                  label: Text(x.empresa, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => abrirDetalle(context, almacen, x.simbolo, cartera: cartera),
                ),
            ]),
          ]),
        );

    return Card(
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(e.via == 'macro' ? Icons.public : Icons.category_outlined, color: gris),
        title: Text(e.via == 'macro' ? e.nombre : '$origen: ${e.nombre.toLowerCase()}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: Text(
            '${primero == null ? '' : '${primero['t']} · '}${e.medios.isEmpty ? '' : e.medios.first} · ${_hace(e.ultima)}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (primero != null)
            InkWell(
              onTap: () => _abrir('${primero['e'] ?? ''}'),
              child: const Text('Abrir la noticia',
                  style: TextStyle(fontSize: 13, decoration: TextDecoration.underline)),
            ),
          if (favor.isNotEmpty) fila('Suele beneficiar a', favor, verde),
          if (contra.isNotEmpty) fila('Suele perjudicar a', contra, rojo),
          if (dudosos.isNotEmpty) fila('Hay que vigilar a', dudosos, ambar),
        ],
      ),
    );
  }
}

class _FilaNoticia extends StatelessWidget {
  final Map<String, dynamic> n;
  const _FilaNoticia({required this.n});

  @override
  Widget build(BuildContext context) {
    final fecha = n['d'] == null ? null : DateTime.fromMillisecondsSinceEpoch((n['d'] as num).toInt());
    final hechos = ((n['h'] as List?) ?? const []).cast<Map>();
    return InkWell(
      onTap: () => _abrir('${n['e'] ?? ''}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${n['t']}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 2),
          Text('${n['f']}${fecha == null ? '' : ' · ${_hace(fecha)}'}',
              style: const TextStyle(fontSize: 11, color: gris)),
          Wrap(spacing: 8, children: [
            for (final h in hechos.take(5))
              Text(
                  '${nombreDe('${h['s']}')} ${((h['g'] as num?) ?? 0) > 0 ? '▲' : ((h['g'] as num?) ?? 0) < 0 ? '▼' : '◆'}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _colorSigno(((h['g'] as num?) ?? 0).toInt()))),
          ]),
        ]),
      ),
    );
  }
}

/// Tarjeta para la pestaña Hoy: lo más importante que hay en el foco.
class ResumenFoco extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;
  const ResumenFoco({super.key, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final ahora = DateTime.now();
    final entradas = Vigilancia.ordenar(
            Vigilancia.entradasDe(Vigilancia(almacen).leerTodo()), ahora)
        .where((e) =>
            !e.cerrada && e.directa && e.fuerza >= 0.5 && ahora.difference(e.ultima).inHours <= 48)
        .take(4)
        .toList();
    if (entradas.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.center_focus_strong, size: 18, color: ambar),
            SizedBox(width: 8),
            Text('En el foco por noticias', style: TextStyle(fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 6),
          for (final e in entradas)
            InkWell(
              onTap: () => abrirDetalle(context, almacen, e.simbolo, cartera: cartera),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(_iconoSigno(e.signo), size: 16, color: _colorSigno(e.signo)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${e.empresa} · ${e.nombre}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      if (e.titulares.isNotEmpty)
                        Text('${e.titulares.first['t']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: gris)),
                    ]),
                  ),
                  Text(_hace(e.ultima), style: const TextStyle(fontSize: 11, color: gris)),
                ]),
              ),
            ),
          const Text('El análisis y el plan de cada uno están en la pestaña Foco.',
              style: TextStyle(fontSize: 11, color: gris)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Radar de movimientos fuertes
// ---------------------------------------------------------------------------
class VistaRadar extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;
  const VistaRadar({super.key, required this.almacen, required this.cartera});

  @override
  Widget build(BuildContext context) {
    final foco = {
      for (final e in Vigilancia(almacen).entradas().where((e) => !e.cerrada && e.signo != 0))
        e.simbolo: e
    };
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const Vacio(
          'Con el cierre de cada día calculo qué valores tienen más papeletas de moverse un 3 % o '
          'más en la sesión siguiente. Lo que he medido con 20 años de datos: el radar acierta '
          'con el tamaño del movimiento (los que señala se mueven fuerte unas tres veces más de '
          'lo normal), pero no con la dirección: suben y caen casi por igual. La dirección la '
          'ponen las noticias.'),
      for (final m in Mercado.values) ..._bolsa(context, m, foco),
    ]);
  }

  List<Widget> _bolsa(BuildContext context, Mercado m, Map<String, EntradaFoco> foco) {
    final r = almacen.leerJson('radar_${m.name}');
    final modelo = almacen.leerJson('radar_modelo_${m.name}');
    final marcador = almacen.leerJson('radar_marcador_${m.name}');
    if (modelo == null) {
      return [
        Seccion(nombreMercado(m)),
        const Vacio('El radar de esta bolsa se entrena solo con el histórico la primera noche '
            '(o desde Aprender > Entrenar). Todavía no está listo.'),
      ];
    }
    final lista = ((r?['lista'] as List?) ?? const []).cast<Map>();
    final sesion = r == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((r['sesion'] as num).toInt(), isUtc: true);
    final val = modelo['validacion'] as Map?;
    return [
      Seccion(sesion == null
          ? nombreMercado(m)
          : '${nombreMercado(m)} · tras el cierre del ${sesion.day}/${sesion.month}'),
      if (lista.isEmpty)
        const Vacio('Aún no hay radar: se calcula al cerrar la bolsa.')
      else
        Card(
          child: Column(children: [
            for (final f in lista.take(10))
              ListTile(
                dense: true,
                title: Row(children: [
                  Expanded(
                      child: Text('${f['empresa']}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  if (foco['${f['simbolo']}'] != null)
                    Icon(_iconoSigno(foco['${f['simbolo']}']!.signo),
                        size: 16, color: _colorSigno(foco['${f['simbolo']}']!.signo)),
                ]),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    const TextSpan(text: 'Sube ≥3 %: '),
                    TextSpan(
                        text: '${numero((f['pSube'] as num).toDouble(), 0)} %',
                        style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
                    const TextSpan(text: '   Cae ≥3 %: '),
                    TextSpan(
                        text: '${numero((f['pCae'] as num).toDouble(), 0)} %',
                        style: const TextStyle(color: rojo, fontWeight: FontWeight.w700)),
                    if (f['normalSube'] != null)
                      TextSpan(
                          text: '   (normal: ${numero((f['normalSube'] as num).toDouble(), 0)} % y '
                              '${numero(((f['normalCae'] as num?) ?? 0).toDouble(), 0)} %)',
                          style: const TextStyle(color: gris)),
                  ]), style: const TextStyle(fontSize: 12)),
                  if (((f['motivos'] as List?) ?? const []).isNotEmpty)
                    Text('Por qué: ${(f['motivos'] as List).join('; ')}.',
                        style: const TextStyle(fontSize: 11, color: gris)),
                  if (foco['${f['simbolo']}'] != null)
                    Text(
                        'En el foco: ${foco['${f['simbolo']}']!.nombre.toLowerCase()} '
                        '(${_textoSigno(foco['${f['simbolo']}']!.signo).toLowerCase()})',
                        style: TextStyle(
                            fontSize: 11, color: _colorSigno(foco['${f['simbolo']}']!.signo))),
                ]),
                onTap: () => abrirDetalle(context, almacen, '${f['simbolo']}', cartera: cartera),
              ),
          ]),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('¿Acierta el radar?', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            if (marcador != null && ((marcador['topN'] as num?) ?? 0) > 0)
              Text(
                  'En esta app, en ${marcador['sesiones']} sesiones comprobadas: de los '
                  '${marcador['topN']} valores que puse en los tres primeros puestos, '
                  '${marcador['topSube']} subieron un 3 % o más y ${marcador['topCae']} cayeron un 3 % '
                  'o más. De todos los que analicé (${marcador['casos']}), subieron tanto '
                  '${marcador['subieron']} y cayeron tanto ${marcador['cayeron']}.',
                  style: const TextStyle(fontSize: 13))
            else
              const Text('Todavía no he podido comprobar ningún aviso en esta app: lo iré apuntando '
                  'cada día.', style: TextStyle(fontSize: 13)),
            if (val != null) ...[
              const SizedBox(height: 8),
              Text(
                  'Comprobación con el histórico (las últimas ${val['sesiones']} sesiones, que el '
                  'modelo no vio al entrenar): de los tres primeros de cada día, el '
                  '${numero((val['top3Sube'] as num).toDouble(), 0)} % subió un 3 % o más y el '
                  '${numero((val['top3Cae'] as num).toDouble(), 0)} % cayó un 3 % o más; lo normal en '
                  'esos días era un ${numero((val['baseSube'] as num).toDouble(), 0)} % y un '
                  '${numero((val['baseCae'] as num).toDouble(), 0)} %.',
                  style: const TextStyle(fontSize: 12, color: gris)),
            ],
            if (((marcador?['ultimos'] as List?) ?? const []).isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Últimos avisos comprobados', style: TextStyle(fontSize: 11, color: gris)),
              for (final d in ((marcador!['ultimos'] as List).cast<Map>()).take(3))
                Text(
                    ((d['filas'] as List).cast<Map>())
                        .take(3)
                        .map((f) =>
                            '${f['empresa']} ${signo((f['resultado'] as num))}${pct((f['resultado'] as num).toDouble())}')
                        .join(' · '),
                    style: const TextStyle(fontSize: 12)),
            ],
          ]),
        ),
      ),
    ];
  }
}

/// Patrones que encuentra el radar, para la pestaña Aprender: cuáles se
/// repiten año tras año y cuáles solo funcionan últimamente.
List<Widget> seccionPatronesRadar(Almacen almacen) {
  final out = <Widget>[];
  for (final m in Mercado.values) {
    final modelo = almacen.leerJson('radar_modelo_${m.name}');
    final patrones = ((modelo?['patrones'] as List?) ?? const []).cast<Map>();
    if (modelo == null || patrones.isEmpty) continue;
    final fecha = DateTime.fromMillisecondsSinceEpoch((modelo['fecha'] as num).toInt());
    out.add(Seccion('Patrones antes de un movimiento fuerte · ${nombreMercado(m)}'));
    out.add(Vacio(
        'Aprendidos con ${numero((modelo['filas'] as num).toDouble(), 0)} sesiones de '
        '${modelo['valores']} valores (entrenado el ${fmtFecha(fecha)}; lo reciente pesa más: el peso '
        'de un dato se reduce a la mitad cada 4 años). Un día cualquiera, un valor sube un 3 % o más '
        'el ${numero((modelo['baseSube'] as num).toDouble(), 1)} % de las veces.'));
    final agitan = patrones.where((p) => (p['lift'] as num) > 1).take(10);
    final calman = patrones.reversed.where((p) => (p['lift'] as num) < 1).take(4);
    out.add(Card(
      child: Column(children: [
        for (final p in [...agitan, ...calman])
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            title: Text('${p['texto']}'.replaceFirstMapped(RegExp(r'^.'), (x) => x[0]!.toUpperCase()),
                style: const TextStyle(fontSize: 13)),
            subtitle: Text(
                'Subida fuerte al día siguiente: ×${numero((p['lift'] as num).toDouble(), 1)} · '
                'caída fuerte: ×${numero((p['liftCae'] as num).toDouble(), 1)} · '
                'se cumplió en ${p['aFavor']} de ${p['anios']} años',
                style: const TextStyle(fontSize: 11, color: gris)),
            trailing: Text(
                switch ('${p['clase']}') {
                  'constante' => 'CONSTANTE',
                  'reciente' => 'RECIENTE',
                  _ => 'IRREGULAR',
                },
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: switch ('${p['clase']}') {
                      'constante' => verde,
                      'reciente' => ambar,
                      _ => gris,
                    })),
          ),
      ]),
    ));
  }
  return out;
}

/// Estado de las fuentes de noticias, para la pestaña Aprender.
List<Widget> seccionFuentes(Almacen almacen) {
  final todo = Vigilancia(almacen).leerTodo();
  final fuentes = ((todo['fuentes'] as Map?) ?? const {}).cast<String, dynamic>();
  if (fuentes.isEmpty) return const [];
  final filas = fuentes.values.map((v) => (v as Map).cast<String, dynamic>()).toList()
    ..sort((a, b) => '${a['nombre']}'.compareTo('${b['nombre']}'));
  final bien = filas.where((f) => f['ok'] != null).length;
  return [
    const Seccion('Fuentes de noticias'),
    Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text('$bien de ${filas.length} fuentes funcionando',
            style: const TextStyle(fontSize: 14)),
        subtitle: const Text('Toca para ver cada una',
            style: TextStyle(fontSize: 11, color: gris)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final f in filas)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Icon(f['ok'] != null ? Icons.check_circle : Icons.error_outline,
                    size: 14, color: f['ok'] != null ? verde : rojo),
                const SizedBox(width: 8),
                Expanded(child: Text('${f['nombre']}', style: const TextStyle(fontSize: 12))),
                Text(
                    f['ok'] != null
                        ? '${f['n'] ?? 0} titulares'
                        : '${f['error'] ?? 'sin respuesta'}'.replaceFirst('Exception: ', ''),
                    style: const TextStyle(fontSize: 11, color: gris)),
              ]),
            ),
        ],
      ),
    ),
  ];
}
