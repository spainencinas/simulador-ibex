// Simulación de salidas, señal a señal: réplica de `seguir` en medirSalidas (backtest.dart)
// con campos de más para probar ideas antes de llevarlas a la app.
#include <math.h>
#include <stddef.h>

enum { P_MODO, P_DIST, P_DESDE, P_POT, P_FACTOR, P_RITMO, P_PASO, P_DESDE2, P_RITMO2,
       P_CONOBJ, P_OBJR, P_PLAZO, P_FUERTE, P_PUNTOSMIN, P_MOVIL, P_MARGEN, P_PRORROGA,
       P_TOPE, P_FLOJO, P_FLOJODESDE, P_RITMOFUERTE, P_MAXDIAS, P_MOVILDESDE, P_OBJMAXR,
       P_FUERTE2, P_FUERTEPR, P_OBJPASO, P_SFMODO, P_SFDESDE, P_SFG, P_SFK, P_N };

static double nivel_de_stop(double entrada, double stopInicial, double mejorCierre,
                            double potencia, double factor, double distancia, double ritmo,
                            double paso, double desde2, double ritmo2) {
  double riesgo = entrada - stopInicial;
  if (riesgo <= 0) return stopInicial;
  double g = (mejorCierre - entrada) / riesgo;
  double nivel;
  if (g >= 1 - 1e-9) {
    int uno = (ritmo2 < 0 || g <= desde2);
    double tramo1 = uno ? g : desde2;
    double tramo2 = uno ? 0.0 : g - desde2;
    nivel = entrada + (1 - distancia + ritmo * (tramo1 - 1) + (ritmo2 < 0 ? 0.0 : ritmo2) * tramo2) * riesgo;
  } else if (g <= 0 || potencia <= 0) {
    return stopInicial;
  } else {
    nivel = stopInicial + factor * (2 - distancia) * pow(g, potencia) * riesgo;
  }
  if (paso > 0) {
    double escalon = paso * riesgo;
    nivel = stopInicial + floor((nivel - stopInicial) / escalon + 1e-9) * escalon;
  }
  return nivel;
}

// ¿Sigue fuerte al cierre de x?  criterio: 1 siempre, 2 ritmo (cierre > mm14 y mm14 sube en 5
// sesiones), 3 máximos (mejor cierre en las últimas `maxdias` sesiones), 4 puntos >= puntosMin,
// 5 = ritmo y máximos, 6 = cierre > mm14, 7 = mm14 sube
static int sigue_fuerte(int criterio, const double *c, const double *mm14, const double *puntos,
                        int x, int xMejor, double puntosMin, int maxdias, double stop,
                        double entrada, double riesgo) {
  switch (criterio) {
    case 8: return stop >= entrada - 1e-9;                 // operación protegida
    case 9: return c[x] >= entrada + puntosMin * riesgo;   // gana al cierre puntosMin × R
    case 10: return c[x] > entrada;                         // en ganancia al cierre
    case 1: return 1;
    case 2: return !isnan(mm14[x]) && !isnan(mm14[x - 5]) && c[x] > mm14[x] && mm14[x] > mm14[x - 5];
    case 3: return x - xMejor < maxdias;
    case 4: return !isnan(puntos[x]) && puntos[x] >= puntosMin;
    case 5: return !isnan(mm14[x]) && !isnan(mm14[x - 5]) && c[x] > mm14[x] && mm14[x] > mm14[x - 5]
                   && x - xMejor < maxdias;
    case 6: return !isnan(mm14[x]) && c[x] > mm14[x];
    case 7: return !isnan(mm14[x]) && !isnan(mm14[x - 5]) && mm14[x] > mm14[x - 5];
    default: return 0;
  }
}

// Devuelve el resultado neto en % (NaN si no hay salida o es sospechoso)
double seguir(const double *o, const double *h, const double *l, const double *c,
              const double *mm14, const double *puntos, int n, int i, double entrada,
              double stopInicial, double objetivoBase, const double *p, int *sesionesOut,
              int *tipoOut, int *xOut, double *stopFinal, double *objFinal) {
  int modo = (int)p[P_MODO];
  double distancia = p[P_DIST], desdeR = p[P_DESDE], potencia = p[P_POT], factor = p[P_FACTOR];
  double ritmo = p[P_RITMO], paso = p[P_PASO], desde2 = p[P_DESDE2], ritmo2 = p[P_RITMO2];
  int conObjetivo = (int)p[P_CONOBJ];
  double riesgo = entrada - stopInicial;
  double objetivo = p[P_OBJR] > 0 ? entrada + p[P_OBJR] * riesgo : objetivoBase;
  int plazo = (int)p[P_PLAZO];
  int fuerte = (int)p[P_FUERTE], fuerte2 = (int)p[P_FUERTE2], fuertePr = (int)p[P_FUERTEPR];
  double puntosMin = p[P_PUNTOSMIN];
  int movil = (int)p[P_MOVIL];
  double margenR = p[P_MARGEN];
  int prorroga = (int)p[P_PRORROGA], tope = (int)p[P_TOPE];
  double flojo = p[P_FLOJO], flojoDesde = p[P_FLOJODESDE];
  double ritmoFuerte = p[P_RITMOFUERTE];
  int maxdias = (int)p[P_MAXDIAS];
  double movilDesde = p[P_MOVILDESDE];   // el objetivo solo se mueve si ya gana esto (R)
  double objMaxR = p[P_OBJMAXR];         // tope del objetivo en R (<=0 = sin tope)

  double stop = stopInicial, mejorCierre = entrada;
  double extra = 0;                      // lo que ha subido de más el stop por ritmoFuerte
  int sesiones = 0, xMejor = i;
  for (int x = i; x < n; x++) {
    int nueva = (x == i);
    sesiones++;
    double salida = NAN;
    int tipo = 0;
    if (!nueva && o[x] <= stop) {
      salida = o[x];
    } else if (!nueva && conObjetivo && o[x] >= objetivo) {
      salida = o[x]; tipo = 1;
    } else if (l[x] <= stop) {
      salida = stop;
    } else if (!nueva && conObjetivo && h[x] >= objetivo) {
      salida = objetivo; tipo = 1;
    } else {
      double cierre = c[x];
      int xm = cierre > mejorCierre ? x : xMejor;
      int fuerteHoy = fuerte != 0 && sigue_fuerte(fuerte, c, mm14, puntos, x, xm, puntosMin, maxdias, stop, entrada, riesgo);
      if (fuerteHoy && fuerte2 != 0)
        fuerteHoy = sigue_fuerte(fuerte2, c, mm14, puntos, x, xm, puntosMin, maxdias, stop, entrada, riesgo);
      int sigue = fuerteHoy;
      if (fuertePr != 0)
        sigue = sigue_fuerte(fuertePr, c, mm14, puntos, x, xm, puntosMin, maxdias, stop, entrada, riesgo);
      int sfm = (int)p[P_SFMODO];
      int sinFuerza = 0;
      if (sfm && !nueva && sesiones >= (int)p[P_SFDESDE] && cierre < entrada + p[P_SFG] * riesgo) {
        int bajo14 = !isnan(mm14[x]) && !isnan(mm14[x - 5]) && cierre < mm14[x] && mm14[x] < mm14[x - 5];
        int parado = x - xm >= (int)p[P_SFK];
        sinFuerza = sfm == 1 ? 1 : sfm == 2 ? bajo14 : sfm == 3 ? parado : sfm == 4 ? (bajo14 && parado) : (bajo14 || parado);
      }
      if (sesiones >= plazo && !(prorroga && sigue && sesiones < tope)) {
        salida = cierre; tipo = 2;
      } else if (sinFuerza) {
        salida = cierre; tipo = 3;
      } else {
        if (movil && fuerteHoy && cierre >= entrada + movilDesde * riesgo) {
          double nuevoObjetivo = cierre + margenR * riesgo;
          if (objMaxR > 0 && nuevoObjetivo > entrada + objMaxR * riesgo)
            nuevoObjetivo = entrada + objMaxR * riesgo;
          if (p[P_OBJPASO] > 0) {   // el objetivo se mueve en escalones (se queda en el de abajo)
            double esc = p[P_OBJPASO] * riesgo;
            nuevoObjetivo = entrada + floor((nuevoObjetivo - entrada) / esc + 1e-9) * esc;
          }
          if (nuevoObjetivo > objetivo) objetivo = nuevoObjetivo;
        }
        double antes = mejorCierre;
        if (cierre > mejorCierre) { mejorCierre = cierre; xMejor = x; }
        double nuevo = stop;
        if (modo == 1) {
          if (mejorCierre - entrada >= desdeR * riesgo) nuevo = mejorCierre - distancia * riesgo;
        } else if (modo == 2) {
          nuevo = nivel_de_stop(entrada, stopInicial, mejorCierre, potencia, factor, distancia,
                                ritmo, paso, desde2, ritmo2);
          // Experimental: en las sesiones en que sigue fuerte y marca nuevo mejor cierre por
          // encima de 1R, el stop sube a ritmoFuerte en vez de a ritmo
          if (ritmoFuerte >= 0 && fuerteHoy && mejorCierre > antes && mejorCierre >= entrada + riesgo) {
            double base = antes > entrada + riesgo ? antes : entrada + riesgo;
            extra += (ritmoFuerte - ritmo) * (mejorCierre - base);
          }
          nuevo += extra;
          if (nuevo > cierre - 0.25 * riesgo && extra > 0) nuevo = cierre - 0.25 * riesgo;
        } else if (cierre >= entrada + riesgo && stop < entrada) {
          nuevo = entrada;
        }
        if (flojo >= 0 && fuerte != 0 && !fuerteHoy && cierre >= entrada + flojoDesde * riesgo) {
          double nivel = cierre - flojo * riesgo;
          if (nivel > nuevo) nuevo = nivel;
        }
        if (nuevo > stop) stop = nuevo;
      }
    }
    if (!isnan(salida)) {
      double q = salida / entrada;
      if (q > 3 || q < 1.0 / 3) return NAN;
      double venta = salida * (1 - 0.0005) * (1 - 0.001);
      *sesionesOut = sesiones; *tipoOut = tipo; *xOut = x;
      *stopFinal = stop; *objFinal = objetivo;
      return (venta / (entrada * (1 + 0.001)) - 1) * 100;
    }
  }
  return NAN;
}

// Todas las señales con una variante. Las series de todos los valores van seguidas en los
// mismos arreglos; ini[s] = dónde empieza el valor s, lon[s] = cuántas velas tiene.
void medir(const double *o, const double *h, const double *l, const double *c,
           const double *mm14, const double *puntos, const long *ini, const int *lon,
           int nsen, const int *val, const int *idx, const double *entrada, const double *stop,
           const double *objetivo, const double *p, double *r, int *ses, int *tipo, int *xsal,
           double *stopFin, double *objFin) {
  for (int k = 0; k < nsen; k++) {
    long a = ini[val[k]];
    ses[k] = 0; tipo[k] = -1; xsal[k] = -1; stopFin[k] = NAN; objFin[k] = NAN;
    r[k] = seguir(o + a, h + a, l + a, c + a, mm14 + a, puntos + a, lon[val[k]], idx[k],
                  entrada[k], stop[k], objetivo[k], p, &ses[k], &tipo[k], &xsal[k],
                  &stopFin[k], &objFin[k]);
  }
}
