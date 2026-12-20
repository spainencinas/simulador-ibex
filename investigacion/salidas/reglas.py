"""Réplica en Python de las funciones de estrategia.dart de la 0.7.8, para calcular lo que
tienen que dar las pruebas."""
import math

STOP_ANTES, STOP_RITMO, STOP_PASO, DESDE2, RITMO2 = 0.5, 0.5, 0.1, 4.0, 0.75
OBJ_MARGEN, OBJ_PASO, TOPE = 3.0, 0.5, 120

def redondear(x, usd=False):
    dec = 2 if usd else (4 if x < 1 else (3 if x < 10 else 2))
    f = 10.0 ** dec
    return math.floor(x * f + 0.5) / f      # round() de Dart: la mitad, hacia arriba

def nivel_de_stop(entrada, stop_ini, mejor, potencia, factor=1.0, distancia=1.0, ritmo=1.0,
                  paso=0.0, desde2=2.0, ritmo2=None):
    riesgo = entrada - stop_ini
    if riesgo <= 0: return stop_ini
    g = (mejor - entrada) / riesgo
    if g >= 1 - 1e-9:
        uno = ritmo2 is None or g <= desde2
        t1 = g if uno else desde2
        t2 = 0.0 if uno else g - desde2
        nivel = entrada + (1 - distancia + ritmo * (t1 - 1) + (ritmo2 or 0) * t2) * riesgo
    elif g <= 0 or potencia <= 0:
        return stop_ini
    else:
        nivel = stop_ini + factor * (2 - distancia) * (g ** potencia) * riesgo
    if paso > 0:
        esc = paso * riesgo
        nivel = stop_ini + math.floor((nivel - stop_ini) / esc + 1e-9) * esc
    return nivel

def stop_de_seguimiento(entrada, stop_ini, stop, cierre, usd=False):
    if entrada - stop_ini <= 0: return stop
    n = redondear(nivel_de_stop(entrada, stop_ini, cierre, 1.0, STOP_ANTES, 1.0, STOP_RITMO,
                                STOP_PASO, DESDE2, RITMO2), usd)
    return n if n > stop else stop

def nivel_de_objetivo(entrada, stop_ini, cierre, margen=OBJ_MARGEN, paso=OBJ_PASO):
    riesgo = entrada - stop_ini
    nivel = cierre + margen * riesgo
    if paso > 0 and riesgo > 0:
        esc = paso * riesgo
        nivel = entrada + math.floor((nivel - entrada) / esc + 1e-9) * esc
    return nivel

def revisar(entrada, stop_ini, stop, objetivo, cierre, sesiones, plazo, con_ritmo, movil=True, usd=False):
    if sesiones >= plazo and not (movil and cierre > entrada and sesiones < TOPE):
        return (True, stop, objetivo)
    obj = objetivo
    if movil and con_ritmo and entrada > stop_ini:
        o = redondear(nivel_de_objetivo(entrada, stop_ini, cierre), usd)
        if o > obj: obj = o
    return (False, stop_de_seguimiento(entrada, stop_ini, stop, cierre, usd), obj)

if __name__ == '__main__':
    for c in (10.30, 10.60, 10.90, 11.19, 11.20, 11.26, 11.50, 12.10, 13.00):
        print('stop con cierre', c, '->', stop_de_seguimiento(10.0, 9.7, 9.7, c))
    for c in (10.20, 10.31, 10.45, 10.47, 10.62, 10.75, 11.00, 12.00):
        print('objetivo con cierre', c, '->', repr(nivel_de_objetivo(10.0, 9.7, c)), redondear(nivel_de_objetivo(10.0, 9.7, c)))
    print(revisar(10.0, 9.7, 9.7, 11.2, 10.45, 2, 40, True))
    print(revisar(10.0, 9.7, 9.7, 11.2, 10.45, 2, 40, False))
    print(revisar(10.0, 9.7, 10.06, 11.35, 10.62, 4, 40, True))
    print(revisar(10.0, 9.7, 9.7, 11.2, 10.02, 40, 40, True))
    print(revisar(10.0, 9.7, 9.7, 11.2, 9.98, 41, 40, True))
    print(revisar(10.0, 9.7, 9.7, 11.2, 10.02, 40, 40, True, movil=False))
    print(revisar(10.0, 9.7, 10.2, 12.0, 10.9, 120, 40, True))
    # en dólares
    print('usd', stop_de_seguimiento(100.004, 95.004, 95.004, 130.0, True), redondear(nivel_de_objetivo(100.004, 95.004, 112.0), True))
