import 'dart:async';

import 'package:flutter/material.dart';

import 'datos/almacen.dart';
import 'servicios/actualizaciones.dart';
import 'servicios/bateria.dart';
import 'servicios/notificaciones.dart';
import 'servicios/segundo_plano.dart';
import 'simulador/modelos.dart';
import 'simulador/motor.dart';
import 'ui/actualizar.dart';
import 'ui/aprendizaje.dart';
import 'ui/configuracion.dart';
import 'ui/historial.dart';
import 'ui/hoy.dart';
import 'ui/foco.dart';
import 'ui/simulaciones.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await iniciarNotificaciones();
    await programarSegundoPlano();
  } catch (_) {}
  runApp(const AppSimulador());
}

class AppSimulador extends StatelessWidget {
  const AppSimulador({super.key});

  @override
  Widget build(BuildContext context) {
    final esquema = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1B8A5A),
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'Simulador IBEX',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: esquema,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0E1412),
        cardTheme: const CardTheme(
          color: Color(0xFF17201D),
          elevation: 0,
          margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
      ),
      home: const Inicio(),
    );
  }
}

class Inicio extends StatefulWidget {
  const Inicio({super.key});

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> with WidgetsBindingObserver {
  Almacen? _al;
  Motor? _motor;
  Cartera? _cartera;
  bool _ocupado = false;
  bool _bateriaLibre = true;
  String _progreso = '';
  int _pestana = 0;
  DateTime? _ultimaComprobacion;
  Timer? _reloj;
  bool _enPrimerPlano = true;
  bool _arrancado = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _arrancar();
    // Con la app abierta, vuelve a analizar cada 5 minutos sin pulsar nada
    _reloj = Timer.periodic(const Duration(minutes: 5), (_) => _analizarSiToca());
  }

  @override
  void dispose() {
    _reloj?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver a la app se recarga lo que haya hecho el análisis en segundo
  /// plano y, si hace un rato del último análisis, se lanza otro.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _enPrimerPlano = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      recargar();
      _comprobarBateria();
      _comprobarActualizacion();
      _analizarSiToca();
    }
  }

  void _analizarSiToca() {
    if (!_arrancado || !_enPrimerPlano || _ocupado || !mounted) return;
    final motor = _motor;
    if (motor == null || motor.al.ocupado) return;
    final ult = motor.cargarCartera().ultimaActualizacion;
    if (ult != null && DateTime.now().difference(ult).inMinutes < 4) {
      recargar();
      return;
    }
    actualizar(manual: false, silencioso: true);
  }

  /// Al abrir la app (y al volver a ella, como mucho cada 6 horas) mira si hay
  /// una versión nueva y, si la hay, pregunta si se quiere instalar.
  Future<void> _comprobarActualizacion() async {
    final ult = _ultimaComprobacion;
    if (ult != null && DateTime.now().difference(ult).inHours < 6) return;
    _ultimaComprobacion = DateTime.now();
    final r = await buscarActualizacion();
    final nueva = r.nueva;
    if (nueva != null && mounted) await ofrecerActualizacion(context, nueva);
  }

  Future<void> _comprobarBateria() async {
    final libre = await sinRestriccionesBateria();
    if (mounted) setState(() => _bateriaLibre = libre);
  }

  Future<void> _arrancar() async {
    final al = await Almacen.abrir();
    final motor = Motor(al);
    setState(() {
      _al = al;
      _motor = motor;
      _cartera = motor.cargarCartera();
    });
    try {
      await pedirPermisoNotificaciones();
    } catch (_) {}
    await _comprobarBateria();
    if (_cartera?.ultimaActualizacion != null) _comprobarActualizacion();

    final ult = _cartera?.ultimaActualizacion;
    if (ult == null) {
      if (!mounted) return;
      final eleccion = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Primera descarga'),
          content: const Text(
              'Voy a descargar el histórico de unas 160 empresas: todo el mercado continuo '
              'español y las 40 mayores del Nasdaq (unos 30 años de cotizaciones, alrededor '
              'de 80 MB). Tarda unos minutos: mejor con WiFi. Después solo se descargan los '
              'datos nuevos de cada día.\n\n'
              'La cartera simulada empieza con 100.000 €. Puedes poner tu propia cifra.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'capital'),
                child: const Text('Poner mi capital')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, 'empezar'), child: const Text('Empezar')),
          ],
        ),
      );
      if (eleccion == 'capital' && mounted) {
        await Navigator.of(context).push(MaterialPageRoute<bool>(
            builder: (_) => PantallaConfiguracion(motor: motor)));
        recargar();
      }
      await actualizar();
    } else if (DateTime.now().difference(ult).inMinutes >= 4 && !al.ocupado) {
      await actualizar(manual: false, silencioso: true);
    }
    _arrancado = true;
  }

  /// Un análisis completo. [manual] = lo ha pedido el usuario (descarga todo).
  /// [silencioso] = automático: no muestra mensajes de error.
  Future<void> actualizar({bool manual = true, bool silencioso = false}) async {
    final motor = _motor;
    if (motor == null || _ocupado) return;
    if (motor.al.ocupado) {
      if (!silencioso && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('El análisis en segundo plano está trabajando. Prueba en un momento.')));
      }
      return;
    }
    setState(() {
      _ocupado = true;
      _progreso = 'Preparando...';
    });
    void progreso(String m) {
      if (mounted) setState(() => _progreso = m);
    }

    try {
      final avisos = await motor.ciclo(manual: manual, progreso: progreso);
      await notificar(avisos);
      // Aprendizaje automático: si lleva más de 12 horas sin repasar el
      // histórico, lo hace ahora y aplica lo aprendido.
      if (motor.entrenamientoPendiente(DateTime.now(), alAbrir: true)) {
        final aviso = await motor.entrenarAutomatico(progreso: progreso);
        if (aviso != null) await notificar([aviso]);
      }
      // El radar se entrena la primera vez (y luego una vez por semana)
      await motor.entrenarRadarSiToca(progreso: progreso);
    } catch (e) {
      if (mounted && !silencioso) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No se pudo actualizar: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _cartera = motor.cargarCartera();
          _ocupado = false;
          _progreso = '';
        });
      }
    }
  }

  void recargar() {
    if (_motor != null && mounted) setState(() => _cartera = _motor!.cargarCartera());
  }

  @override
  Widget build(BuildContext context) {
    final c = _cartera;
    final al = _al;
    if (c == null || al == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pantallas = [
      PantallaHoy(
        cartera: c,
        almacen: al,
        ocupado: _ocupado,
        progreso: _progreso,
        bateriaLibre: _bateriaLibre,
        alActualizar: () => actualizar(),
        alPedirBateria: () async {
          await pedirSinRestriccionesBateria();
        },
        alAbrirAjustes: () async {
          await abrirAjustesApp();
        },
        alConfigurar: () async {
          await Navigator.of(context).push(MaterialPageRoute<bool>(
              builder: (_) => PantallaConfiguracion(motor: _motor!)));
          recargar();
        },
        motor: _motor,
        alCambiar: recargar,
      ),
      PantallaFoco(almacen: al, cartera: c),
      PantallaSimulaciones(cartera: c, almacen: al),
      PantallaHistorial(cartera: c, almacen: al),
      PantallaAprendizaje(almacen: al, motor: _motor!, cartera: c, alCambiar: recargar),
    ];
    return Scaffold(
      body: SafeArea(child: pantallas[_pestana]),
      // Nombres cortos y letra de tamaño fijo, para que las cinco pestañas
      // quepan en una línea aunque el móvil tenga la letra grande.
      bottomNavigationBar: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: NavigationBarTheme(
          data: const NavigationBarThemeData(
            height: 68,
            labelTextStyle: WidgetStatePropertyAll(
                TextStyle(fontSize: 12, fontWeight: FontWeight.w500, overflow: TextOverflow.ellipsis)),
          ),
          child: NavigationBar(
            selectedIndex: _pestana,
            onDestinationSelected: (i) {
              recargar();
              setState(() => _pestana = i);
            },
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.today_outlined),
                  selectedIcon: Icon(Icons.today),
                  label: 'Hoy',
                  tooltip: 'Hoy: órdenes, operaciones y avisos'),
              NavigationDestination(
                  icon: Icon(Icons.center_focus_weak),
                  selectedIcon: Icon(Icons.center_focus_strong),
                  label: 'Foco',
                  tooltip: 'Noticias que pueden mover valores, radar, escáner y ranking'),
              NavigationDestination(
                  icon: Icon(Icons.science_outlined),
                  selectedIcon: Icon(Icons.science),
                  label: 'Simular',
                  tooltip: 'Simulaciones fuera de la cartera'),
              NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long),
                  label: 'Historial',
                  tooltip: 'Operaciones cerradas'),
              NavigationDestination(
                  icon: Icon(Icons.psychology_outlined),
                  selectedIcon: Icon(Icons.psychology),
                  label: 'Aprender',
                  tooltip: 'Aprendizaje y entrenamiento'),
            ],
          ),
        ),
      ),
    );
  }
}
