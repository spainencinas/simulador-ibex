/// Información de dividendos de cada valor.
library;

import '../datos/serie.dart';

class InfoDividendo {
  final double rentabilidadPct; // pagado en los últimos 12 meses / precio
  final double importe12m;
  final DateTime? proximaFecha; // estimada según el calendario del año pasado
  final double? proximoImporte;
  final DateTime? ultimaFecha;

  InfoDividendo(this.rentabilidadPct, this.importe12m, this.proximaFecha,
      this.proximoImporte, this.ultimaFecha);

  int? get diasHastaProximo => proximaFecha?.difference(soloDia(DateTime.now())).inDays;

  /// Dividendo atractivo (más de un 2 % anual) en los próximos 15 días
  bool get atractivoProximo =>
      proximaFecha != null &&
      (diasHastaProximo ?? 99) >= 1 &&
      (diasHastaProximo ?? 99) <= 15 &&
      rentabilidadPct >= 2;
}

InfoDividendo infoDividendo(Serie s, {DateTime? referencia}) {
  final ref = soloDia(referencia ?? DateTime.now());
  final precio = s.ultima?.cierre ?? 0;
  final hace1 = DateTime(ref.year - 1, ref.month, ref.day);
  final ult12 = s.dividendos.where((d) => d.fecha.isAfter(hace1)).toList();
  final suma = ult12.fold<double>(0, (a, d) => a + d.importe);

  DateTime? prox;
  double? proxImp;
  for (final d in s.dividendos.where((d) => d.fecha.isAfter(
      DateTime(ref.year - 1, ref.month, ref.day).subtract(const Duration(days: 5))))) {
    final est = DateTime(d.fecha.year + 1, d.fecha.month, d.fecha.day);
    if (est.isAfter(ref) && est.difference(ref).inDays <= 120) {
      if (prox == null || est.isBefore(prox)) {
        prox = est;
        proxImp = d.importe;
      }
    }
  }
  return InfoDividendo(precio > 0 ? suma / precio * 100 : 0, suma, prox, proxImp,
      s.dividendos.isEmpty ? null : s.dividendos.last.fecha);
}
