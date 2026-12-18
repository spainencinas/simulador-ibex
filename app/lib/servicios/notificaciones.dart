/// Notificaciones en el móvil.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../simulador/modelos.dart';

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
bool _iniciado = false;

Future<void> iniciarNotificaciones() async {
  if (_iniciado) return;
  const ajustes = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
  );
  await _plugin.initialize(ajustes);
  _iniciado = true;
}

Future<void> pedirPermisoNotificaciones() async {
  await iniciarNotificaciones();
  await _plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

/// Los avisos, con las operaciones delante (entradas y ventas, y luego las subidas de
/// stop): si un análisis deja muchos, que esos no se queden sin notificar.
List<Aviso> enOrdenDeAviso(List<Aviso> avisos) {
  int prioridad(Aviso a) => switch (a.tipo) {
        'compra' || 'venta' || 'stop' => 0,
        'subestop' => 1,
        _ => 2,
      };
  final orden = <Aviso>[];
  for (var p = 0; p <= 2; p++) {
    orden.addAll(avisos.where((a) => prioridad(a) == p));
  }
  return orden;
}

Future<void> notificar(List<Aviso> avisos) async {
  if (avisos.isEmpty) return;
  await iniciarNotificaciones();
  var id = DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000;
  for (final a in enOrdenDeAviso(avisos).take(8)) {
    // Las noticias, los podcasts y el radar van por su propio canal, para poder
    // silenciarlos en los ajustes de Android sin perder los avisos de compras y ventas
    final noticias = a.tipo == 'foco' || a.tipo == 'radar' || a.tipo == 'podcasts';
    final detalles = NotificationDetails(
      android: AndroidNotificationDetails(
        noticias ? 'foco' : 'operaciones',
        noticias ? 'Noticias, podcasts y radar' : 'Operaciones del simulador',
        channelDescription: noticias
            ? 'Noticias y podcasts que hablan de un valor, y radar de movimientos fuertes'
            : 'Compras, ventas y stops de la cartera simulada',
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(a.texto),
      ),
    );
    await _plugin.show(id++, a.titulo, a.texto, detalles);
  }
}
