"""
Simulador de inversión IBEX 35 - Fase 1: datos, indicadores y backtest.

Uso:
    python main.py descargar            # primera descarga de todo el histórico
    python main.py actualizar           # añade solo los días nuevos
    python main.py resumen              # qué datos hay guardados
    python main.py backtest             # simula la estrategia en todo el histórico
    python main.py backtest --desde 2010-01-01
    python main.py oportunidades        # plan de operaciones para mañana
"""

import argparse
import sys

import pandas as pd

from motor import backtest, config, datos, oportunidades

pd.set_option("display.width", 160)
pd.set_option("display.max_columns", 20)


def cmd_backtest(args):
    simbolos = list(config.IBEX35)
    if args.continuo:
        simbolos += list(config.MERCADO_CONTINUO)
    print("Preparando datos e indicadores...")
    prep = backtest.preparar(simbolos)
    if not prep:
        sys.exit("No hay datos. Ejecuta antes: python main.py descargar")
    print(f"Simulando {len(prep)} valores...")
    res = backtest.simular(prep, desde=args.desde, hasta=args.hasta, umbral=args.umbral)

    ibex = datos.cargar_precios("^IBEX")["cierre"]
    est = backtest.estadisticas(res, ibex)

    print("\nRESULTADO DEL BACKTEST")
    print("-" * 50)
    for k, v in est.items():
        print(f"{k.replace('_', ' '):<34} {v}")

    ops = res["operaciones"]
    if len(ops):
        ruta = config.CARPETA_DATOS / "operaciones_backtest.csv"
        ops.to_csv(ruta, index=False, sep=";", decimal=",")
        print(f"\nOperaciones guardadas en {ruta}")

        print("\nMOTIVOS DE SALIDA")
        print(ops.groupby("motivo_salida")["resultado_pct"].agg(["count", "mean"]).round(2))

        print("\nQUÉ HA FUNCIONADO (primer paso del aprendizaje)")
        print(backtest.analizar_condiciones(ops).to_string(index=False))

        print("\nRESULTADO POR AÑO (%)")
        anual = res["curva"].resample("YE").last()
        anual = pd.concat([pd.Series([config.CAPITAL_INICIAL]), anual.reset_index(drop=True)])
        anos = res["curva"].resample("YE").last().index.year
        print(pd.Series((anual.pct_change().dropna() * 100).round(1).values, index=anos).to_string())


def main():
    p = argparse.ArgumentParser(description="Simulador de inversión IBEX 35")
    sub = p.add_subparsers(dest="comando", required=True)

    sub.add_parser("descargar", help="Descarga todo el histórico desde cero")
    sub.add_parser("actualizar", help="Descarga solo los días nuevos")
    sub.add_parser("resumen", help="Muestra los datos guardados")

    b = sub.add_parser("backtest", help="Simula la estrategia sobre el histórico")
    b.add_argument("--desde")
    b.add_argument("--hasta")
    b.add_argument("--umbral", type=float)
    b.add_argument("--continuo", action="store_true", help="Incluir mercado continuo")

    sub.add_parser("oportunidades", help="Plan de operaciones para la próxima sesión")

    args = p.parse_args()
    if args.comando == "descargar":
        datos.descargar_todo(completo=True)
    elif args.comando == "actualizar":
        datos.descargar_todo(completo=False)
    elif args.comando == "resumen":
        print(datos.resumen_bd().to_string(index=False))
    elif args.comando == "backtest":
        cmd_backtest(args)
    elif args.comando == "oportunidades":
        oportunidades.imprimir(oportunidades.buscar())


if __name__ == "__main__":
    main()
