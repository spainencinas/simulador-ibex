/// Datos del simulador: órdenes, posiciones, operaciones cerradas y cartera.
library;

import '../analisis/escenarios.dart';
import '../analisis/estrategia.dart';

DateTime _f(dynamic ms) => DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());
DateTime? _fn(dynamic ms) => ms == null ? null : _f(ms);
double _d(dynamic x) => (x as num).toDouble();
Map<String, bool> _cond(dynamic j) =>
    (j as Map).map((k, v) => MapEntry(k as String, v as bool));

/// Una subida del stop de una operación: la sesión a cuyo cierre se subió y dónde quedó.
class CambioStop {
  final DateTime fecha;
  final double stop;
  const CambioStop(this.fecha, this.stop);

  List<num> toJson() => [fecha.millisecondsSinceEpoch, stop];
  static CambioStop fromJson(dynamic j) => CambioStop(_f((j as List)[0]), _d(j[1]));
}

List<CambioStop> _cambios(dynamic j) =>
    [for (final x in (j as List? ?? const [])) CambioStop.fromJson(x)];

/// Orden de compra limitada para la próxima sesión.
///
/// El precio de compra, el stop y el objetivo se fijan la víspera (es la
/// previsión). Si en la sesión siguiente el precio no baja hasta [entrada],
/// no se compra y la orden caduca.
class Orden {
  final String simbolo, empresa;
  final DateTime fechaSenal;
  DateTime validaDesde; // sesión en la que vale la orden
  /// Cuándo se puso la orden. Si fue con la sesión ya empezada, solo cuentan los
  /// precios vistos desde ese momento (null = órdenes de versiones anteriores).
  DateTime? creada;
  /// Mínimo de la sesión la última vez que se miró (solo en órdenes puestas con la
  /// sesión empezada): sirve para saber si el precio ha bajado más después.
  double? minimoVisto;
  final double atr, puntuacion;
  final double precioReferencia; // cierre del día de la señal
  final double entrada, stop, objetivo; // fijados la víspera
  final Map<String, bool> condiciones;
  final List<String> motivos;
  final double tonoNoticias;
  /// De dónde sale la orden: '' = análisis técnico, 'noticia' = foco de noticias.
  final String origen;

  /// El repaso de escenarios que se hizo al poner la orden (vacío si no se pudo).
  List<ResultadoEscenario> escenarios;

  Orden({
    required this.simbolo,
    required this.empresa,
    required this.fechaSenal,
    required this.validaDesde,
    required this.atr,
    required this.puntuacion,
    required this.precioReferencia,
    required this.entrada,
    required this.stop,
    required this.objetivo,
    required this.condiciones,
    required this.motivos,
    this.tonoNoticias = 0,
    this.origen = '',
    this.creada,
    this.minimoVisto,
    this.escenarios = const [],
  });

  Plan get planPrevisto => Plan(entrada, stop, objetivo);

  /// Cuánto tiene que bajar desde el cierre para comprar (en %).
  double get retrocesoPct => (precioReferencia - entrada) / precioReferencia * 100;

  Map<String, dynamic> toJson() => {
        'simbolo': simbolo,
        'empresa': empresa,
        'fechaSenal': fechaSenal.millisecondsSinceEpoch,
        'validaDesde': validaDesde.millisecondsSinceEpoch,
        'atr': atr,
        'puntuacion': puntuacion,
        'precioRef': precioReferencia,
        'entrada': entrada,
        'stop': stop,
        'objetivo': objetivo,
        'condiciones': condiciones,
        'motivos': motivos,
        'tono': tonoNoticias,
        if (origen.isNotEmpty) 'origen': origen,
        if (creada != null) 'creada': creada!.millisecondsSinceEpoch,
        if (minimoVisto != null) 'minimoVisto': minimoVisto,
        if (escenarios.isNotEmpty) 'escenarios': [for (final e in escenarios) e.toJson()],
      };

  static Orden fromJson(Map<String, dynamic> j) {
    final ref = _d(j['precioRef']);
    final atr = _d(j['atr']);
    // Órdenes de versiones anteriores (sin precio fijado): al precio de cierre
    final antiguo = planDesde(ref, atr);
    final senal = _f(j['fechaSenal']);
    return Orden(
      simbolo: j['simbolo'] as String,
      empresa: j['empresa'] as String,
      fechaSenal: senal,
      validaDesde: _fn(j['validaDesde']) ?? DateTime(senal.year, senal.month, senal.day + 1),
      atr: atr,
      puntuacion: _d(j['puntuacion']),
      precioReferencia: ref,
      entrada: _d(j['entrada'] ?? antiguo.entrada),
      stop: _d(j['stop'] ?? antiguo.stop),
      objetivo: _d(j['objetivo'] ?? antiguo.objetivo),
      condiciones: _cond(j['condiciones']),
      motivos: (j['motivos'] as List).cast<String>(),
      tonoNoticias: _d(j['tono'] ?? 0),
      origen: j['origen'] as String? ?? '',
      creada: _fn(j['creada']),
      minimoVisto: (j['minimoVisto'] as num?)?.toDouble(),
      escenarios: [
        for (final e in (j['escenarios'] as List?) ?? const [])
          ResultadoEscenario.fromJson(Map<String, dynamic>.from(e as Map))
      ],
    );
  }
}

/// Operación abierta.
class Posicion {
  final String simbolo, empresa;
  final DateTime fechaSenal, fechaEntrada;
  final double entrada, stopInicial, coste, puntuacion;
  final int acciones;
  final Map<String, bool> condiciones;
  final List<String> motivos;
  double stop;

  /// El precio de venta. Con el objetivo móvil sube con el valor (nunca baja): el que
  /// se puso al comprar está en [objetivoInicial] y cada subida, en [cambiosObjetivo].
  double objetivo;
  final double objetivoInicial;
  final List<CambioStop> cambiosObjetivo;

  /// ¿Lleva las reglas de la 0.7.8? El objetivo sube mientras el valor sigue con buen
  /// ritmo y, cumplido el plazo, la operación sigue mientras vaya ganando.
  final bool objetivoMovil;

  /// Comprada de verdad por el usuario (lista «Compradas por mí») y a qué precio. La
  /// app no vende por él: cuando las reglas dicen vender, lo apunta aquí y avisa.
  final bool real;
  final double? precioReal;
  String? ventaMotivo;
  double? ventaPrecio;
  DateTime? ventaFecha;
  DateTime? ventaAvisada; // última vez que sonó la alarma de venta

  /// Orden de venta puesta porque ha perdido fuerza y hay otro valor con más: se vende
  /// en la apertura de la primera sesión posterior a [cambioTras]. [cambioPor]: el otro.
  DateTime? cambioTras;
  String? cambioPor;
  bool get enVenta => cambioTras != null;
  double ultimoPrecio;
  int sesiones;
  DateTime? ultimaRevisada; // última vela completa ya procesada
  final String moneda; // 'EUR' o 'USD'
  final double cambioEntrada; // dólares por euro al comprar (1 si es en euros)
  double ultimoCambio; // dólares por euro ahora
  final bool intradia; // comprada a mitad de sesión
  final bool ruptura; // compra por subida fuerte (ruptura con volumen)
  final String origen; // '' = análisis técnico, 'noticia' = foco de noticias
  final double? minimoEntrada; // mínimo del día en el momento de comprar a mitad de sesión
  final int? maxSesiones; // plazo máximo (null = operaciones de antes de la 0.7.6: 20 sesiones)
  /// Cada vez que se ha subido el stop (el inicial está en [stopInicial]; el de ahora, en [stop]).
  final List<CambioStop> cambiosStop;

  /// Cuándo apuntó la app la compra (día y hora del análisis en que entró); null en las
  /// compradas con versiones anteriores a la 0.7.8.
  DateTime? registrada;

  Posicion({
    required this.simbolo,
    required this.empresa,
    required this.fechaSenal,
    required this.fechaEntrada,
    required this.entrada,
    required this.stopInicial,
    required this.objetivo,
    required this.coste,
    required this.puntuacion,
    required this.acciones,
    required this.condiciones,
    required this.motivos,
    required this.stop,
    required this.ultimoPrecio,
    this.sesiones = 0,
    this.ultimaRevisada,
    this.moneda = 'EUR',
    this.cambioEntrada = 1,
    this.ultimoCambio = 1,
    this.intradia = false,
    this.ruptura = false,
    this.origen = '',
    this.minimoEntrada,
    this.maxSesiones,
    List<CambioStop>? cambiosStop,
    this.registrada,
    double? objetivoInicial,
    List<CambioStop>? cambiosObjetivo,
    this.objetivoMovil = false,
    this.real = false,
    this.precioReal,
    this.ventaMotivo,
    this.ventaPrecio,
    this.ventaFecha,
    this.ventaAvisada,
    this.cambioTras,
    this.cambioPor,
  })  : cambiosStop = cambiosStop ?? <CambioStop>[],
        objetivoInicial = objetivoInicial ?? objetivo,
        cambiosObjetivo = cambiosObjetivo ?? <CambioStop>[];

  bool get enDolares => moneda == 'USD';

  /// ¿Se ha subido el objetivo desde que se compró?
  bool get objetivoSubido => objetivo > objetivoInicial + 1e-9;

  /// Sesiones de plazo y si ya las ha cumplido (con el objetivo móvil sigue abierta
  /// mientras vaya ganando).
  int get plazo => maxSesiones ?? Riesgo.sesionesAnteriores;
  bool get pasadaDePlazo => sesiones >= plazo;

  /// Comprada de verdad: ¿dicen ya las reglas que toca vender?
  bool get tocaVender => ventaMotivo != null;

  /// El precio al que se compró (el del usuario en las compradas de verdad).
  double get precioCompra => precioReal ?? entrada;

  /// ¿Es una entrada reciente? (apuntada hace menos de un día; las de versiones
  /// anteriores, mientras no haya cerrado su primera sesión)
  bool recienteEn(DateTime ahora) {
    final r = registrada;
    return r != null ? ahora.difference(r).inHours < 24 : sesiones == 0;
  }
  double get _comisionVenta => Riesgo.comision + (enDolares ? Riesgo.comisionCambio : 0);

  /// ¿Se ha subido el stop desde que se compró?
  bool get stopSubido => stop > stopInicial + 1e-9;

  /// Resultado (en % sobre lo invertido, con comisiones) si se vendiera a [precio].
  double resultadoPctSiVendeA(double precio) =>
      (acciones * precio * (1 - Riesgo.deslizamiento) * (1 - _comisionVenta) / ultimoCambio -
              coste) /
          coste *
          100;

  /// Valor actual en euros
  double get valorActual => acciones * ultimoPrecio / ultimoCambio;
  double get resultadoEur =>
      acciones * ultimoPrecio * (1 - _comisionVenta) / ultimoCambio - coste;
  double get resultadoPct => resultadoEur / coste * 100;

  Map<String, dynamic> toJson() => {
        'simbolo': simbolo,
        'empresa': empresa,
        'fechaSenal': fechaSenal.millisecondsSinceEpoch,
        'fechaEntrada': fechaEntrada.millisecondsSinceEpoch,
        'entrada': entrada,
        'stopInicial': stopInicial,
        'objetivo': objetivo,
        'coste': coste,
        'puntuacion': puntuacion,
        'acciones': acciones,
        'condiciones': condiciones,
        'motivos': motivos,
        'stop': stop,
        'ultimoPrecio': ultimoPrecio,
        'sesiones': sesiones,
        'ultimaRevisada': ultimaRevisada?.millisecondsSinceEpoch,
        'moneda': moneda,
        'cambioEntrada': cambioEntrada,
        'ultimoCambio': ultimoCambio,
        'intradia': intradia,
        'ruptura': ruptura,
        if (origen.isNotEmpty) 'origen': origen,
        'minimoEntrada': minimoEntrada,
        if (maxSesiones != null) 'maxSesiones': maxSesiones,
        if (cambiosStop.isNotEmpty) 'cambiosStop': [for (final x in cambiosStop) x.toJson()],
        if (registrada != null) 'registrada': registrada!.millisecondsSinceEpoch,
        'objetivoInicial': objetivoInicial,
        if (cambiosObjetivo.isNotEmpty)
          'cambiosObjetivo': [for (final x in cambiosObjetivo) x.toJson()],
        'movil': objetivoMovil,
        if (real) 'real': true,
        if (precioReal != null) 'precioReal': precioReal,
        if (ventaMotivo != null) 'ventaMotivo': ventaMotivo,
        if (ventaPrecio != null) 'ventaPrecio': ventaPrecio,
        if (ventaFecha != null) 'ventaFecha': ventaFecha!.millisecondsSinceEpoch,
        if (ventaAvisada != null) 'ventaAvisada': ventaAvisada!.millisecondsSinceEpoch,
        if (cambioTras != null) 'cambioTras': cambioTras!.millisecondsSinceEpoch,
        if (cambioPor != null) 'cambioPor': cambioPor,
      };

  static Posicion fromJson(Map<String, dynamic> j) {
    final p = _desdeJson(j);
    // Posiciones de versiones anteriores con el stop ya subido al precio de entrada:
    // se apunta esa subida para que el historial la enseñe.
    if (p.cambiosStop.isEmpty && p.stopSubido) {
      p.cambiosStop.add(CambioStop(p.ultimaRevisada ?? p.fechaEntrada, p.stop));
    }
    return p;
  }

  static Posicion _desdeJson(Map<String, dynamic> j) => Posicion(
        simbolo: j['simbolo'] as String,
        empresa: j['empresa'] as String,
        fechaSenal: _f(j['fechaSenal']),
        fechaEntrada: _f(j['fechaEntrada']),
        entrada: _d(j['entrada']),
        stopInicial: _d(j['stopInicial']),
        objetivo: _d(j['objetivo']),
        coste: _d(j['coste']),
        puntuacion: _d(j['puntuacion']),
        acciones: (j['acciones'] as num).toInt(),
        condiciones: _cond(j['condiciones']),
        motivos: (j['motivos'] as List).cast<String>(),
        stop: _d(j['stop']),
        ultimoPrecio: _d(j['ultimoPrecio']),
        sesiones: (j['sesiones'] as num).toInt(),
        ultimaRevisada: _fn(j['ultimaRevisada']),
        moneda: (j['moneda'] as String?) ?? 'EUR',
        cambioEntrada: _d(j['cambioEntrada'] ?? 1),
        ultimoCambio: _d(j['ultimoCambio'] ?? 1),
        intradia: (j['intradia'] as bool?) ?? false,
        ruptura: (j['ruptura'] as bool?) ?? false,
        origen: j['origen'] as String? ?? '',
        minimoEntrada: j['minimoEntrada'] == null ? null : _d(j['minimoEntrada']),
        maxSesiones: (j['maxSesiones'] as num?)?.toInt(),
        cambiosStop: _cambios(j['cambiosStop']),
        registrada: _fn(j['registrada']),
        objetivoInicial: j['objetivoInicial'] == null ? null : _d(j['objetivoInicial']),
        cambiosObjetivo: _cambios(j['cambiosObjetivo']),
        // Las abiertas con la 0.7.6 o la 0.7.7 por señal técnica (objetivo a 4 veces lo
        // arriesgado y 40 sesiones) pasan a las reglas nuevas; el resto sigue como estaba
        objetivoMovil: (j['movil'] as bool?) ??
            ((j['maxSesiones'] as num?)?.toInt() == Riesgo.sesionesMaximas &&
                (j['origen'] as String? ?? '') != 'noticia' &&
                j['ruptura'] != true),
        real: j['real'] == true,
        precioReal: j['precioReal'] == null ? null : _d(j['precioReal']),
        ventaMotivo: j['ventaMotivo'] as String?,
        ventaPrecio: j['ventaPrecio'] == null ? null : _d(j['ventaPrecio']),
        ventaFecha: _fn(j['ventaFecha']),
        ventaAvisada: _fn(j['ventaAvisada']),
        cambioTras: _fn(j['cambioTras']),
        cambioPor: j['cambioPor'] as String?,
      );
}

/// Operación cerrada, con su diagnóstico.
class Operacion {
  final String simbolo, empresa;
  final DateTime fechaEntrada, fechaSalida;
  final double entrada, stopInicial, objetivo, salida, coste, resultadoEur,
      resultadoPct, puntuacion;
  final int acciones, sesiones;
  final String motivoSalida;
  final String leccion;
  final Map<String, bool> condiciones;
  final String moneda;
  final bool intradia;
  final bool ruptura;
  final String origen;
  /// Dónde estaba el stop al vender (null = operaciones de versiones anteriores, que
  /// no lo guardaban) y cada vez que se subió.
  final double? stopFinal;
  final List<CambioStop> cambiosStop;

  /// El objetivo que se puso al comprar (null = el mismo que [objetivo], que es el que
  /// había al vender) y cada vez que se subió.
  final double? objetivoInicial;
  final List<CambioStop> cambiosObjetivo;

  /// Operación de verdad del usuario (no del simulador) y el precio al que compró.
  final bool real;
  final double? precioReal;

  Operacion({
    required this.simbolo,
    required this.empresa,
    required this.fechaEntrada,
    required this.fechaSalida,
    required this.entrada,
    required this.stopInicial,
    required this.objetivo,
    required this.salida,
    required this.coste,
    required this.resultadoEur,
    required this.resultadoPct,
    required this.puntuacion,
    required this.acciones,
    required this.sesiones,
    required this.motivoSalida,
    required this.leccion,
    required this.condiciones,
    this.moneda = 'EUR',
    this.intradia = false,
    this.ruptura = false,
    this.origen = '',
    this.stopFinal,
    this.cambiosStop = const [],
    this.objetivoInicial,
    this.cambiosObjetivo = const [],
    this.real = false,
    this.precioReal,
  });

  bool get acierto => resultadoEur > 0;

  /// ¿Se subió el objetivo durante la operación?
  bool get objetivoSubido => objetivoInicial != null && objetivo > objetivoInicial! + 1e-9;

  /// El stop que había al vender. En las operaciones de versiones anteriores no se
  /// guardaba: solo se sabe cuando la venta fue justo en el stop.
  double? get stopAlVender {
    if (stopFinal != null) return stopFinal;
    if (motivoSalida.startsWith('stop en precio de entrada')) return entrada;
    if (motivoSalida.startsWith('stop loss')) return stopInicial;
    return null;
  }

  /// ¿Se subió el stop durante la operación? (null = no se sabe)
  bool? get stopSubido {
    final s = stopAlVender;
    return s == null ? null : s > stopInicial + 1e-9;
  }

  /// Cuántas veces se subió (0 si no se movió o no se sabe).
  int get subidasStop =>
      cambiosStop.isNotEmpty ? cambiosStop.length : (stopSubido == true ? 1 : 0);
  double get riesgoPct => (entrada - stopInicial) / entrada * 100;

  /// Resultado medido en veces el riesgo asumido (R)
  double get multiploR => riesgoPct > 0 ? resultadoPct / riesgoPct : 0;

  Map<String, dynamic> toJson() => {
        'simbolo': simbolo,
        'empresa': empresa,
        'fechaEntrada': fechaEntrada.millisecondsSinceEpoch,
        'fechaSalida': fechaSalida.millisecondsSinceEpoch,
        'entrada': entrada,
        'stopInicial': stopInicial,
        'objetivo': objetivo,
        'salida': salida,
        'coste': coste,
        'resultadoEur': resultadoEur,
        'resultadoPct': resultadoPct,
        'puntuacion': puntuacion,
        'acciones': acciones,
        'sesiones': sesiones,
        'motivoSalida': motivoSalida,
        'leccion': leccion,
        'condiciones': condiciones,
        'moneda': moneda,
        'intradia': intradia,
        'ruptura': ruptura,
        if (origen.isNotEmpty) 'origen': origen,
        if (stopFinal != null) 'stopFinal': stopFinal,
        if (cambiosStop.isNotEmpty) 'cambiosStop': [for (final x in cambiosStop) x.toJson()],
        if (objetivoInicial != null) 'objetivoInicial': objetivoInicial,
        if (cambiosObjetivo.isNotEmpty)
          'cambiosObjetivo': [for (final x in cambiosObjetivo) x.toJson()],
        if (real) 'real': true,
        if (precioReal != null) 'precioReal': precioReal,
      };

  static Operacion fromJson(Map<String, dynamic> j) => Operacion(
        simbolo: j['simbolo'] as String,
        empresa: j['empresa'] as String,
        fechaEntrada: _f(j['fechaEntrada']),
        fechaSalida: _f(j['fechaSalida']),
        entrada: _d(j['entrada']),
        stopInicial: _d(j['stopInicial']),
        objetivo: _d(j['objetivo']),
        salida: _d(j['salida']),
        coste: _d(j['coste']),
        resultadoEur: _d(j['resultadoEur']),
        resultadoPct: _d(j['resultadoPct']),
        puntuacion: _d(j['puntuacion']),
        acciones: (j['acciones'] as num).toInt(),
        sesiones: (j['sesiones'] as num).toInt(),
        motivoSalida: j['motivoSalida'] as String,
        leccion: j['leccion'] as String,
        condiciones: _cond(j['condiciones']),
        moneda: (j['moneda'] as String?) ?? 'EUR',
        intradia: (j['intradia'] as bool?) ?? false,
        ruptura: (j['ruptura'] as bool?) ?? false,
        origen: j['origen'] as String? ?? '',
        stopFinal: j['stopFinal'] == null ? null : _d(j['stopFinal']),
        cambiosStop: _cambios(j['cambiosStop']),
        objetivoInicial: j['objetivoInicial'] == null ? null : _d(j['objetivoInicial']),
        cambiosObjetivo: _cambios(j['cambiosObjetivo']),
        real: j['real'] == true,
        precioReal: j['precioReal'] == null ? null : _d(j['precioReal']),
      );
}

/// Mensaje para el usuario ("qué tengo que hacer").
class Aviso {
  final DateTime fecha;
  final String titulo, texto;
  final String tipo; // compra, venta, stop, subestop, alarma (compradas de verdad), info...
  Aviso(this.fecha, this.tipo, this.titulo, this.texto);

  Map<String, dynamic> toJson() =>
      {'f': fecha.millisecondsSinceEpoch, 'tipo': tipo, 't': titulo, 'x': texto};
  static Aviso fromJson(Map<String, dynamic> j) =>
      Aviso(_f(j['f']), j['tipo'] as String, j['t'] as String, j['x'] as String);
}

class Cartera {
  double capitalInicial;
  double importePorOperacion;
  int maxOperaciones;
  double caja;
  List<Orden> ordenes;
  List<Posicion> posiciones;
  List<Operacion> operaciones;
  List<Aviso> avisos;
  Map<String, double> pesos;
  double umbral;
  double mediaR; // media móvil del resultado en R (para el aprendizaje)
  DateTime? ultimaSenal; // sesión española con la que se generaron señales
  DateTime? ultimaSenalEeuu; // sesión de Nueva York con la que se generaron señales
  double cambioUsd; // dólares por euro (último conocido)
  double retroceso; // la orden de compra se pone a cierre − retroceso × ATR
  int ordenesEjecutadas; // previsiones de entrada que se cumplieron
  int ordenesNoEjecutadas; // órdenes que caducaron sin llegar al precio
  // Simulaciones fuera de la cartera (no usan el capital; sirven para aprender)
  List<Orden> ordenesSombra;
  List<Posicion> posicionesSombra;
  List<Operacion> operacionesSombra;
  int sombraEjecutadas, sombraNoEjecutadas;
  Map<String, int> intradia; // entradas a mitad de sesión por día y bolsa
  // Diario de aprendizaje: qué ha aprendido y cuándo ({f, tipo, t, x})
  List<Map<String, dynamic>> diario;
  DateTime? ultimoEntrenamiento; // último entrenamiento automático con el histórico
  DateTime? ultimaActualizacion;
  List<Map<String, dynamic>> evolucion; // [{f, valor}] valor de cartera diario
  /// Comprar al momento los valores con orden que no bajan a mi precio y se van hacia arriba.
  bool compraAlMomento;

  /// Qué hacer cuando un valor de la cartera ha perdido la fuerza con la que se compró y
  /// hay otro con más esperando sitio: 'vender' (lo vende y deja el hueco), 'avisar'
  /// (solo lo propone) o 'no'.
  String rotacion;

  /// Ventas por falta de fuerza que faltan por medir: [{s, e, f, p, por}] y lo medido
  /// (cuántas y la suma de lo que hizo después el valor vendido, en %).
  List<Map<String, dynamic>> rotaciones;
  int rotacionesMedidas;
  double rotacionesSuma;

  /// Lo que el usuario ha comprado de verdad siguiendo a la app («Compradas por mí»):
  /// se llevan con las mismas reglas, pero la app solo avisa (con alarma); no vende.
  List<Posicion> reales;
  List<Operacion> operacionesReales;

  /// Valores con orden de compra que el usuario quiere comprar de verdad: cuando el
  /// simulador entra en uno de ellos, suena la alarma de compra.
  List<String> vigiladas;

  Cartera({
    this.capitalInicial = 100000,
    this.importePorOperacion = 10000,
    this.maxOperaciones = 5,
    double? caja,
    List<Orden>? ordenes,
    List<Posicion>? posiciones,
    List<Operacion>? operaciones,
    List<Aviso>? avisos,
    Map<String, double>? pesos,
    this.umbral = umbralInicial,
    this.mediaR = 0,
    this.ultimaSenal,
    this.ultimaSenalEeuu,
    this.cambioUsd = 0,
    this.retroceso = retrocesoInicial,
    this.ordenesEjecutadas = 0,
    this.ordenesNoEjecutadas = 0,
    List<Orden>? ordenesSombra,
    List<Posicion>? posicionesSombra,
    List<Operacion>? operacionesSombra,
    this.sombraEjecutadas = 0,
    this.sombraNoEjecutadas = 0,
    Map<String, int>? intradia,
    List<Map<String, dynamic>>? diario,
    this.ultimoEntrenamiento,
    this.ultimaActualizacion,
    List<Map<String, dynamic>>? evolucion,
    this.compraAlMomento = true,
    this.rotacion = 'vender',
    List<Map<String, dynamic>>? rotaciones,
    this.rotacionesMedidas = 0,
    this.rotacionesSuma = 0,
    List<Posicion>? reales,
    List<Operacion>? operacionesReales,
    List<String>? vigiladas,
  })  : caja = caja ?? capitalInicial,
        reales = reales ?? [],
        rotaciones = rotaciones ?? [],
        operacionesReales = operacionesReales ?? [],
        vigiladas = vigiladas ?? [],
        ordenes = ordenes ?? [],
        posiciones = posiciones ?? [],
        operaciones = operaciones ?? [],
        ordenesSombra = ordenesSombra ?? [],
        posicionesSombra = posicionesSombra ?? [],
        operacionesSombra = operacionesSombra ?? [],
        intradia = intradia ?? {},
        diario = diario ?? [],
        avisos = avisos ?? [],
        pesos = pesos ?? Map.of(pesosIniciales),
        evolucion = evolucion ?? [];

  /// Operaciones cerradas por subida fuerte (en la cartera y simuladas).
  List<Operacion> get operacionesRuptura =>
      [...operaciones, ...operacionesSombra].where((o) => o.ruptura).toList();

  /// Las de una bolsa ([eeuu] = Nasdaq; si no, bolsa española).
  List<Operacion> operacionesRupturaEn(bool eeuu) =>
      operacionesRuptura.where((o) => (o.moneda == 'USD') == eeuu).toList();

  /// Las compras por subida fuerte pasan a la cartera cuando han demostrado
  /// que funcionan en simulación en esa bolsa: al menos 20 cerradas y
  /// resultado medio positivo (más de un 0,3 % por operación).
  bool rupturasProbadasEn(bool eeuu) {
    final l = operacionesRupturaEn(eeuu);
    if (l.length < 20) return false;
    final media = l.map((o) => o.resultadoPct).reduce((a, b) => a + b) / l.length;
    return media > 0.3;
  }

  /// Operaciones cerradas que se compraron al momento, al escaparse el valor hacia
  /// arriba ([eeuu] = Nasdaq; si no, bolsa española). En la cartera y simuladas.
  List<Operacion> operacionesAlMomentoEn(bool eeuu) => [...operaciones, ...operacionesSombra]
      .where((o) => o.origen == 'escape' && (o.moneda == 'USD') == eeuu)
      .toList();

  /// Operaciones cerradas nacidas de una noticia (en la cartera y simuladas).
  List<Operacion> get operacionesNoticia =>
      [...operaciones, ...operacionesSombra].where((o) => o.origen == 'noticia').toList();

  /// Las compras por noticia pasan a la cartera cuando han demostrado que
  /// funcionan en simulación: al menos 20 cerradas y resultado medio positivo
  /// (más de un 0,3 % por operación).
  bool get noticiasProbadas {
    final l = operacionesNoticia;
    if (l.length < 20) return false;
    final media = l.map((o) => o.resultadoPct).reduce((a, b) => a + b) / l.length;
    return media > 0.3;
  }

  double get valorPosiciones =>
      posiciones.fold(0.0, (a, p) => a + p.valorActual);
  double get valorTotal => caja + valorPosiciones;

  /// Sitios ocupados de la cartera: lo que llevo (menos lo que ya tiene puesta la orden
  /// de venta por falta de fuerza) y las órdenes de compra.
  int get ocupadas => posiciones.where((p) => !p.enVenta).length + ordenes.length;

  /// Cuántas compras más caben. Por número de operaciones; y, con ese número ya
  /// completo, una más si el dinero libre (quitando el de las órdenes puestas) llega al
  /// menos a media operación: así no se queda dinero parado sin invertir.
  int get huecos {
    final porNumero = maxOperaciones - ocupadas;
    if (porNumero > 0) return porNumero;
    final libre = caja - ordenes.length * importePorOperacion;
    return libre >= importePorOperacion * 0.5 ? 1 : 0;
  }

  /// Lo que se pagó por las operaciones abiertas (comisiones incluidas).
  double get invertido => posiciones.fold(0.0, (a, p) => a + p.coste);

  /// Lo que se ganaría o perdería vendiendo ahora todo lo abierto (con comisiones).
  double get resultadoAbierto => posiciones.fold(0.0, (a, p) => a + p.resultadoEur);
  double get rentabilidadTotalPct => (valorTotal / capitalInicial - 1) * 100;

  /// Lo comprado de verdad: lo que costó y cómo va (con una comisión de venta estimada).
  double get invertidoReal => reales.fold(0.0, (a, p) => a + p.coste);
  double get resultadoRealAbierto => reales.fold(0.0, (a, p) => a + p.resultadoEur);

  /// La comprada de verdad de ese valor, si la hay.
  Posicion? realDe(String simbolo) {
    for (final p in reales) {
      if (p.simbolo == simbolo) return p;
    }
    return null;
  }

  /// Rentabilidad desde el último día del mes anterior
  double get rentabilidadMesPct {
    final ahora = DateTime.now();
    final inicioMes = DateTime(ahora.year, ahora.month, 1);
    double? base;
    for (final e in evolucion) {
      final f = _f(e['f']);
      if (f.isBefore(inicioMes)) base = _d(e['v']);
    }
    base ??= evolucion.isNotEmpty ? _d(evolucion.first['v']) : capitalInicial;
    return (valorTotal / base - 1) * 100;
  }

  /// Cambia el capital y el reparto de la cartera simulada.
  /// Devuelve un mensaje de error, o null si todo ha ido bien.
  String? configurar({required double capital, required double importe, required int maxOps}) {
    if (capital < 100) return 'El capital tiene que ser de al menos 100 €.';
    if (importe < 10 || importe > capital) {
      return 'El importe por operación tiene que estar entre 10 € y el capital.';
    }
    if (maxOps < 1 || maxOps > 20) return 'Pon entre 1 y 20 operaciones a la vez.';
    final nuevaCaja = caja + (capital - capitalInicial);
    if (nuevaCaja < 0) {
      return 'Ahora mismo hay ${valorPosiciones.toStringAsFixed(0)} € invertidos: '
          'el capital no puede ser menor que eso.';
    }
    if (capital != capitalInicial) evolucion.clear();
    caja = nuevaCaja;
    capitalInicial = capital;
    importePorOperacion = importe;
    maxOperaciones = maxOps;
    return null;
  }

  /// Apunta algo en el diario de aprendizaje.
  void anotar(String tipo, String titulo, String texto) {
    diario.insert(0, {
      'f': DateTime.now().millisecondsSinceEpoch,
      'tipo': tipo,
      't': titulo,
      'x': texto,
    });
    if (diario.length > 150) diario.removeRange(150, diario.length);
  }

  void avisar(String tipo, String titulo, String texto) {
    avisos.insert(0, Aviso(DateTime.now(), tipo, titulo, texto));
    if (avisos.length > 200) avisos.removeRange(200, avisos.length);
  }

  Map<String, dynamic> toJson() => {
        'capitalInicial': capitalInicial,
        'importe': importePorOperacion,
        'max': maxOperaciones,
        'caja': caja,
        'ordenes': ordenes.map((o) => o.toJson()).toList(),
        'posiciones': posiciones.map((p) => p.toJson()).toList(),
        'operaciones': operaciones.map((o) => o.toJson()).toList(),
        'avisos': avisos.map((a) => a.toJson()).toList(),
        'pesos': pesos,
        'umbral': umbral,
        'mediaR': mediaR,
        'ultimaSenal': ultimaSenal?.millisecondsSinceEpoch,
        'ultimaSenalEeuu': ultimaSenalEeuu?.millisecondsSinceEpoch,
        'cambioUsd': cambioUsd,
        'retroceso': retroceso,
        'ordenesEjecutadas': ordenesEjecutadas,
        'ordenesNoEjecutadas': ordenesNoEjecutadas,
        'ordenesSombra': ordenesSombra.map((o) => o.toJson()).toList(),
        'posicionesSombra': posicionesSombra.map((p) => p.toJson()).toList(),
        'operacionesSombra': operacionesSombra.map((o) => o.toJson()).toList(),
        'sombraEjecutadas': sombraEjecutadas,
        'sombraNoEjecutadas': sombraNoEjecutadas,
        'intradia': intradia,
        'diario': diario,
        'ultimoEntrenamiento': ultimoEntrenamiento?.millisecondsSinceEpoch,
        'ultimaActualizacion': ultimaActualizacion?.millisecondsSinceEpoch,
        'evolucion': evolucion,
        'alMomento': compraAlMomento,
        'rotacion': rotacion,
        if (rotaciones.isNotEmpty) 'rotaciones': rotaciones,
        'rotMedidas': rotacionesMedidas,
        'rotSuma': rotacionesSuma,
        if (reales.isNotEmpty) 'reales': reales.map((p) => p.toJson()).toList(),
        if (operacionesReales.isNotEmpty)
          'operacionesReales': operacionesReales.map((o) => o.toJson()).toList(),
        if (vigiladas.isNotEmpty) 'vigiladas': vigiladas,
      };

  static Cartera fromJson(Map<String, dynamic> j) {
    final pesos = Map.of(pesosIniciales);
    (j['pesos'] as Map?)?.forEach((k, v) => pesos[k as String] = _d(v));
    List<T> lista<T>(String k, T Function(Map<String, dynamic>) f) =>
        ((j[k] as List?) ?? const [])
            .map((e) => f(e as Map<String, dynamic>))
            .toList();
    return Cartera(
      capitalInicial: _d(j['capitalInicial']),
      importePorOperacion: _d(j['importe']),
      maxOperaciones: (j['max'] as num).toInt(),
      caja: _d(j['caja']),
      ordenes: lista('ordenes', Orden.fromJson),
      posiciones: lista('posiciones', Posicion.fromJson),
      operaciones: lista('operaciones', Operacion.fromJson),
      avisos: lista('avisos', Aviso.fromJson),
      pesos: pesos,
      umbral: _d(j['umbral'] ?? umbralInicial).clamp(3.0, 6.5).toDouble(),
      mediaR: _d(j['mediaR'] ?? 0),
      ultimaSenal: _fn(j['ultimaSenal']),
      ultimaSenalEeuu: _fn(j['ultimaSenalEeuu']),
      cambioUsd: _d(j['cambioUsd'] ?? 0),
      retroceso: _d(j['retroceso'] ?? retrocesoInicial),
      ordenesEjecutadas: ((j['ordenesEjecutadas'] as num?) ?? 0).toInt(),
      ordenesNoEjecutadas: ((j['ordenesNoEjecutadas'] as num?) ?? 0).toInt(),
      ordenesSombra: lista('ordenesSombra', Orden.fromJson),
      posicionesSombra: lista('posicionesSombra', Posicion.fromJson),
      operacionesSombra: lista('operacionesSombra', Operacion.fromJson),
      sombraEjecutadas: ((j['sombraEjecutadas'] as num?) ?? 0).toInt(),
      sombraNoEjecutadas: ((j['sombraNoEjecutadas'] as num?) ?? 0).toInt(),
      intradia: ((j['intradia'] as Map?) ?? const {})
          .map((k, v) => MapEntry(k as String, (v as num).toInt())),
      diario: ((j['diario'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      ultimoEntrenamiento: _fn(j['ultimoEntrenamiento']),
      ultimaActualizacion: _fn(j['ultimaActualizacion']),
      evolucion: ((j['evolucion'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      compraAlMomento: j['alMomento'] != false,
      rotacion: (j['rotacion'] as String?) ?? 'vender',
      rotaciones: ((j['rotaciones'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      rotacionesMedidas: ((j['rotMedidas'] as num?) ?? 0).toInt(),
      rotacionesSuma: ((j['rotSuma'] as num?) ?? 0).toDouble(),
      reales: lista('reales', Posicion.fromJson),
      operacionesReales: lista('operacionesReales', Operacion.fromJson),
      vigiladas: ((j['vigiladas'] as List?) ?? const []).cast<String>().toList(),
    );
  }
}
