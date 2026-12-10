"""
Backtest: simula la estrategia sobre todo el histórico, día a día, como si
estuviera operando en tiempo real.

Reglas para que sea honesto (sin hacer trampas con el futuro):
- La señal se calcula con el cierre del día D.
- La compra se ejecuta a la apertura del día D+1.
- Cada día se comprueba si el precio tocó el stop o el objetivo. Si en el
  mismo día toca los dos, se asume lo peor (el stop).
- Si abre por debajo del stop (hueco bajista), se vende a la apertura.
- Se descuentan comisiones y deslizamiento en cada compra y venta.
"""

from __future__ import annotations

import math
from collections import defaultdict

import numpy as np
import pandas as pd

from . import config, datos, indicadores, senales


# ---------------------------------------------------------------------------
# Preparación
# ---------------------------------------------------------------------------
def preparar(simbolos: list[str], pesos: dict | None = None) -> dict[str, pd.DataFrame]:
    """Carga precios, calcula indicadores, condiciones y puntuación."""
    preparados = {}
    con = datos.conectar()
    try:
        for s in simbolos:
            df = datos.cargar_precios(s, con)
            if len(df) < 250:
                continue
            df = indicadores.calcular_todos(df)
            cond = senales.condiciones(df)
            df["puntuacion"] = senales.puntuar(cond, pesos)
            preparados[s] = df.join(cond.add_prefix("c_"))
    finally:
        con.close()
    return preparados


# ---------------------------------------------------------------------------
# Motor de simulación
# ---------------------------------------------------------------------------
def _salida(pos, precio, fecha, motivo, ops, nombres):
    venta = precio * (1 - config.DESLIZAMIENTO)
    ingreso = pos["acciones"] * venta * (1 - config.COMISION_PORCENTAJE)
    resultado = ingreso - pos["coste"]
    ops.append({
        "simbolo": pos["simbolo"],
        "empresa": nombres.get(pos["simbolo"], pos["simbolo"]),
        "fecha_senal": pos["fecha_senal"],
        "fecha_entrada": pos["fecha_entrada"],
        "fecha_salida": fecha,
        "entrada": round(pos["entrada"], 4),
        "stop_inicial": round(pos["stop_inicial"], 4),
        "objetivo": round(pos["objetivo"], 4),
        "salida": round(venta, 4),
        "acciones": pos["acciones"],
        "invertido": round(pos["coste"], 2),
        "resultado_eur": round(resultado, 2),
        "resultado_pct": round(resultado / pos["coste"] * 100, 2),
        "dias": pos["dias"],
        "motivo_salida": motivo,
        "puntuacion": pos["puntuacion"],
        **pos["condiciones"],
    })
    return ingreso


def simular(preparados: dict[str, pd.DataFrame], desde: str | None = None,
            hasta: str | None = None, umbral: float | None = None) -> dict:
    umbral = senales.UMBRAL if umbral is None else umbral
    nombres = {s: n for s, (n, _) in datos.todos_los_valores().items()}
    cols_cond = [c for c in next(iter(preparados.values())).columns if c.startswith("c_")]

    # Diccionarios rápidos {simbolo: {fecha: fila}}
    barras = {s: df.to_dict("index") for s, df in preparados.items()}

    # Señales por fecha: {fecha: [(puntuacion, vol_relativo, simbolo)]}
    senales_por_dia = defaultdict(list)
    for s, df in preparados.items():
        sel = df[(df["puntuacion"] >= umbral) & df["atr14"].notna()]
        for f, fila in sel.iterrows():
            senales_por_dia[f].append((fila["puntuacion"], fila["vol_relativo"] or 0, s))

    fechas = sorted(set().union(*[df.index for df in preparados.values()]))
    fechas = [f for f in fechas
              if (desde is None or f >= pd.Timestamp(desde))
              and (hasta is None or f <= pd.Timestamp(hasta))]

    caja = config.CAPITAL_INICIAL
    posiciones: list[dict] = []
    pendientes: list[dict] = []
    operaciones: list[dict] = []
    ultimo_cierre: dict[str, float] = {}
    curva = []

    for f in fechas:
        # 1) Ejecutar compras pendientes a la apertura
        for p in pendientes:
            b = barras[p["simbolo"]].get(f)
            if b is None or not b["apertura"] or b["apertura"] <= 0:
                continue
            entrada = b["apertura"] * (1 + config.DESLIZAMIENTO)
            importe = min(config.IMPORTE_POR_OPERACION, caja)
            acciones = math.floor(importe / (entrada * (1 + config.COMISION_PORCENTAJE)))
            if acciones <= 0:
                continue
            coste = acciones * entrada * (1 + config.COMISION_PORCENTAJE)
            caja -= coste
            stop = entrada - config.MULTIPLICADOR_ATR_STOP * p["atr"]
            posiciones.append({
                "simbolo": p["simbolo"], "fecha_senal": p["fecha_senal"],
                "fecha_entrada": f, "entrada": entrada, "stop": stop,
                "stop_inicial": stop,
                "objetivo": entrada + config.RATIO_BENEFICIO_RIESGO * (entrada - stop),
                "acciones": acciones, "coste": coste, "dias": 0,
                "puntuacion": p["puntuacion"], "condiciones": p["condiciones"],
                "nueva": True,
            })
        pendientes = []

        # 2) Gestionar posiciones abiertas con la barra del día
        siguen = []
        for pos in posiciones:
            b = barras[pos["simbolo"]].get(f)
            if b is None:
                siguen.append(pos)
                continue
            pos["dias"] += 1
            nueva = pos.pop("nueva", False)
            ap, mx, mn, ci = b["apertura"], b["maximo"], b["minimo"], b["cierre"]

            if not nueva and ap <= pos["stop"]:
                caja += _salida(pos, ap, f, "hueco bajo el stop", operaciones, nombres)
            elif not nueva and ap >= pos["objetivo"]:
                caja += _salida(pos, ap, f, "hueco sobre el objetivo", operaciones, nombres)
            elif mn <= pos["stop"]:
                motivo = "stop loss" if pos["stop"] < pos["entrada"] else "stop en entrada"
                caja += _salida(pos, pos["stop"], f, motivo, operaciones, nombres)
            elif mx >= pos["objetivo"]:
                caja += _salida(pos, pos["objetivo"], f, "objetivo alcanzado", operaciones, nombres)
            elif pos["dias"] >= config.DIAS_MAXIMOS_OPERACION:
                caja += _salida(pos, ci, f, "tiempo máximo", operaciones, nombres)
            else:
                riesgo = pos["entrada"] - pos["stop_inicial"]
                if config.STOP_A_ENTRADA and ci >= pos["entrada"] + riesgo:
                    pos["stop"] = max(pos["stop"], pos["entrada"])
                siguen.append(pos)
        posiciones = siguen

        for s, filas in barras.items():
            b = filas.get(f)
            if b is not None:
                ultimo_cierre[s] = b["cierre"]

        # 3) Señales al cierre para comprar mañana
        huecos = config.MAX_OPERACIONES_ABIERTAS - len(posiciones)
        if huecos > 0 and f in senales_por_dia:
            en_cartera = {p["simbolo"] for p in posiciones}
            candidatos = sorted(
                (c for c in senales_por_dia[f] if c[2] not in en_cartera), reverse=True
            )[:huecos]
            for punt, _, s in candidatos:
                fila = barras[s][f]
                pendientes.append({
                    "simbolo": s, "fecha_senal": f, "atr": fila["atr14"],
                    "puntuacion": punt,
                    "condiciones": {c: bool(fila[c]) for c in cols_cond},
                })

        valor = caja + sum(p["acciones"] * ultimo_cierre.get(p["simbolo"], p["entrada"])
                           for p in posiciones)
        curva.append((f, valor))

    ops = pd.DataFrame(operaciones)
    curva = pd.Series(dict(curva), name="valor_cartera")
    return {"operaciones": ops, "curva": curva, "abiertas": posiciones}


# ---------------------------------------------------------------------------
# Estadísticas
# ---------------------------------------------------------------------------
def estadisticas(res: dict, referencia: pd.Series | None = None) -> dict:
    ops, curva = res["operaciones"], res["curva"]
    if curva.empty:
        return {}
    anos = max((curva.index[-1] - curva.index[0]).days / 365.25, 1e-9)
    total = curva.iloc[-1] / config.CAPITAL_INICIAL - 1
    caida = (curva / curva.cummax() - 1).min()
    mensual = curva.resample("ME").last().pct_change().dropna()
    diario = curva.pct_change().dropna()

    est = {
        "periodo": f"{curva.index[0]:%d/%m/%Y} - {curva.index[-1]:%d/%m/%Y}",
        "capital_inicial": config.CAPITAL_INICIAL,
        "capital_final": round(curva.iloc[-1], 2),
        "rentabilidad_total_pct": round(total * 100, 2),
        "rentabilidad_anual_pct": round(((1 + total) ** (1 / anos) - 1) * 100, 2),
        "rentabilidad_mensual_media_pct": round(mensual.mean() * 100, 2),
        "meses_por_encima_10pct": int((mensual >= 0.10).sum()),
        "meses_totales": int(len(mensual)),
        "caida_maxima_pct": round(caida * 100, 2),
        "ratio_sharpe": round(diario.mean() / diario.std() * np.sqrt(252), 2) if diario.std() else 0,
        "operaciones": int(len(ops)),
    }
    if len(ops):
        gan = ops[ops["resultado_eur"] > 0]
        per = ops[ops["resultado_eur"] <= 0]
        est.update({
            "aciertos_pct": round(len(gan) / len(ops) * 100, 1),
            "ganancia_media_pct": round(gan["resultado_pct"].mean(), 2) if len(gan) else 0,
            "perdida_media_pct": round(per["resultado_pct"].mean(), 2) if len(per) else 0,
            "factor_beneficio": round(gan["resultado_eur"].sum() / -per["resultado_eur"].sum(), 2)
                                if len(per) and per["resultado_eur"].sum() < 0 else None,
            "dias_medios_operacion": round(ops["dias"].mean(), 1),
        })
    if referencia is not None and len(referencia):
        ref = referencia.loc[curva.index[0]:curva.index[-1]]
        if len(ref) > 1:
            r = ref.iloc[-1] / ref.iloc[0] - 1
            est["ibex_mismo_periodo_pct"] = round(r * 100, 2)
            est["ibex_anual_pct"] = round(((1 + r) ** (1 / anos) - 1) * 100, 2)
    return est


def analizar_condiciones(ops: pd.DataFrame) -> pd.DataFrame:
    """Primer paso del aprendizaje: qué condiciones han acompañado a los aciertos
    y cuáles a los fallos. Compara el % de aciertos cuando la condición se cumple
    frente a cuando no."""
    filas = []
    acierto = ops["resultado_eur"] > 0
    for c in [c for c in ops.columns if c.startswith("c_")]:
        si = ops[c].astype(bool)
        if si.sum() < 10 or (~si).sum() < 10:
            continue
        filas.append({
            "condicion": c[2:],
            "veces": int(si.sum()),
            "aciertos_si_pct": round(acierto[si].mean() * 100, 1),
            "aciertos_no_pct": round(acierto[~si].mean() * 100, 1),
            "resultado_medio_si_pct": round(ops.loc[si, "resultado_pct"].mean(), 2),
            "resultado_medio_no_pct": round(ops.loc[~si, "resultado_pct"].mean(), 2),
        })
    df = pd.DataFrame(filas)
    if len(df):
        df["ventaja"] = df["resultado_medio_si_pct"] - df["resultado_medio_no_pct"]
        df = df.sort_values("ventaja", ascending=False)
    return df
