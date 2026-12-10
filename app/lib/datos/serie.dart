/// Series de precios diarios y dividendos.
library;

class Vela {
  final DateTime fecha; // solo día (sin hora)
  final double apertura, maximo, minimo, cierre, volumen;

  const Vela(this.fecha, this.apertura, this.maximo, this.minimo, this.cierre,
      this.volumen);

  List<num> toJson() => [
        fecha.millisecondsSinceEpoch,
        apertura,
        maximo,
        minimo,
        cierre,
        volumen
      ];

  static Vela fromJson(List<dynamic> j) => Vela(
        DateTime.fromMillisecondsSinceEpoch((j[0] as num).toInt()),
        (j[1] as num).toDouble(),
        (j[2] as num).toDouble(),
        (j[3] as num).toDouble(),
        (j[4] as num).toDouble(),
        (j[5] as num).toDouble(),
      );
}

class Dividendo {
  final DateTime fecha; // fecha ex-dividendo
  final double importe;
  const Dividendo(this.fecha, this.importe);

  List<num> toJson() => [fecha.millisecondsSinceEpoch, importe];
  static Dividendo fromJson(List<dynamic> j) => Dividendo(
      DateTime.fromMillisecondsSinceEpoch((j[0] as num).toInt()),
      (j[1] as num).toDouble());
}

class Serie {
  final String simbolo;
  List<Vela> velas;
  List<Dividendo> dividendos;
  List<DateTime> splits;
  DateTime? ultimaDescargaCompleta;

  Serie(this.simbolo, this.velas, this.dividendos,
      {List<DateTime>? splits, this.ultimaDescargaCompleta})
      : splits = splits ?? [];

  /// Copia con solo las últimas [n] velas (los dividendos se conservan todos).
  Serie recortada(int n) => Serie(
        simbolo,
        velas.length > n ? velas.sublist(velas.length - n) : List.of(velas),
        dividendos,
        splits: splits,
        ultimaDescargaCompleta: ultimaDescargaCompleta,
      );

  Vela? get ultima => velas.isEmpty ? null : velas.last;

  int indiceDe(DateTime fecha) {
    // búsqueda binaria de la fecha exacta, -1 si no está
    int lo = 0, hi = velas.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = velas[mid].fecha.compareTo(fecha);
      if (c == 0) return mid;
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return -1;
  }

  /// Sustituye o añade velas y dividendos más recientes.
  void fusionar(Serie nueva) {
    final mapa = {for (final v in velas) v.fecha: v};
    for (final v in nueva.velas) {
      mapa[v.fecha] = v;
    }
    velas = mapa.values.toList()..sort((a, b) => a.fecha.compareTo(b.fecha));
    final divs = {for (final d in dividendos) d.fecha: d};
    for (final d in nueva.dividendos) {
      divs[d.fecha] = d;
    }
    dividendos = divs.values.toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));
    splits = {...splits, ...nueva.splits}.toList()..sort();
  }

  Map<String, dynamic> toJson() => {
        'simbolo': simbolo,
        'velas': velas.map((v) => v.toJson()).toList(),
        'dividendos': dividendos.map((d) => d.toJson()).toList(),
        'splits': splits.map((d) => d.millisecondsSinceEpoch).toList(),
        'completa': ultimaDescargaCompleta?.millisecondsSinceEpoch,
      };

  static Serie fromJson(Map<String, dynamic> j) => Serie(
        j['simbolo'] as String,
        (j['velas'] as List).map((v) => Vela.fromJson(v as List)).toList(),
        (j['dividendos'] as List)
            .map((d) => Dividendo.fromJson(d as List))
            .toList(),
        splits: ((j['splits'] as List?) ?? const [])
            .map((d) => DateTime.fromMillisecondsSinceEpoch((d as num).toInt()))
            .toList(),
        ultimaDescargaCompleta: j['completa'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((j['completa'] as num).toInt()),
      );
}

DateTime soloDia(DateTime d) => DateTime(d.year, d.month, d.day);

/// La bolsa española cierra a las 17:35 (subasta). Una vela de hoy se
/// considera definitiva a partir de las 17:45.
bool velaCompleta(DateTime fechaVela, DateTime ahora) {
  final hoy = soloDia(ahora);
  if (fechaVela.isBefore(hoy)) return true;
  return ahora.hour * 60 + ahora.minute >= 17 * 60 + 45;
}
