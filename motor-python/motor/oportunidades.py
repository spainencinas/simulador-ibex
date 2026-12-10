"""
Oportunidades para la próxima sesión.

Con los datos del último cierre, genera el plan de cada operación simulada:
"Mañana invierto 10.000 € en X. Entrada, stop loss y objetivo".
También informa de los dividendos de cada valor.
"""

from __future__ import annotations

import pandas as pd

from . import backtest, config, datos, senales


def info_dividendos(simbolo: str, precio: float, fecha_ref: pd.Timestamp) -> dict:
    """Rentabilidad por dividendo de los últimos 12 meses y próximo pago estimado.
    La fecha estimada se basa en el calendario del año pasado: hay que confirmarla
    con el anuncio oficial de la empresa (CNMV / BME)."""
    divs = datos.cargar_dividendos(simbolo)
    if divs.empty:
        return {"rentabilidad_pct": 0.0, "proximo": None}
    ult12 = divs[divs["fecha"] > fecha_ref - pd.DateOffset(years=1)]
    rent = ult12["importe"].sum() / precio * 100 if precio else 0

    proximo = None
    for _, d in ult12.iterrows():
        estimada = d["fecha"] + pd.DateOffset(years=1)
        if fecha_ref < estimada <= fecha_ref + pd.Timedelta(days=60):
            if proximo is None or estimada < proximo["fecha"]:
                proximo = {"fecha": estimada, "importe": d["importe"]}
    return {"rentabilidad_pct": round(rent, 2), "proximo": proximo}


def buscar(pesos: dict | None = None, umbral: float | None = None, maximo: int | None = None):
    umbral = senales.UMBRAL if umbral is None else umbral
    maximo = maximo or config.MAX_OPERACIONES_ABIERTAS
    simbolos = list(config.IBEX35) + list(config.MERCADO_CONTINUO)
    nombres = {s: n for s, (n, _) in datos.todos_los_valores().items()}
    preparados = backtest.preparar(simbolos, pesos)

    candidatos = []
    for s, df in preparados.items():
        ult = df.iloc[-1]
        if ult["puntuacion"] >= umbral and pd.notna(ult["atr14"]):
            candidatos.append((ult["puntuacion"], s, df.index[-1], ult))
    candidatos.sort(key=lambda x: x[0], reverse=True)

    resultado = []
    for punt, s, fecha, ult in candidatos[:maximo]:
        plan = senales.plan_operacion(ult["cierre"], ult["atr14"])
        acciones = int(config.IMPORTE_POR_OPERACION // plan["entrada"])
        cond = ult[[c for c in ult.index if c.startswith("c_")]].rename(lambda c: c[2:])
        resultado.append({
            "simbolo": s,
            "empresa": nombres.get(s, s),
            "fecha_datos": fecha,
            "puntuacion": round(float(punt), 2),
            **plan,
            "acciones": acciones,
            "importe": round(acciones * plan["entrada"], 2),
            "rsi14": round(float(ult["rsi14"]), 1),
            "mm14": round(float(ult["mm14"]), 3),
            "mm200": round(float(ult["mm200"]), 3),
            "motivos": senales.motivos(cond, pesos),
            "dividendo": info_dividendos(s, ult["cierre"], fecha),
        })
    return resultado


def num(x: float, dec: int = 3) -> str:
    """Número en formato español: 1.234,567"""
    return f"{x:,.{dec}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def imprimir(ops: list[dict]) -> None:
    if not ops:
        print("\nHoy no hay ninguna oportunidad que supere el umbral. "
              "El simulador no abre operaciones: no operar también es una decisión.\n")
        return
    print(f"\nOPORTUNIDADES PARA LA PRÓXIMA SESIÓN (datos al {ops[0]['fecha_datos']:%d/%m/%Y})\n")
    for i, o in enumerate(ops, 1):
        print("=" * 72)
        print(f"{i}. {o['empresa']} ({o['simbolo']})   puntuación {o['puntuacion']}")
        print(f"   Mañana invierto {num(o['importe'], 2)} € ({o['acciones']} acciones).")
        print(f"   Entrada aprox.: {num(o['entrada'])} €   (a la apertura)")
        print(f"   Stop loss:      {num(o['stop'])} €   (-{num(o['riesgo_pct'], 2)} %)")
        print(f"   Objetivo:       {num(o['objetivo'])} €   (+{num(o['beneficio_pct'], 2)} %)")
        print(f"   RSI {num(o['rsi14'], 1)} | media 14: {num(o['mm14'])} | media 200: {num(o['mm200'])}")
        print("   Motivos:")
        for m in o["motivos"]:
            print(f"     {m}")
        d = o["dividendo"]
        if d["rentabilidad_pct"]:
            txt = f"   Dividendo: {num(d['rentabilidad_pct'], 2)} % en los últimos 12 meses"
            if d["proximo"]:
                txt += (f". Próximo pago estimado hacia el {d['proximo']['fecha']:%d/%m/%Y}"
                        f" (~{num(d['proximo']['importe'])} €/acción, confirmar en CNMV)")
            print(txt)
    print("=" * 72)
    print("Simulación con dinero ficticio. No es una recomendación de inversión.\n")
