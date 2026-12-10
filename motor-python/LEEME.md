# Simulador de inversión IBEX 35: fase 1

Motor de datos y análisis. Descarga el histórico del IBEX 35 y de valores del mercado
continuo, calcula los indicadores técnicos, simula la estrategia sobre todo el histórico
y propone las operaciones para la próxima sesión.

La aplicación móvil (fase siguiente) se conectará a este motor.

## 1. Instalación (una sola vez)

1. Instala Python 3.11 o posterior desde https://www.python.org/downloads/
   En Windows, marca la casilla **"Add Python to PATH"** durante la instalación.
2. Descomprime esta carpeta donde quieras, por ejemplo en `Documentos`.
3. Abre una terminal dentro de la carpeta `simulador_ibex`
   (en Windows: clic derecho en la carpeta → "Abrir en Terminal").
4. Instala las librerías:

```
pip install -r requirements.txt
```

## 2. Uso

```
python main.py descargar        # primera vez: baja todo el histórico (unos minutos)
python main.py resumen          # comprueba qué datos tienes y desde qué año
python main.py backtest         # simula la estrategia en todo el histórico
python main.py backtest --desde 2010-01-01 --continuo
python main.py oportunidades    # plan de operaciones para mañana
python main.py actualizar       # cada tarde, tras el cierre (17:35), añade el día nuevo
```

Los datos se guardan en `datos/mercado.db` y las operaciones del backtest en
`datos/operaciones_backtest.csv` (se abre con Excel).

## 3. Cómo decide

Cada día, al cierre, puntúa cada valor según estas condiciones (archivo `motor/senales.py`):

| Condición | Puntos |
|---|---|
| Precio sobre la media de 200 días y esta subiendo | +2 |
| Precio sobre la media de 14 días | +1 |
| La media de 14 cruza al alza la de 50 | +1,5 |
| RSI entre 45 y 70 | +1 |
| MACD positivo y creciendo | +1 |
| Volumen un 20 % superior a lo normal | +1 |
| Rebote en la media de 50 días | +1 |
| RSI por encima de 75 (sobrecompra) | −2 |
| Precio bajo la media de 200 días | −3 |
| Precio más de un 8 % por encima de la media de 14 | −1,5 |

Si suma 4,5 puntos o más, es candidato. Para cada operación:

- **Entrada**: a la apertura del día siguiente.
- **Stop loss**: entrada − 2 × ATR (la volatilidad media del valor).
- **Objetivo**: el doble de lo que arriesga (relación 2 a 1).
- Si gana una vez lo arriesgado, sube el stop al precio de entrada.
- Si en 20 sesiones no toca ni stop ni objetivo, vende.

Todos estos parámetros se cambian en `motor/config.py`.

## 4. Qué mirar en el backtest

- **aciertos pct** y **factor beneficio** (por encima de 1,3 empieza a ser interesante).
- **caida maxima pct**: lo peor que habría pasado la cartera.
- **ibex anual pct**: si la estrategia no gana al IBEX, no aporta nada.
- **QUÉ HA FUNCIONADO**: qué condiciones acompañaron a los aciertos. Es la base del
  aprendizaje automático de la fase 6, donde el simulador ajustará solo los pesos.

## Avisos

- Los datos vienen de Yahoo Finance: gratuitos, pero pueden tener huecos o errores,
  sobre todo antes del año 2000.
- La lista del IBEX 35 de `motor/config.py` hay que revisarla tras cada revisión
  trimestral del índice. Los valores que salieron del índice en el pasado no están
  incluidos, así que el backtest es algo optimista.
- Las fechas de dividendo son estimaciones según el año anterior: confírmalas en CNMV o BME.
- Es un simulador con dinero ficticio. No es asesoramiento financiero.
