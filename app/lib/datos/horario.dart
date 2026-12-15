/// Horarios de la bolsa española y de la de Nueva York.
///
/// Las horas se calculan a partir de la hora universal, con los cambios de
/// horario de verano de cada sitio (no coinciden: durante unas semanas de
/// marzo y de octubre-noviembre Nueva York abre a las 14:30 hora española).
library;

import 'valores.dart';

DateTime _ultimoDomingo(int anio, int mes) {
  var d = DateTime.utc(anio, mes + 1, 1).subtract(const Duration(days: 1));
  while (d.weekday != DateTime.sunday) {
    d = d.subtract(const Duration(days: 1));
  }
  return d;
}

DateTime _domingoNumero(int anio, int mes, int n) {
  var d = DateTime.utc(anio, mes, 1);
  while (d.weekday != DateTime.sunday) {
    d = d.add(const Duration(days: 1));
  }
  return d.add(Duration(days: 7 * (n - 1)));
}

DateTime _reloj(DateTime u) => DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);

/// Hora oficial en Madrid (como fecha "de reloj", sin zona).
DateTime horaMadrid(DateTime t) {
  final u = t.toUtc();
  final ini = _ultimoDomingo(u.year, 3).add(const Duration(hours: 1));
  final fin = _ultimoDomingo(u.year, 10).add(const Duration(hours: 1));
  final verano = !u.isBefore(ini) && u.isBefore(fin);
  return _reloj(u.add(Duration(hours: verano ? 2 : 1)));
}

/// Hora oficial en Nueva York (como fecha "de reloj", sin zona).
DateTime horaNuevaYork(DateTime t) {
  final u = t.toUtc();
  final ini = _domingoNumero(u.year, 3, 2).add(const Duration(hours: 7));
  final fin = _domingoNumero(u.year, 11, 1).add(const Duration(hours: 6));
  final verano = !u.isBefore(ini) && u.isBefore(fin);
  return _reloj(u.subtract(Duration(hours: verano ? 4 : 5)));
}

DateTime horaMercado(Mercado m, DateTime t) =>
    m == Mercado.espana ? horaMadrid(t) : horaNuevaYork(t);

/// Minuto del día (hora local del mercado) a partir del cual la sesión está cerrada.
int minutoCierre(Mercado m) => m == Mercado.espana ? 17 * 60 + 45 : 16 * 60 + 15;

/// Fecha de la sesión a la que pertenece un instante (fecha local del mercado).
DateTime fechaSesion(Mercado m, DateTime instante) {
  final h = horaMercado(m, instante);
  return DateTime(h.year, h.month, h.day);
}

/// ¿La vela de ese día ya es definitiva (la sesión ha cerrado)?
bool velaCompletaEn(Mercado m, DateTime fechaVela, DateTime ahora) {
  final h = horaMercado(m, ahora);
  final hoy = DateTime(h.year, h.month, h.day);
  if (fechaVela.isBefore(hoy)) return true;
  return h.hour * 60 + h.minute >= minutoCierre(m);
}

/// Última sesión que debería estar cerrada según el reloj (sin festivos).
DateTime ultimaSesionEsperada(Mercado m, DateTime ahora) {
  final h = horaMercado(m, ahora);
  var d = DateTime(h.year, h.month, h.day);
  final cerrada = h.weekday <= 5 && h.hour * 60 + h.minute >= minutoCierre(m);
  if (!cerrada) d = d.subtract(const Duration(days: 1));
  while (d.weekday > 5) {
    d = d.subtract(const Duration(days: 1));
  }
  return d;
}

/// ¿El instante [t] es anterior al cierre de la sesión [sesion] del mercado?
bool antesDelCierre(Mercado m, DateTime t, DateTime sesion) {
  final h = horaMercado(m, t);
  final cierre = DateTime(sesion.year, sesion.month, sesion.day)
      .add(Duration(minutes: minutoCierre(m)));
  return h.isBefore(cierre);
}

/// Hora española de apertura del mercado (texto), p. ej. "9:00" o "15:30".
String aperturaEnEspana(Mercado m, DateTime ahora) {
  if (m == Mercado.espana) return '9:00';
  // 9:30 en Nueva York pasado a hora de Madrid
  final ny = horaNuevaYork(ahora);
  final madrid = horaMadrid(ahora);
  final diferencia = madrid.difference(ny).inMinutes; // normalmente 360
  final minutos = 9 * 60 + 30 + diferencia;
  return '${minutos ~/ 60}:${(minutos % 60).toString().padLeft(2, '0')}';
}

/// Minuto del día (hora local del mercado) en que abre la sesión.
int minutoApertura(Mercado m) => m == Mercado.espana ? 9 * 60 : 9 * 60 + 30;

/// Siguiente día laborable (sin festivos).
DateTime siguienteLaborable(DateTime d) {
  var x = DateTime(d.year, d.month, d.day + 1);
  while (x.weekday > 5) {
    x = DateTime(x.year, x.month, x.day + 1);
  }
  return x;
}

/// Minuto del día (hora local del mercado) a partir del cual ya no se ponen órdenes
/// para la sesión en curso: queda menos de media hora de negociación y enseguida
/// llega el análisis del cierre, que es el que vale para la sesión siguiente.
int minutoUltimaOrden(Mercado m) => (m == Mercado.espana ? 17 * 60 + 30 : 16 * 60) - 30;

/// Sesión en la que vale una orden calculada ahora con el cierre de [fechaRef]: la
/// primera que todavía se pueda aprovechar. Si esa sesión ya ha empezado, la orden
/// vale desde este momento hasta su cierre; no se deja para el día siguiente, porque
/// la señal llegaría con más de un día de retraso.
DateTime sesionDeLaOrden(Mercado m, DateTime fechaRef, DateTime ahora) {
  final h = horaMercado(m, ahora);
  final hoy = DateTime(h.year, h.month, h.day);
  final minuto = h.hour * 60 + h.minute;
  var sesion = siguienteLaborable(fechaRef);
  while (sesion.isBefore(hoy) || (sesion == hoy && minuto >= minutoUltimaOrden(m))) {
    sesion = siguienteLaborable(sesion);
  }
  return sesion;
}

/// ¿Se puso la orden (en el instante [creada]) con la sesión [sesion] ya empezada?
/// Entonces solo cuentan los precios vistos desde ese momento.
bool puestaConLaSesionEmpezada(Mercado m, DateTime creada, DateTime sesion) {
  final minuto = minutoApertura(m);
  final apertura = DateTime(sesion.year, sesion.month, sesion.day, minuto ~/ 60, minuto % 60);
  return !horaMercado(m, creada).isBefore(apertura);
}

/// ¿Hay ahora mismo, según el reloj, una sesión en marcha? (sin contar festivos)
bool sesionEnMarcha(Mercado m, DateTime ahora) {
  final h = horaMercado(m, ahora);
  final minuto = h.hour * 60 + h.minute;
  return h.weekday <= 5 && minuto >= minutoApertura(m) && minuto < minutoCierre(m);
}

/// Para enseñar una orden: la sesión en la que puede ejecutarse vista desde ahora
/// (la primera laborable desde [validaDesde] que no haya terminado).
DateTime sesionVigente(Mercado m, DateTime validaDesde, DateTime ahora) {
  final h = horaMercado(m, ahora);
  final hoy = DateTime(h.year, h.month, h.day);
  final minuto = h.hour * 60 + h.minute;
  var sesion = DateTime(validaDesde.year, validaDesde.month, validaDesde.day);
  while (sesion.weekday > 5 ||
      sesion.isBefore(hoy) ||
      (sesion == hoy && minuto >= minutoCierre(m))) {
    sesion = siguienteLaborable(sesion);
  }
  return sesion;
}

/// "hoy", "mañana" o "el lunes"...
String nombreSesion(Mercado m, DateTime sesion, DateTime ahora) {
  final h = horaMercado(m, ahora);
  final hoy = DateTime(h.year, h.month, h.day);
  if (sesion == hoy) return 'hoy';
  if (sesion == DateTime(hoy.year, hoy.month, hoy.day + 1)) return 'mañana';
  const dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
  return 'el ${dias[sesion.weekday - 1]}';
}
