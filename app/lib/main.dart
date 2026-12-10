import 'package:flutter/material.dart';

import 'datos/almacen.dart';
import 'servicios/notificaciones.dart';
import 'servicios/segundo_plano.dart';
import 'simulador/modelos.dart';
import 'simulador/motor.dart';
import 'ui/aprendizaje.dart';
import 'ui/historial.dart';
import 'ui/hoy.dart';
import 'ui/oportunidades.dart';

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

class _InicioState extends State<Inicio> {
  Almacen? _al;
  Motor? _motor;
  Cartera? _cartera;
  bool _ocupado = false;
  String _progreso = '';
  int _pestana = 0;

  @override
  void initState() {
    super.initState();
    _arrancar();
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
    final ult = _cartera?.ultimaActualizacion;
    if (ult == null || DateTime.now().difference(ult).inMinutes > 20) {
      await actualizar();
    }
  }

  Future<void> actualizar() async {
    final motor = _motor;
    if (motor == null || _ocupado) return;
    setState(() {
      _ocupado = true;
      _progreso = 'Preparando...';
    });
    try {
      final avisos = await motor.ciclo(progreso: (m) {
        if (mounted) setState(() => _progreso = m);
      });
      await notificar(avisos);
    } catch (e) {
      if (mounted) {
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
    if (_motor != null) setState(() => _cartera = _motor!.cargarCartera());
  }

  @override
  Widget build(BuildContext context) {
    final c = _cartera;
    final al = _al;
    if (c == null || al == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final pantallas = [
      PantallaHoy(cartera: c, almacen: al, ocupado: _ocupado, progreso: _progreso, alActualizar: actualizar),
      PantallaOportunidades(almacen: al, cartera: c),
      PantallaHistorial(cartera: c),
      PantallaAprendizaje(almacen: al, motor: _motor!, cartera: c, alCambiar: recargar),
    ];
    return Scaffold(
      body: SafeArea(child: pantallas[_pestana]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _pestana,
        onDestinationSelected: (i) => setState(() => _pestana = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Hoy'),
          NavigationDestination(icon: Icon(Icons.radar_outlined), selectedIcon: Icon(Icons.radar), label: 'Oportunidades'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Historial'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), selectedIcon: Icon(Icons.psychology), label: 'Aprendizaje'),
        ],
      ),
    );
  }
}
