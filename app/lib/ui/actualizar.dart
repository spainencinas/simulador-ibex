import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../servicios/actualizaciones.dart';
import '../version.dart';
import 'comun.dart';

/// Pregunta si se quiere actualizar y, si se acepta, descarga e instala.
Future<void> ofrecerActualizacion(BuildContext context, Actualizacion a) async {
  final si = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Nueva versión ${a.version}'),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tienes la $versionApp. ¿Quieres actualizar ahora? Se conservan tu cartera y lo aprendido.'),
          if (a.novedades.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Novedades', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(a.novedades, style: const TextStyle(fontSize: 13, color: gris)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Más tarde')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Actualizar')),
      ],
    ),
  );
  if (si != true || !context.mounted) return;
  await _descargarEInstalar(context, a);
}

Future<void> _descargarEInstalar(BuildContext context, Actualizacion a) async {
  final progreso = ValueNotifier<double>(0);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Descargando la actualización'),
      content: ValueListenableBuilder<double>(
        valueListenable: progreso,
        builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: v > 0 ? v : null),
          const SizedBox(height: 10),
          Text(v > 0 ? '${(v * 100).toStringAsFixed(0)} %' : 'Empezando...'),
        ]),
      ),
    ),
  );
  try {
    final ruta = await descargarActualizacion(a, (v) => progreso.value = v);
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    // Android mostrará su instalador: hay que pulsar "Actualizar".
    // La primera vez puede pedir permiso para instalar aplicaciones desde esta app.
    await instalarActualizacion(ruta);
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('No he podido descargarla ($e). Te abro la página de descarga.')));
    }
    await launchUrl(Uri.parse(paginaDescarga), mode: LaunchMode.externalApplication);
  } finally {
    progreso.dispose();
  }
}

/// Comprobación manual (desde Configuración).
Future<void> comprobarAhora(BuildContext context) async {
  final r = await buscarActualizacion();
  if (!context.mounted) return;
  if (r.nueva != null) {
    await ofrecerActualizacion(context, r.nueva!);
  } else {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(r.comprobado
            ? 'Tienes la última versión ($versionApp).'
            : 'No he podido comprobarlo. ¿Hay conexión a internet?')));
  }
}
