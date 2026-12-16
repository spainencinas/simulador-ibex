# Investigación

Lo que hay detrás de la pestaña **Foco** de la app. Todo se midió con datos
reales antes de programarlo, entrenando con el pasado y probando en años que
el modelo no había visto.

## Radar de movimientos fuertes (`rasgos.py`, `modelo.py`, `exp1.py`, `exp2.py`, `exp3.py`, `radar.py`)

Pregunta: ¿se puede prever con el precio y el volumen qué valor va a subir un
3 % o más al día siguiente?

- Sí se puede prever **que se moverá**: los tres valores que el radar señala
  cada día suben un 3 % o más unas 2,7 veces más de lo normal (bolsa española,
  2008-2026: 18 % frente a 6,6 %).
- No se puede prever **hacia dónde**: esos mismos valores caen un 3 % o más
  el 20 % de las veces, y su rendimiento medio al día siguiente es cero.
- Comprar al día siguiente los valores mejor puntuados y vender al cierre
  pierde dinero tras comisiones (−0,39 % por operación). La única ventaja
  aparente es de cierre a apertura en valores que casi no se negocian, donde
  no se puede comprar ni vender a esos precios.
- Dar más peso a los datos recientes no cambia el acierto (se probó «olvidar»
  a 1, 2, 4 y 8 años): lo que anuncia un movimiento fuerte se repite todos
  los años.
- Lo que hizo un valor en las mismas fechas de otros años no sirve para prever.

`radar.py` es el modelo que lleva la app (18 rasgos por tramos y regresión
logística). `app/lib/analisis/prediccion.dart` lo repite y da las mismas
cifras (`radar_paridad.py`).

## Vigilante de noticias (`conocimiento.py`, `vigilante.py`, `generar.py`)

`conocimiento.py` es el mapa de empresas, sectores, factores y reglas.
`generar.py` saca de él `conocimiento.json`, el archivo Dart que lleva la app
y los ejemplos de `app/test/datos/titulares_oro.json`, con los que se
comprueba que la app entiende los titulares igual que este código. (Los
titulares de prensa de esos ejemplos van en «esqueleto»: solo quedan el nombre
de la empresa y las palabras que deciden lo que se entiende; todo lo demás
está cambiado por «x».)

Afinado con noticias reales (versión 0.7.2, `exp_recom.py`):

- Una recomendación tiene que venir de un analista. Las frases que cualquiera
  puede decir («apuesta por», «ve potencial en», «a comprar»…) solo cuentan si
  el titular nombra a una casa de análisis, y el nombre de la propia empresa no
  vale como tal. Sin analista nombrado el precio no se movía: +0,02 % el día de
  la noticia (22 casos). Con las reglas limpias: +1,07 % entre el día de la
  noticia y el siguiente (45 casos, pocos).
- Lo que «podría» pasar («estudia», «negocia», «could», «mulls»…) se marca
  como posible, pero no pierde fuerza: una OPA en condicional movió el precio
  igual que una firme (+0,85 % frente a +0,77 % el día de la noticia; 58 y 246
  casos).
- El sentido de un factor (petróleo, tipos, aranceles) se toma de la frase que
  tiene pegada: gana la más cercana, no se salta un «y», «con», «mientras»…, y
  un «no» o un «descarta» justo antes la anula.
- «al» y «del» se parten en «a el» y «de el» también en las frases de las
  reglas (28 frases que los llevaban no coincidían nunca).

## Qué hizo la bolsa tras cada tipo de noticia (`recoger_titulares.py`, `estudio.py`)

42.000 titulares de 88 empresas españolas (2019-2026), entendidos con el mismo
vigilante; 11.200 sucesos medidos frente al IBEX 35.

- Las buenas noticias se recogen el mismo día y después devuelven parte:
  tras un contrato conseguido, +0,66 % entre el día de la noticia y el
  siguiente, y −0,34 % en las tres sesiones posteriores. Comprar a la
  apertura del día siguiente y esperar tres sesiones: −0,40 %.
- Las malas noticias siguen cayendo: tras unos resultados peores, −1,26 % más
  en las tres sesiones siguientes (el 64 % de las veces).

Los titulares y los precios no están en el repositorio. Un commit con
`[datos]` o `[titulares]` los vuelve a reunir y los deja cifrados con
`publica.pem`; solo los abre quien tenga la clave privada.

## Trabajos de GitHub

- `[prueba]`: además de compilar y publicar la app, hace un ciclo completo con
  precios y noticias reales. Su registro lleva titulares de prensa, así que se
  deja cifrado con `publica.pem` en la rama `build-output`; en claro solo queda
  si la prueba pasó.
- `[analizar]`: revisa el código y pasa las pruebas, sin compilar la app.
  No detecta las caídas del compilador nativo (el que genera la app para el
  móvil): esas solo salen al compilar. Si pasa, la compilación se repite sola con
  trazas y deja al final de `build.log` la última función que estaba compilando.
  Caso conocido (Dart 3.5.4, versión 0.7.5): `precompiler.cc: unreachable code` al
  compilar una función que desestructuraba un registro `(Posicion, double, double)`;
  con una clase pequeña en su lugar, compila.
- `[investigacion] prueba=nombre`: ejecuta `app/test_red/nombre_test.dart` y
  deja el informe en la rama `investigacion-output`.

## Entrar en el precio previsto o al momento (versión 0.7.4)

La estrategia fija la víspera un precio de compra por debajo del cierre. Un tercio
de las órdenes no se cumple porque el valor no baja hasta ahí, y esos valores son
los que suben (por construcción: +1,65 % de media en 5 sesiones en la bolsa
española). La pregunta es si compensa comprarlos «al momento», cuando se escapan
hacia arriba. Se mide en la app, con sus reglas iniciales y los datos de Yahoo
(`app/lib/simulador/backtest.dart`, función `medirEntradas`; se lanza con
`[investigacion] prueba=entradas`). Señal a señal, sin capital ni aprendizaje por
medio, desde 2005, resultado medio por operación ya con comisiones:

| | En el precio previsto | Al momento (desde +0,5 ATR) | Todas juntas |
|---|---|---|---|
| Bolsa española | +0,18 % (15.220 casos) | +0,00 % (6.481) | +0,07 % |
| Nasdaq | +0,30 % (7.830 casos) | +0,32 % (3.997) | +0,30 % |

- Comprar al menor repunte (desde +0 o +0,1 ATR) sale peor: −0,14 % en la bolsa
  española. Hay que esperar a que suba de verdad.
- Llegar tarde cuesta: si se compra 0,25 ATR por encima del disparo en vez de 0,10,
  el resultado baja unos 0,27 puntos. Por eso hay un tope (+1 ATR) y no se persigue.
- Con velas diarias no se sabe qué pasó antes los días en que el valor tocó el
  precio previsto y también el disparo: se toma lo que queda más cerca de la
  apertura. La columna «todas juntas» depende de esa suposición.
- El repaso completo con capital y aprendizaje (`prueba=escape`) cambia mucho con
  cualquier detalle (de −17 % a +2 % anual según la variante): no sirve para
  comparar reglas tan parecidas. Por eso se mide señal a señal.

## Mover el stop mientras el valor sube (versión 0.7.5)

Hasta la 0.7.4 el stop solo se movía una vez: al precio de compra cuando la operación
cerraba ganando lo que arriesgaba (1R). La pregunta es si compensa seguir subiéndolo
detrás del precio, y desde cuándo. Se mide igual que las entradas: señal a señal, con
las reglas iniciales, desde 2005, resultado medio por operación ya con comisiones
(`medirSalidas` en `app/lib/simulador/backtest.dart`; se lanza con
`[investigacion] prueba=salidas`). Son 20.486 operaciones en la bolsa española y
11.294 en el Nasdaq (medición del 16 de diciembre de 2026). Con el objetivo en 2R y
20 sesiones de plazo, como hasta ahora; entre paréntesis, el margen de error de la
media, y al lado el porcentaje de operaciones que acaban en ganancia:

| Forma de llevar el stop | Bolsa española | Nasdaq |
|---|---|---|
| Sin moverlo nunca | +0,10 % (±0,05) · 43,5 % | +0,33 % (±0,07) · 44,5 % |
| Al precio de compra cuando gana 1R (hasta la 0.7.4) | +0,07 % (±0,04) · 39,8 % | +0,30 % (±0,07) · 40,8 % |
| **Sigue al cierre a 1R cuando ya gana 1R (0.7.5)** | **+0,04 % (±0,04) · 45,7 %** | **+0,27 % (±0,07) · 47,2 %** |
| Sigue al cierre a 1R cuando ya gana 0,75R | +0,00 % · 43,1 % | +0,25 % · 44,5 % |
| Sigue al cierre a 1R cuando ya gana 0,5R | −0,04 % · 40,7 % | +0,22 % · 42,1 % |
| Sigue al cierre a 1R desde el primer día | −0,09 % · 38,3 % | +0,15 % · 39,5 % |
| Sigue al cierre a 0,75R desde el primer día | −0,23 % · 34,2 % | −0,03 % · 35,8 % |
| Sigue al cierre a 0,5R desde el primer día | −0,38 % · 30,7 % | −0,21 % · 33,2 % |
| Sigue al máximo a 1R desde el primer día | −0,17 % · 37,9 % | +0,03 % · 38,8 % |
| Sigue a 0,75R cuando ya gana 1R | +0,01 % · 47,0 % | +0,22 % · 48,7 % |
| Sigue a 0,5R cuando ya gana 1R | −0,03 % · 47,1 % | +0,20 % · 49,0 % |
| Sigue a 1R cuando ya gana 1,5R | +0,08 % · 44,2 % | +0,31 % · 45,3 % |
| A escalones de medio R desde 1R | +0,06 % · 41,0 % | +0,30 % · 42,3 % |

- Mover el stop no mejora el resultado medio: la mejor media es la de no tocarlo. Y
  cuanto antes se empieza a subir y cuanto más pegado se lleva, peor: el ruido normal
  de unos días saca de operaciones que luego habrían seguido.
- La regla elegida (seguir al cierre a 1R una vez que gana 1R) es, de las que suben el
  stop detrás del precio sin apretarlo, la que menos resta: entre 0,03 y 0,06 puntos
  por operación frente a las dos primeras filas, del orden del margen de error. A
  cambio es la que deja más operaciones en ganancia sin acercar el stop: 6 más de cada
  100 que la regla anterior y 2 o 3 más que no moverlo. Desde 2015 el orden es el mismo.
- La regla anterior (llevarlo al precio de compra y dejarlo ahí) era la que menos
  aciertos daba de las tres: muchas operaciones volvían al precio de compra y salían
  perdiendo las comisiones.
- El motor usa la misma función que el repaso (`stopDeSeguimiento`): medido con ella
  sale lo mismo (+0,04 % y 45,7 % en la bolsa española; +0,27 % y 47,2 % en el Nasdaq).
- Con el objetivo en 2R el stop solo puede subir entre el precio de compra y +1R: el
  objetivo vende antes. Lo que más cambia el resultado no es el stop sino dejar más
  recorrido: con objetivo en 3R y 30 sesiones, +0,25 % y +0,51 %; en 4R y 40 sesiones,
  +0,44 % y +0,83 %; sin objetivo y 40 sesiones, +0,59 % y +1,07 % (con un 28 % de
  aciertos y unas 21 sesiones por operación); sin objetivo y siguiendo a 2R desde 2R,
  +0,61 % y +1,03 %.
- Esas cifras de «más recorrido» hay que leerlas con cuidado: más sesiones dentro es
  más tiempo expuesto a lo que haga el mercado, y los valores son los que cotizan hoy
  (los que quebraron o fueron excluidos no están, y en la lista del Nasdaq eso pesa
  mucho). No se ha cambiado el objetivo: es una decisión aparte.
- La app repite cada día la comparación de tres formas (fijo, la suya y desde el
  primer día) con sus reglas del momento y la enseña en Aprendizaje.
