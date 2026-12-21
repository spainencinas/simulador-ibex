import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../datos/almacen.dart';
import '../datos/valores.dart';
import '../noticias/podcasts.dart';
import '../simulador/modelos.dart';
import 'comun.dart';
import 'detalle.dart';

Future<void> _abrir(String enlace) async {
  if (enlace.isEmpty) return;
  try {
    await launchUrl(Uri.parse(enlace), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

String _cuando(DateTime d, DateTime ahora) {
  final hora = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (d.year == ahora.year && d.month == ahora.month && d.day == ahora.day) return 'hoy, $hora';
  final ayer = DateTime(ahora.year, ahora.month, ahora.day - 1);
  if (d.year == ayer.year && d.month == ayer.month && d.day == ayer.day) return 'ayer, $hora';
  return '${d.day}/${d.month}, $hora';
}

String _duracion(int segundos) {
  if (segundos <= 0) return '';
  final min = (segundos / 60).round();
  return min < 60 ? '$min min' : '${min ~/ 60} h ${(min % 60).toString().padLeft(2, '0')}';
}

String _pct(double x, [int dec = 2]) => '${x >= 0 ? '+' : '−'}${numero(x.abs(), dec)} %';

/// Lo que se midió en el archivo de un podcast antes de seguirlo, en una frase.
String fraseDelArchivo(Podcast p) {
  if (p.video) {
    return 'De los vídeos no hay archivo que medir (YouTube solo deja leer los 15 últimos de '
        'cada canal): su historial empieza con lo que yo vaya midiendo.';
  }
  if (p.hallado > 0) {
    return 'Lo encontré yo en una revisión mensual el '
        '${fmtFecha(DateTime.fromMillisecondsSinceEpoch(p.hallado))}: no tiene archivo medido.';
  }
  if (p.casos < 60) {
    return 'En su archivo hay pocas menciones de los valores que sigo (${p.casos}): no dan para '
        'sacar una media.';
  }
  return 'En su archivo: ${numero(p.casos.toDouble(), 0)} menciones de valores que sigo desde '
      '${p.desde}. En las 20 sesiones siguientes hicieron de media ${_pct(p.media20)} frente a lo '
      'normal en ese valor (a favor el ${p.favor20} % de las veces).';
}

/// Foco · Podcasts y Foco · Vídeos: de qué valores hablan los podcasts de bolsa (o,
/// con [videos], los canales de YouTube), y qué pasó después.
class VistaPodcasts extends StatelessWidget {
  final Almacen almacen;
  final Cartera cartera;

  /// true: la vista de los canales de YouTube; false: la de los podcasts.
  final bool videos;
  const VistaPodcasts(
      {super.key, required this.almacen, required this.cartera, this.videos = false});

  @override
  Widget build(BuildContext context) {
    final todo = Escucha(almacen).leerTodo();
    final ahora = DateTime.now();
    final episodios = [
      for (final e in Escucha.episodiosDe(todo))
        if (esVideo(e.podcast) == videos) e
    ];
    final hist = Escucha.historialDe(todo);
    final lista = [
      for (final p in Escucha.podcastsDe(todo))
        if (p.video == videos) p
    ];
    final nombres = {for (final p in lista) p.id: p.nombre};
    final canales = (todo['canales'] as Map?) ?? const {};
    final leidos = lista.where((p) => (canales[p.id] as Map?)?['ok'] != null).length;
    final mios = {
      ...cartera.posiciones.map((p) => p.simbolo),
      ...cartera.ordenes.map((o) => o.simbolo),
      ...cartera.reales.map((p) => p.simbolo),
    };
    if (videos) return _vistaDeVideos(context, todo, lista, episodios, hist, mios, ahora);
    final recientes = [
      for (final e in episodios)
        if (ahora.difference(e.fecha).inHours < 72) e
    ];
    final conValores = recientes.where((e) => e.valores.isNotEmpty).toList();
    final deLosMios = [
      for (final e in episodios)
        if (ahora.difference(e.fecha).inDays < 7 && e.valores.any(mios.contains)) e
    ];
    final nombrados = Escucha.masNombrados(episodios, ahora).take(14).toList();
    final enCurso = ((todo['revisionEnCurso'] as Map?)?['cola'] as List?)?.length;
    final ultimaRevision = (todo['revision'] as num?)?.toInt();
    final proxima = Escucha.proximaRevision(todo);

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Vacio('Cada día leo los canales de ${lista.length} podcasts de bolsa, españoles y de Estados '
          'Unidos, y saco de qué valores hablan por el título y las notas de cada episodio. No '
          'escucho el audio.'),
      _aprendido(hist),
      if (deLosMios.isNotEmpty) ...[
        const Seccion('Hablan de lo que tienes o vas a comprar'),
        for (final e in deLosMios.take(8)) _episodio(context, e, nombres, ahora, destacar: mios),
      ],
      if (nombrados.isNotEmpty) ...[
        const Seccion('Los más nombrados esta semana'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(spacing: 6, runSpacing: 0, children: [
            for (final n in nombrados)
              ActionChip(
                label: Text('${nombreDe(n.key)} · ${n.value}', style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onPressed: () => abrirDetalle(context, almacen, n.key, cartera: cartera),
              ),
          ]),
        ),
      ],
      Seccion('Episodios de los últimos 3 días que nombran valores (${conValores.length})'),
      if (episodios.isEmpty)
        Vacio(todo['lectura'] == null
            ? 'Todavía no he leído ningún podcast: empiezo en el próximo análisis y tardo unas '
                'cuantas pasadas en leerlos todos.'
            : 'Aún no hay episodios recientes.')
      else if (conValores.isEmpty)
        const Vacio('Ninguno de los episodios recientes nombra un valor de los que sigo.')
      else
        for (final e in conValores.take(40)) _episodio(context, e, nombres, ahora),
      if (recientes.length > conValores.length)
        Vacio(recientes.length - conValores.length == 1
            ? 'Y 1 episodio más de estos 3 días que no nombra ningún valor de los que sigo.'
            : 'Y ${recientes.length - conValores.length} episodios más de estos 3 días que no '
                'nombran ningún valor de los que sigo.'),
      Seccion('Podcasts que leo ($leidos de ${lista.length} leídos)'),
      Vacio(enCurso != null
          ? 'Revisión mensual en marcha: me quedan $enCurso podcasts nuevos por mirar.'
          : 'Una vez al mes miro las listas de los podcasts de inversión más escuchados en España '
              'y en Estados Unidos y, si hay alguno nuevo que esté activo y hable de los valores '
              'que sigo, empiezo a leerlo. '
              '${proxima == null ? 'La primera revisión la hago en el próximo análisis.' : 'Próxima revisión: hacia el ${fmtFecha(proxima)}.'}'),
      if (ultimaRevision != null && todo['revisionResumen'] is String)
        Vacio('Última, el ${fmtFecha(DateTime.fromMillisecondsSinceEpoch(ultimaRevision))}. '
            '${todo['revisionResumen']}'),
      for (final p in lista) _podcast(p, (canales[p.id] as Map?) ?? const {}, hist[p.id], ahora),
    ]);
  }

  /// Lo mismo que la vista de podcasts, con los canales de YouTube.
  Widget _vistaDeVideos(BuildContext context, Map<String, dynamic> todo, List<Podcast> lista,
      List<Episodio> episodios, Map<String, HistorialPodcast> hist, Set<String> mios,
      DateTime ahora) {
    final nombres = {for (final p in lista) p.id: p.nombre};
    final canales = (todo['canales'] as Map?) ?? const {};
    final leidos = lista.where((p) => (canales[p.id] as Map?)?['ok'] != null).length;
    final recientes = [
      for (final e in episodios)
        if (ahora.difference(e.fecha).inHours < 72) e
    ];
    final conValores = recientes.where((e) => e.valores.isNotEmpty).toList();
    final deLosMios = [
      for (final e in episodios)
        if (ahora.difference(e.fecha).inDays < 7 && e.valores.any(mios.contains)) e
    ];
    final nombrados = Escucha.masNombrados(episodios, ahora).take(14).toList();
    final sinValores = recientes.length - conValores.length;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Vacio('Cada día leo las novedades de ${lista.length} canales de YouTube de bolsa y de '
          'economía, en español y en inglés, y saco de qué valores hablan por el título y la '
          'descripción de cada vídeo. No veo el vídeo ni oigo lo que se dice en él.'),
      _aprendidoDeVideos(hist),
      if (deLosMios.isNotEmpty) ...[
        const Seccion('Hablan de lo que tienes o vas a comprar'),
        for (final e in deLosMios.take(8)) _episodio(context, e, nombres, ahora, destacar: mios),
      ],
      if (nombrados.isNotEmpty) ...[
        const Seccion('Los más nombrados esta semana'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(spacing: 6, runSpacing: 0, children: [
            for (final n in nombrados)
              ActionChip(
                label: Text('${nombreDe(n.key)} · ${n.value}', style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onPressed: () => abrirDetalle(context, almacen, n.key, cartera: cartera),
              ),
          ]),
        ),
      ],
      Seccion('Vídeos de los últimos 3 días que nombran valores (${conValores.length})'),
      if (episodios.isEmpty)
        Vacio(leidos == 0
            ? 'Todavía no he leído ningún canal: empiezo en el próximo análisis y tardo unas '
                'cuantas pasadas en leerlos todos.'
            : 'Aún no hay vídeos recientes.')
      else if (conValores.isEmpty)
        const Vacio('Ninguno de los vídeos recientes nombra un valor de los que sigo.')
      else
        for (final e in conValores.take(40)) _episodio(context, e, nombres, ahora),
      if (sinValores > 0)
        Vacio(sinValores == 1
            ? 'Y 1 vídeo más de estos 3 días que no nombra ningún valor de los que sigo.'
            : 'Y $sinValores vídeos más de estos 3 días que no nombran ningún valor de los que '
                'sigo.'),
      Seccion('Canales de YouTube que leo ($leidos de ${lista.length} leídos)'),
      const Vacio('La lista de canales viene con la app; los dos primeros son los que pediste. '
          'No busco canales nuevos por mi cuenta, como hago con los podcasts: llegan con las '
          'actualizaciones. Toca un canal para abrirlo en YouTube.'),
      for (final p in lista) _podcast(p, (canales[p.id] as Map?) ?? const {}, hist[p.id], ahora),
    ]);
  }

  Widget _aprendidoDeVideos(Map<String, HistorialPodcast> hist) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Lo que he aprendido de los vídeos',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            const Text(
                'De los vídeos no hay archivo que medir: YouTube solo deja leer los 15 últimos de '
                'cada canal. Empiezo de cero: apunto cada vez que un vídeo nombra un valor de los '
                'que sigo y a las 5 y a las 20 sesiones mido qué hizo frente a su índice y a lo '
                'normal en él.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Text(
                'En los podcasts, donde sí pude medir el archivo '
                '(${numero(mencionesDelArchivo.toDouble(), 0)} menciones), que nombren un valor no '
                'anticipó subidas; más bien algo peor. Por eso tampoco compro un valor porque lo '
                'nombren en un vídeo: lo apunto, lo enseño aquí y mido cada caso.',
                style: const TextStyle(fontSize: 13)),
            const Divider(height: 18),
            Text(
                Escucha.fraseDeLoMedido(hist['_videos'], de: 'los vídeos') ??
                    'Todavía no hay ninguna mención medida: la primera sale cuando pasen 5 '
                        'sesiones.',
                style: const TextStyle(fontSize: 13)),
          ]),
        ),
      );

  Widget _aprendido(Map<String, HistorialPodcast> hist) {
    String etiqueta(MedicionArchivo m) => m.bolsa == 'española'
        ? 'Valores españoles'
        : (m.idioma == 'en' ? 'Nasdaq, podcasts en inglés' : 'Nasdaq, podcasts en español');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Lo que he aprendido de los podcasts',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
              'Antes de seguirlos medí su archivo: ${numero(mencionesDelArchivo.toDouble(), 0)} veces '
              'en que un podcast nombró un valor de los que sigo, en '
              '${numero(episodiosDelArchivo.toDouble(), 0)} episodios de $podcastsDelArchivo podcasts '
              '(de 2006 a 2026; casi todo, de 2018 en adelante). Qué hizo el valor frente a su '
              'índice y a lo normal en él:',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          for (final m in archivoPodcasts)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${etiqueta(m)} · ${numero(m.casos.toDouble(), 0)} casos',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(
                    'En las 20 sesiones de antes: ${_pct(m.antes20)}. En las 20 de después: '
                    '${_pct(m.mas20)} (margen ±${numero(m.error20, 2)}); a favor el ${m.favor20} % de '
                    'las veces.',
                    style: const TextStyle(fontSize: 13)),
              ]),
            ),
          const Text(
              'Los podcasts hablan sobre todo de lo que ya ha subido, y después de nombrarlo el '
              'valor no lo hace mejor que de costumbre; más bien algo peor. Por eso no compro un '
              'valor porque lo nombren: lo apunto, lo enseño aquí y mido cada caso.',
              style: TextStyle(fontSize: 13)),
          const Divider(height: 18),
          Text(
              Escucha.fraseDeLoMedido(hist['_todos']) ??
                  'Desde que los sigo todavía no hay ninguna mención medida: la primera sale '
                      'cuando pasen 5 sesiones.',
              style: const TextStyle(fontSize: 13)),
        ]),
      ),
    );
  }

  Widget _episodio(BuildContext context, Episodio e, Map<String, String> nombres, DateTime ahora,
      {Set<String> destacar = const {}}) {
    final duracion = _duracion(e.duracion);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: e.enlace.isEmpty ? null : () => _abrir(e.enlace),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                '${nombres[e.podcast] ?? e.podcast} · ${_cuando(e.fecha, ahora)}'
                '${duracion.isEmpty ? '' : ' · $duracion'}',
                style: const TextStyle(fontSize: 12, color: gris)),
            const SizedBox(height: 2),
            Text(e.titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (e.notas.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(e.notas,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13)),
            ],
            Wrap(spacing: 6, runSpacing: 0, children: [
              for (final s in e.valores)
                ActionChip(
                  label: Text(nombreDe(s),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              e.enTitulo.contains(s) ? FontWeight.w600 : FontWeight.normal)),
                  visualDensity: VisualDensity.compact,
                  side: destacar.contains(s) ? const BorderSide(color: verde) : null,
                  onPressed: () => abrirDetalle(context, almacen, s, cartera: cartera),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _podcast(Podcast p, Map estado, HistorialPodcast? medido, DateTime ahora) {
    final ok = (estado['ok'] as num?)?.toInt();
    final String lectura;
    if (estado['error'] != null && ((estado['fallo'] as num?) ?? 0) > (ok ?? 0)) {
      lectura = p.video
          ? 'No he podido leerlo (${estado['error']}): el servidor de novedades de YouTube falla '
              'a menudo. Lo vuelvo a intentar en un cuarto de hora.'
          : 'No he podido leerlo (${estado['error']}); lo vuelvo a intentar en una hora.';
    } else if (ok == null) {
      lectura = 'Todavía no lo he leído.';
    } else {
      final horas = ahora.difference(DateTime.fromMillisecondsSinceEpoch(ok)).inHours;
      lectura = 'Leído ${horas < 1 ? 'hace menos de una hora' : (horas < 48 ? 'hace $horas h' : 'hace ${horas ~/ 24} días')}.';
    }
    final vivo = Escucha.fraseDeLoMedido(medido, de: 'lo sigo');
    final pagina = paginaDelCanal(p);
    final quien = p.video
        ? (p.autor == p.nombre ? 'Canal de YouTube' : '${p.autor} · canal de YouTube')
        : p.autor;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: pagina.isEmpty ? null : () => _abrir(pagina),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(p.nombre, style: const TextStyle(fontWeight: FontWeight.w600))),
              if (p.hallado > 0)
                const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text('nuevo', style: TextStyle(fontSize: 12, color: verde)),
                ),
              if (pagina.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Icon(Icons.open_in_new, size: 16, color: gris),
                ),
            ]),
            Text('$quien · ${p.idioma == 'en' ? 'en inglés' : 'en español'}'
                '${p.diario ? ' · casi a diario' : ''}',
                style: const TextStyle(fontSize: 12, color: gris)),
            if (!p.video) ...[
              const SizedBox(height: 4),
              Text(fraseDelArchivo(p), style: const TextStyle(fontSize: 13)),
            ],
            if (vivo != null) ...[
              const SizedBox(height: 4),
              Text(vivo, style: const TextStyle(fontSize: 13)),
            ],
            const SizedBox(height: 4),
            Text(lectura, style: const TextStyle(fontSize: 12, color: gris)),
          ]),
        ),
      ),
    );
  }
}

/// Para la ficha de un valor: los episodios de podcast y los vídeos de YouTube de las
/// dos últimas semanas que lo nombran.
class PodcastsDeUnValor extends StatelessWidget {
  final Almacen almacen;
  final String simbolo;
  const PodcastsDeUnValor({super.key, required this.almacen, required this.simbolo});

  @override
  Widget build(BuildContext context) {
    final todo = Escucha(almacen).leerTodo();
    final ahora = DateTime.now();
    final nombres = {for (final p in Escucha.podcastsDe(todo)) p.id: p.nombre};
    final eps = Escucha.deUnValor(Escucha.episodiosDe(todo), simbolo, ahora);
    if (eps.isEmpty) {
      return const Vacio('Ningún podcast ni canal de YouTube de los que leo lo ha nombrado en las '
          'dos últimas semanas (miro el título y las notas o la descripción; no oigo el audio '
          'ni veo el vídeo).');
    }
    final nv = eps.where((e) => esVideo(e.podcast)).length, np = eps.length - nv;
    final quien = [
      if (np > 0) '$np ${np == 1 ? 'episodio de podcast' : 'episodios de podcast'}',
      if (nv > 0) '$nv ${nv == 1 ? 'vídeo de YouTube' : 'vídeos de YouTube'}',
    ].join(' y ');
    return Column(children: [
      Vacio('${eps.length == 1 ? 'Lo nombra' : 'Lo nombran'} $quien de las dos últimas semanas '
          '(por el título, las notas o la descripción). En el archivo de los podcasts, que '
          'nombren un valor no ha anticipado subidas.'),
      for (final e in eps.take(6))
        Card(
          child: ListTile(
            dense: true,
            title: Text(e.titulo, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
                '${esVideo(e.podcast) ? 'YouTube · ' : ''}${nombres[e.podcast] ?? e.podcast} · '
                '${_cuando(e.fecha, ahora)}',
                style: const TextStyle(fontSize: 12, color: gris)),
            trailing: e.enlace.isEmpty ? null : const Icon(Icons.open_in_new, size: 16, color: gris),
            onTap: e.enlace.isEmpty ? null : () => _abrir(e.enlace),
          ),
        ),
    ]);
  }
}
