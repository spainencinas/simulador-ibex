import 'package:flutter/material.dart';

import '../datos/almacen.dart';
import '../datos/horario.dart';
import '../datos/valores.dart';
import '../analisis/escenarios.dart' show resumenDeEscenarios;
import '../simulador/modelos.dart';
import '../simulador/motor.dart' show Motor;
import 'comun.dart';
import 'detalle.dart';
import 'escenarios.dart';
import 'foco.dart';
import 'reales.dart';

class PantallaHoy extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  final bool ocupado;
  final bool bateriaLibre;
  final String progreso;
  final Future<void> Function() alActualizar;
  final Future<void> Function() alPedirBateria;
  final Future<void> Function() alAbrirAjustes;
  final VoidCallback alConfigurar;

  /// Para apuntar lo que el usuario compra y vende de verdad (sin él, la pantalla solo
  /// enseña) y para recargar la cartera después.
  final Motor? motor;
  final VoidCallback? alCambiar;

  const PantallaHoy({
    super.key,
    required this.cartera,
    required this.almacen,
    required this.ocupado,
    required this.progreso,
    required this.bateriaLibre,
    required this.alActualizar,
    required this.alPedirBateria,
    required this.alAbrirAjustes,
    required this.alConfigurar,
    this.motor,
    this.alCambiar,
  });

  @override
  Widget build(BuildContext context) {
    final c = cartera;
    return RefreshIndicator(
      onRefresh: alActualizar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _cabecera(context),
          _estado(context),
          EntradasRecientes(cartera: c, almacen: almacen),
          SeccionReales(cartera: c, almacen: almacen, motor: motor, alCambiar: alCambiar),
          _actividad(context),
          if (!bateriaLibre) _avisoBateria(context),
          if (bateriaLibre && _fondoParado) _avisoFondoParado(context),
          ResumenFoco(almacen: almacen, cartera: c),
          const Seccion('Órdenes de compra pendientes'),
          if (c.ordenes.isEmpty)
            const Vacio('No hay órdenes de compra. Tras el cierre de cada bolsa analizo el mercado y '
                'fijo los precios de compra para la sesión siguiente.'),
          for (final o in c.ordenes) _TarjetaOrden(o, c, almacen, motor, alCambiar),
          Seccion('Operaciones abiertas (${c.posiciones.length}/'
              '${c.posiciones.length > c.maxOperaciones ? c.posiciones.length : c.maxOperaciones})'),
          if (c.posiciones.isEmpty) const Vacio('Ninguna operación abierta.'),
          for (final p in c.posiciones) _TarjetaPosicion(p, almacen, c, motor, alCambiar),
          const Seccion('Avisos'),
          if (c.avisos.isEmpty) const Vacio('Todavía no hay avisos.'),
          for (final a in c.avisos.take(40)) _FilaAviso(a),
        ],
      ),
    );
  }

  Widget _cabecera(BuildContext context) {
    final c = cartera;
    final mes = c.rentabilidadMesPct;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF1B3A2F), Color(0xFF12201B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Cartera simulada', style: TextStyle(color: gris, fontSize: 13)),
        const SizedBox(height: 4),
        Text(euros(c.valorTotal),
            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
        Text('${signo(c.rentabilidadTotalPct)}${pct(c.rentabilidadTotalPct)} sobre ${euros(c.capitalInicial)} iniciales',
            style: TextStyle(color: colorDe(c.rentabilidadTotalPct))),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Dato('Este mes', '${signo(mes)}${pct(mes)}', color: colorDe(mes))),
          Expanded(child: Dato('Liquidez', euros(c.caja))),
          Expanded(child: Dato('Invertido ahora', euros(c.invertido))),
        ]),
        const SizedBox(height: 8),
        Text(sinPartir(fraseDeLoInvertido(c)),
            style: TextStyle(
                fontSize: 13, color: c.posiciones.isEmpty ? gris : colorDe(c.resultadoAbierto))),
        const SizedBox(height: 12),
        Text('Objetivo del mes: +10 %', style: const TextStyle(fontSize: 11, color: gris)),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (mes / 10).clamp(0.0, 1.0).toDouble(),
            minHeight: 6,
            backgroundColor: Colors.white10,
            color: mes >= 10 ? verde : ambar,
          ),
        ),
      ]),
    );
  }

  Widget _avisoBateria(BuildContext context) => Card(
        color: const Color(0xFF3A2E12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.battery_alert, color: ambar),
              SizedBox(width: 8),
              Expanded(
                child: Text('Permite que trabaje en segundo plano',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 6),
            const Text(
                'Android puede frenar el análisis automático para ahorrar batería. '
                'Si lo permites, vigilará stops, objetivos y noticias aunque la app esté cerrada.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: alPedirBateria, child: const Text('Permitir')),
            ),
          ]),
        ),
      );

  String _hora(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _cuando(DateTime d) {
    final hoy = DateTime.now();
    if (d.year == hoy.year && d.month == hoy.month && d.day == hoy.day) return 'hoy a las ${_hora(d)}';
    return 'el ${fmtFecha(d)} a las ${_hora(d)}';
  }

  Widget _estado(BuildContext context) {
    final ult = cartera.ultimaActualizacion;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(children: [
        if (ocupado) ...[
          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Text(progreso, style: const TextStyle(color: gris, fontSize: 12))),
        ] else
          Expanded(
            child: Text(
              ult == null ? 'Sin datos todavía' : 'Último análisis: ${_cuando(ult)}',
              style: const TextStyle(color: gris, fontSize: 12),
            ),
          ),
        IconButton(
          onPressed: ocupado ? null : alConfigurar,
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Configuración',
        ),
        IconButton(
          onPressed: ocupado ? null : alActualizar,
          icon: const Icon(Icons.refresh),
          tooltip: 'Actualizar',
        ),
      ]),
    );
  }

  DateTime? _fecha(num? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms.toInt());

  /// Último análisis hecho con la app cerrada.
  DateTime? get _ultimoFondo => _fecha(almacen.leerJson('fondo')?['ultima'] as num?);

  /// ¿Android no está dejando trabajar a la app con la app cerrada? Se mira
  /// solo en horario de bolsa y cuando la app lleva al menos un día en uso.
  bool get _fondoParado {
    final ahora = DateTime.now();
    final m = horaMadrid(ahora);
    final minutos = m.hour * 60 + m.minute;
    if (m.weekday > 5 || minutos < 9 * 60 + 30 || minutos > 23 * 60) return false;
    if (cartera.evolucion.isEmpty) return false;
    final primerDia = _fecha(cartera.evolucion.first['f'] as num?);
    if (primerDia == null || ahora.difference(primerDia).inHours < 30) return false;
    final ult = _ultimoFondo;
    return ult == null || ahora.difference(ult).inMinutes > 120;
  }

  /// ¿Está hecho el plan de compras con el último cierre de cada bolsa?
  bool get _planAlDia {
    final ahora = DateTime.now();
    for (final m in Mercado.values) {
      final ult = m == Mercado.espana ? cartera.ultimaSenal : cartera.ultimaSenalEeuu;
      if (ult == null || ult.isBefore(ultimaSesionEsperada(m, ahora))) return false;
    }
    return true;
  }

  String _textoPlan() {
    final ahora = DateTime.now();
    String de(Mercado m) {
      final ult = m == Mercado.espana ? cartera.ultimaSenal : cartera.ultimaSenalEeuu;
      final nombre = m == Mercado.espana ? 'Bolsa española' : 'Nasdaq';
      if (ult == null) return '$nombre: todavía sin analizar';
      final falta = ult.isBefore(ultimaSesionEsperada(m, ahora));
      return '$nombre: hecho con el cierre del ${fmtFecha(ult)}'
          '${falta ? ' (falta el de la última sesión: lo analizo en cuanto tenga los datos)' : ''}';
    }

    return '${de(Mercado.espana)} · ${de(Mercado.eeuu)}. Tras cada cierre (17:45 y 22:15, hora '
        'española) analizo la bolsa entera y pongo las órdenes para la sesión siguiente.';
  }

  /// Qué está haciendo la app: análisis, escáner y aprendizaje.
  Widget _actividad(BuildContext context) {
    final estado = almacen.leerJson('estado');
    final fondo = almacen.leerJson('fondo');
    final escEs = _fecha(estado?['escaneo_espana'] as num?);
    final escUs = _fecha(estado?['escaneo_eeuu'] as num?);
    final ultFondo = _fecha(fondo?['ultima'] as num?);
    final m = horaMadrid(DateTime.now());
    final hoy = '${m.year}-${m.month}-${m.day}';
    final vecesHoy = fondo?['dia'] == hoy ? ((fondo?['hoy'] as num?) ?? 0).toInt() : 0;
    final ultimoDiario = cartera.diario.isEmpty ? null : cartera.diario.first;
    final entreno = cartera.ultimoEntrenamiento;

    Widget fila(IconData icono, String titulo, String texto, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icono, size: 16, color: color ?? gris),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: const TextStyle(fontSize: 11, color: gris)),
                Text(texto, style: const TextStyle(fontSize: 13)),
              ]),
            ),
          ]),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.circle, size: 10, color: ocupado ? ambar : verde),
            const SizedBox(width: 8),
            Text(ocupado ? 'Analizando ahora' : 'Actividad del simulador',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 6),
          fila(
              Icons.radar,
              'Escáner del mercado (velas, patrones y subidas fuertes)',
              escEs == null && escUs == null
                  ? 'Todavía no ha escaneado. Lo hace al actualizar y con la bolsa abierta.'
                  : [
                      if (escEs != null) 'Bolsa española: ${_cuando(escEs)}',
                      if (escUs != null) 'Nasdaq: ${_cuando(escUs)}',
                    ].join(' · ')),
          fila(Icons.event_available, 'Plan de compras', _textoPlan(),
              color: _planAlDia ? null : ambar),
          fila(
              Icons.psychology,
              'Aprendizaje',
              ultimoDiario == null
                  ? 'Todavía no ha aprendido nada: lo hará tras el primer análisis.'
                  : '${ultimoDiario['t']} (${_cuando(_fecha(ultimoDiario['f'] as num?)!)})'
                      '${entreno == null ? '' : '. Último repaso del histórico: ${_cuando(entreno)}'}',
              color: verde),
          fila(
              Icons.nightlight_round,
              'Con la app cerrada',
              ultFondo == null
                  ? 'Todavía no ha hecho ningún análisis con la app cerrada.'
                  : 'Último análisis: ${_cuando(ultFondo)}. Hoy lleva $vecesHoy.',
              color: _fondoParado ? rojo : null),
          const SizedBox(height: 2),
          const Text(
              'Con la app abierta analiza cada 5 minutos; cerrada, cada 20 minutos más o menos '
              '(Android no permite más frecuencia).',
              style: TextStyle(fontSize: 11, color: gris)),
        ]),
      ),
    );
  }

  Widget _avisoFondoParado(BuildContext context) {
    final ult = _ultimoFondo;
    return Card(
      color: const Color(0xFF3A1E1E),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.warning_amber, color: rojo),
            SizedBox(width: 8),
            Expanded(
              child: Text('Android está durmiendo la app cuando la cierras',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
              '${ult == null ? 'Todavía no ha podido analizar con la app cerrada' : 'El último análisis con la app cerrada fue ${_cuando(ult)}'}. '
              'En muchos móviles (sobre todo Samsung) hay que quitarle el límite de batería a mano:\n'
              '1. Pulsa «Abrir ajustes de la app».\n'
              '2. Entra en «Batería».\n'
              '3. Elige «No restringido».\n'
              'Y en Ajustes > Batería > Límites de uso en segundo plano, comprueba que '
              'Simulador IBEX no está entre las aplicaciones en suspensión.',
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
                onPressed: alAbrirAjustes, child: const Text('Abrir ajustes de la app')),
          ),
        ]),
      ),
    );
  }
}

class _TarjetaOrden extends StatelessWidget {
  final Orden o;
  final Cartera c;
  final Almacen al;
  final Motor? motor;
  final VoidCallback? alCambiar;
  const _TarjetaOrden(this.o, this.c, this.al, this.motor, this.alCambiar);

  @override
  Widget build(BuildContext context) {
    final plan = o.planPrevisto;
    final mon = monedaDe(o.simbolo);
    final usd = esEeuu(o.simbolo);
    final cambio = usd && c.cambioUsd > 0 ? c.cambioUsd : 1.0;
    final acciones = (c.importePorOperacion * cambio / plan.entrada).floor();
    final mercado = mercadoDeSimbolo(o.simbolo);
    final ahora = DateTime.now();
    // La sesión en la que vale la orden: la primera con datos desde la fecha prevista
    // o, si aún no ha empezado, la próxima que abra. Y si se puso con ella ya empezada.
    var sesion = sesionVigente(mercado, o.validaDesde, ahora);
    var terminada = false;
    final serie = al.leerReciente(o.simbolo);
    if (serie != null) {
      for (final v in serie.velas) {
        if (!v.fecha.isBefore(o.validaDesde)) {
          sesion = v.fecha;
          terminada = velaCompletaEn(mercado, v.fecha, ahora);
          break;
        }
      }
    }
    final cuando = nombreSesion(mercado, sesion, ahora);
    final creada = o.creada;
    final tardia = creada != null && puestaConLaSesionEmpezada(mercado, creada, sesion);
    final horaPuesta = creada == null
        ? ''
        : '${horaMadrid(creada).hour}:${horaMadrid(creada).minute.toString().padLeft(2, '0')}';
    final referencia = 'cerró a ${fmtPrecio(o.precioReferencia, mon)} el '
        '${fmtFecha(o.fechaSenal)}, −${pct(o.retrocesoPct)}';
    final String explicacion;
    if (terminada) {
      explicacion = 'La sesión del ${fmtFecha(sesion)} ya ha terminado: en el próximo análisis '
          'compruebo si el precio llegó a ${fmtPrecio(plan.entrada, mon)} y, si no, la orden '
          'caduca ($referencia).';
    } else if (tardia) {
      explicacion = 'Orden limitada para $cuando, puesta a las $horaPuesta con la sesión ya '
          'empezada: solo compro si el precio baja a ${fmtPrecio(plan.entrada, mon)} a partir '
          'de ese momento ($referencia). Si no llega, caduca al cierre.';
    } else {
      explicacion = 'Orden limitada para $cuando: solo compro si el precio baja a '
          '${fmtPrecio(plan.entrada, mon)} ($referencia). Si no llega, la orden caduca al '
          'cierre de esa sesión.';
    }
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => abrirDetalle(context, al, o.simbolo, cartera: c),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.shopping_cart_outlined, color: verde, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Orden de compra: ${o.empresa}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              Text(o.puntuacion.toStringAsFixed(1),
                  style: const TextStyle(color: verde, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            Text(
                '$acciones acciones · ${euros(acciones * plan.entrada / cambio)} · '
                '${nombreMercado(mercado)}'
                '${terminada ? '' : (tardia ? ', sesión en marcha' : ', abre a las ${aperturaEnEspana(mercado, ahora)}')}',
                style: const TextStyle(color: gris)),
            const SizedBox(height: 4),
            Text(explicacion, style: const TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Dato('Precio de compra', fmtPrecio(plan.entrada, mon))),
              Expanded(
                  child: Dato('Stop loss', '${fmtPrecio(plan.stop, mon)}\n−${pct(plan.riesgoPct)}',
                      color: rojo)),
              Expanded(
                  child: Dato('Objetivo', '${fmtPrecio(plan.objetivo, mon)}\n+${pct(plan.beneficioPct)}',
                      color: verde)),
            ]),
            const SizedBox(height: 8),
            for (final m in o.motivos)
              Text(m, style: const TextStyle(fontSize: 12, color: gris)),
            if (o.escenarios.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Repaso de escenarios. ${resumenDeEscenarios(o.escenarios)}',
                  style: const TextStyle(fontSize: 12, color: gris)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    style: TextButton.styleFrom(
                        padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                    onPressed: () => mostrarEscenarios(context,
                        empresa: o.empresa,
                        simbolo: o.simbolo,
                        lista: o.escenarios,
                        stopPct: plan.riesgoPct),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('Ver el repaso entero')),
              ),
            ],
            if (motor != null) ...[
              const SizedBox(height: 6),
              BotonesDeOrden(
                  o: o, cartera: c, motor: motor!, acciones: acciones, alCambiar: alCambiar),
            ],
          ]),
        ),
      ),
    );
  }
}

class _TarjetaPosicion extends StatelessWidget {
  final Posicion p;
  final Almacen al;
  final Cartera c;
  final Motor? motor;
  final VoidCallback? alCambiar;
  const _TarjetaPosicion(this.p, this.al, this.c, this.motor, this.alCambiar);

  @override
  Widget build(BuildContext context) {
    final mon = monedaDe(p.simbolo);
    final rango = p.objetivo - p.stop;
    final avance = rango > 0 ? ((p.ultimoPrecio - p.stop) / rango).clamp(0.0, 1.0).toDouble() : 0.0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => abrirDetalle(context, al, p.simbolo, posicion: p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(p.empresa,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
              if (p.recienteEn(DateTime.now()))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                      color: verde.withOpacity(0.18), borderRadius: BorderRadius.circular(10)),
                  child: const Text('Nueva',
                      style: TextStyle(color: verde, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
            ]),
            Text(
                '${p.acciones} acciones · desde ${fmtFecha(p.fechaEntrada)}'
                '${p.origen == 'escape' ? ' (comprada al momento)' : (p.intradia ? ' (a mitad de sesión)' : '')} · '
                '${p.pasadaDePlazo ? 'sesión ${p.sesiones}: plazo de ${p.plazo} cumplido, sigue porque va ganando' : 'sesión ${p.sesiones}/${p.plazo}'}',
                style: const TextStyle(color: gris, fontSize: 12)),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Dato('Invertido', euros(p.coste))),
              Expanded(child: Dato('Vale ahora', euros(p.valorActual))),
              Expanded(
                  child: Dato('Resultado',
                      '${signo(p.resultadoEur)}${euros(p.resultadoEur)}\n${signo(p.resultadoPct)}${pct(p.resultadoPct)}',
                      color: colorDe(p.resultadoEur))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Dato('Entrada', fmtPrecio(p.entrada, mon))),
              Expanded(child: Dato('Ahora', fmtPrecio(p.ultimoPrecio, mon), color: colorDe(p.ultimoPrecio - p.entrada))),
              Expanded(
                  child: Dato(p.stopSubido ? 'Stop subido' : 'Stop', fmtPrecio(p.stop, mon),
                      color: p.stopSubido ? ambar : rojo)),
              Expanded(
                  child: Dato(p.objetivoSubido ? 'Objetivo subido' : 'Objetivo',
                      fmtPrecio(p.objetivo, mon),
                      color: verde)),
            ]),
            if (p.enVenta) ...[
              const SizedBox(height: 6),
              Text(
                  'Orden de venta puesta: ha perdido fuerza y se vende en la próxima apertura'
                  '${p.cambioPor == null ? '' : ', para comprar ${p.cambioPor}'}.',
                  style: const TextStyle(color: ambar, fontSize: 12)),
            ],
            if (p.objetivoSubido) ...[
              const SizedBox(height: 6),
              Text(
                  'Objetivo inicial ${fmtPrecio(p.objetivoInicial, mon)}; ahora '
                  '${fmtPrecio(p.objetivo, mon)}: lo subo mientras el valor sigue con buen ritmo.',
                  style: const TextStyle(color: gris, fontSize: 12)),
            ],
            if (p.stopSubido) ...[
              const SizedBox(height: 6),
              Text(
                  'Stop inicial ${fmtPrecio(p.stopInicial, mon)}; ahora ${fmtPrecio(p.stop, mon)} '
                  '(subido ${p.cambiosStop.length <= 1 ? 'una vez' : '${p.cambiosStop.length} veces'}). '
                  'Si se da la vuelta y vendo ahí: '
                  '${signo(p.resultadoPctSiVendeA(p.stop))}${pct(p.resultadoPctSiVendeA(p.stop))}.',
                  style: const TextStyle(color: gris, fontSize: 12)),
            ],
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: avance,
                minHeight: 6,
                backgroundColor: rojo.withOpacity(0.25),
                color: verde,
              ),
            ),
            const SizedBox(height: 4),
            const Row(children: [
              Text('stop', style: TextStyle(fontSize: 10, color: gris)),
              Spacer(),
              Text('objetivo', style: TextStyle(fontSize: 10, color: gris)),
            ]),
            if (motor != null) ...[
              const SizedBox(height: 4),
              BotonLaHeComprado(p: p, cartera: c, motor: motor!, alCambiar: alCambiar),
            ],
          ]),
        ),
      ),
    );
  }
}

class _FilaAviso extends StatelessWidget {
  final Aviso a;
  const _FilaAviso(this.a);

  @override
  Widget build(BuildContext context) {
    final (IconData icono, Color color) = switch (a.tipo) {
      'plan' => (Icons.event_note, ambar),
      'compra' => (Icons.shopping_cart, verde),
      'escaneo' => (Icons.radar, ambar),
      'foco' => (Icons.center_focus_strong, ambar),
      'radar' => (Icons.track_changes, ambar),
      'aprendizaje' => (Icons.psychology, verde),
      'venta' => (Icons.trending_up, verde),
      'stop' => (Icons.trending_down, rojo),
      'subestop' => (Icons.shield_outlined, ambar),
      'escapadas' => (Icons.call_missed_outgoing, ambar),
      'podcasts' => (Icons.podcasts, gris),
      _ => (Icons.info_outline, gris),
    };
    return ExpansionTile(
      leading: Icon(icono, color: color),
      title: Text(a.titulo, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
          '${fmtFecha(a.fecha)} ${a.fecha.hour.toString().padLeft(2, '0')}:${a.fecha.minute.toString().padLeft(2, '0')}',
          style: const TextStyle(fontSize: 11, color: gris)),
      childrenPadding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(a.texto, style: const TextStyle(fontSize: 13))],
    );
  }
}

/// Lo invertido en ese momento, en una frase: en cuántos valores, lo que vale y el
/// resultado de lo abierto.
String fraseDeLoInvertido(Cartera c) {
  final n = c.posiciones.length;
  if (n == 0) return 'Ahora mismo no hay nada invertido.';
  final res = c.resultadoAbierto;
  final pctAbierto = c.invertido > 0 ? res / c.invertido * 100 : 0.0;
  return '${n == 1 ? 'Tengo 1 valor comprado, sin vender. Si lo vendiera' : 'Tengo $n valores comprados, sin vender. Si los vendiera'} '
      'ahora: ${signo(res)}${euros(res)} '
      '(${signo(pctAbierto)}${pct(pctAbierto)}), comisiones incluidas.';
}

/// Cuándo se apuntó una entrada: «hoy a las 10:32», «ayer a las 16:05» o el día.
String cuandoEntro(Posicion p, DateTime ahora) {
  final r = p.registrada;
  if (r == null) return 'el ${fmtFecha(p.fechaEntrada)}';
  final hora = '${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
  final dias = DateTime(ahora.year, ahora.month, ahora.day)
      .difference(DateTime(r.year, r.month, r.day))
      .inDays;
  if (dias == 0) return 'hoy a las $hora';
  if (dias == 1) return 'ayer a las $hora';
  return 'el ${fmtFecha(r)} a las $hora';
}

/// Lo primero de la pestaña Hoy cuando el simulador acaba de comprar: en qué ha entrado,
/// cuánto ha invertido en cada valor y cómo va.
class EntradasRecientes extends StatelessWidget {
  final Cartera cartera;
  final Almacen almacen;
  const EntradasRecientes({super.key, required this.cartera, required this.almacen});

  @override
  Widget build(BuildContext context) {
    final ahora = DateTime.now();
    final nuevas = [
      for (final p in cartera.posiciones)
        if (p.recienteEn(ahora)) p
    ];
    if (nuevas.isEmpty) return const SizedBox.shrink();
    return Card(
      color: const Color(0xFF16302A),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12), side: BorderSide(color: verde.withOpacity(0.5))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.login, color: verde, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  nuevas.length == 1
                      ? 'He entrado en ${nuevas.single.empresa}'
                      : 'He entrado en ${nuevas.length} valores',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 4),
          for (final p in nuevas)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => abrirDetalle(context, almacen, p.simbolo, cartera: cartera, posicion: p),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (nuevas.length > 1)
                    Text(p.empresa, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                      '${cuandoEntro(p, ahora)} · ${p.acciones} acciones a '
                      '${fmtPrecio(p.entrada, monedaDe(p.simbolo))}',
                      style: const TextStyle(color: gris, fontSize: 12)),
                  const SizedBox(height: 2),
                  Text.rich(TextSpan(style: const TextStyle(fontSize: 13), children: [
                    TextSpan(text: 'Invertido ${euros(p.coste)} · resultado ahora '),
                    TextSpan(
                        text: '${signo(p.resultadoEur)}${euros(p.resultadoEur)} '
                            '(${signo(p.resultadoPct)}${pct(p.resultadoPct)})',
                        style: TextStyle(
                            color: colorDe(p.resultadoEur), fontWeight: FontWeight.w600)),
                  ])),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
                'Con ${nuevas.length == 1 ? 'esta entrada' : 'estas entradas'} hay '
                '${euros(cartera.invertido)} invertidos en '
                '${cartera.posiciones.length == 1 ? '1 valor' : '${cartera.posiciones.length} valores'} '
                'y ${euros(cartera.caja)} libres. Una compra empieza unos euros en negativo: son '
                'las comisiones de comprar y de vender, ya descontadas.',
                style: const TextStyle(color: gris, fontSize: 12)),
          ),
        ]),
      ),
    );
  }
}
