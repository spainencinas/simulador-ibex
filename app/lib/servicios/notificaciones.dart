/// Notificaciones en el móvil.
library;

import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../datos/horario.dart';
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

/// Los avisos, con las alarmas de lo comprado de verdad lo primero y luego las
/// operaciones del simulador (entradas y ventas, y después las subidas de stop): si un
/// análisis deja muchos, que esos no se queden sin notificar.
List<Aviso> enOrdenDeAviso(List<Aviso> avisos) {
  int prioridad(Aviso a) => switch (a.tipo) {
        'alarma' => 0,
        'compra' || 'venta' || 'stop' => 1,
        'subestop' => 2,
        _ => 3,
      };
  final orden = <Aviso>[];
  for (var p = 0; p <= 3; p++) {
    orden.addAll(avisos.where((a) => prioridad(a) == p));
  }
  return orden;
}

/// La alarma de lo comprado de verdad (comprar, vender o mover el stop): máxima
/// importancia, con el sonido de alarma del móvil (suena aunque el timbre esté bajo),
/// vibración larga y, de día, insistente: sigue sonando hasta que se atiende o pasa un
/// minuto. De noche (de 22:30 a 8:00) suena una sola vez.
NotificationDetails detallesDeAlarma(Aviso a, {required bool insistente}) => NotificationDetails(
      android: AndroidNotificationDetails(
        'alarmas_v1',
        'Alarmas de mis compras',
        channelDescription:
            'Alarmas fuertes de lo que has comprado de verdad: comprar, vender o mover el stop',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        playSound: true,
        sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        vibrationPattern: Int64List.fromList(const [0, 900, 400, 900, 400, 900, 400, 900]),
        additionalFlags: insistente ? Int32List.fromList(const [4]) : null, // FLAG_INSISTENT
        timeoutAfter: insistente ? 60000 : null,
        visibility: NotificationVisibility.public,
        ticker: a.titulo,
        styleInformation: BigTextStyleInformation(a.texto),
      ),
    );

Future<void> notificar(List<Aviso> avisos) async {
  if (avisos.isEmpty) return;
  await iniciarNotificaciones();
  var id = DateTime.now().millisecondsSinceEpoch ~/ 1000 % 100000;
  for (final a in enOrdenDeAviso(avisos).take(8)) {
    if (a.tipo == 'alarma') {
      // La alarma que suena (de día se quita sola al minuto) y, debajo, el aviso
      // normal con el mismo texto, que se queda en la lista de notificaciones
      final madrid = horaMadrid(DateTime.now());
      final minuto = madrid.hour * 60 + madrid.minute;
      try {
        await _plugin.show(id++, a.titulo, a.texto,
            detallesDeAlarma(a, insistente: minuto >= 8 * 60 && minuto < 22 * 60 + 30));
      } catch (_) {
        // Si este móvil no admite la alarma, queda al menos el aviso normal
      }
    }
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
