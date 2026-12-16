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
- `[ensayo]`: como `[prueba]` (compila, comprueba la firma y hace la prueba con datos
  reales), pero sin publicar la versión ni dejar el APK en la rama de resultados.
- `[analizar]`: revisa el código y pasa las pruebas, sin compilar la app.
  No detecta las caídas del compilador nativo (el que genera la app para el
  móvil): esas solo salen al compilar. Si pasa, la compilación se repite sola con
  trazas y deja al final de `build.log` la última función que estaba compilando.
  Caso conocido (Dart 3.5.4, versión 0.7.5): `precompiler.cc: unreachable code` al
  compilar una función que desestructuraba un registro `(Posicion, double, double)`;
  con una clase pequeña en su lugar, compila.
- `[investigacion] prueba=nombre`: ejecuta `app/test_red/nombre_test.dart` y
  deja el informe en la rama `investigacion-output`.
- `[pantallas]` (junto a `[analizar]`, para que no se compile ni se publique): dibuja las
  pantallas de `app/test_pantallas` con las fuentes de verdad y deja las imágenes en la
  rama `pantallas-output`. Sirve para ver una pantalla nueva antes de publicarla, ya que
  aquí no hay móvil donde probarla.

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

## Ajustar el stop en función de la subida (versión 0.7.6)

Petición: que el stop no se quede quieto mientras el valor sube; si una operación está
o ha estado unos días en ganancia, el stop tiene que haberse movido. Se miden formas de
subirlo desde la primera subida, cruzadas con el objetivo y el plazo, con la misma
medición señal a señal (`medirSalidas`, `[investigacion] prueba=salidas`; 16 de
diciembre de 2026; 20.477 operaciones en la bolsa española y 11.315 en el Nasdaq desde
2005). Todo en veces el riesgo inicial (R). «La mitad de la subida» = el stop sube la
mitad de lo que sube el mejor cierre; al ganar 1R pasa al precio de compra y desde ahí
sube a la par, a 0,75 o a la mitad de lo que siga subiendo el cierre.

Bolsa española, resultado medio por operación (%):

| Forma de llevar el stop | Objetivo 2R, 20 ses. | 3R, 30 ses. | 4R, 40 ses. | Sin objetivo, 40 ses. |
|---|---|---|---|---|
| Sin mover el stop | +0,10 | +0,35 | +0,59 | +0,76 |
| Nada hasta ganar 1R; luego a la par (0.7.5) | +0,04 | +0,16 | +0,20 | +0,20 |
| Nada hasta ganar 1R; luego la mitad | +0,06 | +0,20 | +0,33 | +0,43 |
| Un cuarto de la subida; luego a la par | +0,02 | +0,13 | +0,17 | +0,17 |
| Un cuarto de la subida; luego la mitad | +0,04 | +0,17 | +0,30 | +0,38 |
| La mitad de la subida; luego a la par | −0,01 | +0,09 | +0,13 | +0,12 |
| La mitad de la subida; luego 0,75 | +0,00 | +0,12 | +0,19 | +0,21 |
| **La mitad de la subida; luego la mitad (0.7.6)** | +0,01 | +0,14 | **+0,26** | +0,34 |
| Curva (despacio al principio); luego a la par | −0,02 | +0,07 | +0,10 | +0,10 |
| A la par desde el primer día | −0,10 | −0,03 | −0,01 | −0,01 |

Nasdaq, resultado medio por operación (%):

| Forma de llevar el stop | Objetivo 2R, 20 ses. | 3R, 30 ses. | 4R, 40 ses. | Sin objetivo, 40 ses. |
|---|---|---|---|---|
| Sin mover el stop | +0,33 | +0,61 | +0,99 | +1,23 |
| Nada hasta ganar 1R; luego a la par (0.7.5) | +0,27 | +0,37 | +0,49 | +0,53 |
| Nada hasta ganar 1R; luego la mitad | +0,29 | +0,45 | +0,69 | +0,88 |
| Un cuarto de la subida; luego a la par | +0,23 | +0,31 | +0,42 | +0,46 |
| Un cuarto de la subida; luego la mitad | +0,25 | +0,39 | +0,61 | +0,79 |
| La mitad de la subida; luego a la par | +0,20 | +0,26 | +0,36 | +0,39 |
| La mitad de la subida; luego 0,75 | +0,21 | +0,30 | +0,48 | +0,55 |
| **La mitad de la subida; luego la mitad (0.7.6)** | +0,22 | +0,33 | **+0,55** | +0,71 |
| Curva (despacio al principio); luego a la par | +0,21 | +0,27 | +0,35 | +0,38 |
| A la par desde el primer día | +0,15 | +0,17 | +0,24 | +0,27 |

Otras formas que se probaron con el objetivo en 2R y 20 sesiones (entre paréntesis, la
diferencia con la 0.7.5 operación a operación y su margen de error):

| Forma | Bolsa española | Nasdaq |
|---|---|---|
| 3 sesiones en ganancia: stop a −0,5R | −0,06 (−0,10 ± 0,01) | +0,19 (−0,08 ± 0,02) |
| 3 sesiones en ganancia: stop a la compra | −0,22 (−0,26 ± 0,02) | +0,04 (−0,22 ± 0,03) |
| 3 sesiones en ganancia: stop al mínimo desde la compra | −0,09 (−0,13 ± 0,02) | +0,10 (−0,16 ± 0,03) |
| 5 sesiones en ganancia: stop a −0,5R | −0,03 (−0,07 ± 0,01) | +0,21 (−0,05 ± 0,02) |
| Stop al mínimo de las 5 últimas sesiones | −0,27 (−0,31 ± 0,03) | −0,08 (−0,35 ± 0,04) |

Lo que sale:

- En todas las combinaciones, cuanto antes y más pegado se sube el stop, menor es el
  resultado medio. La diferencia entre formas se mide operación a operación y su margen
  de error es de 0,01 a 0,05 puntos: no es ruido. Lo mejor de media, con cualquier
  objetivo, es no mover el stop. Subirlo por días en ganancia o al mínimo de las
  últimas sesiones es de lo que más resta.
- Subir el stop desde la primera subida, sin más, cuesta: con el objetivo en 2R la
  regla elegida da +0,01 % y +0,22 %, frente a +0,04 % y +0,27 % de la 0.7.5
  (−0,02 ± 0,01 y −0,05 ± 0,02).
- Pero un stop que ya protege permite dejar correr más las ganancias, y eso pesa más:
  la misma regla con el objetivo en 4R y 40 sesiones da +0,26 % y +0,55 %
  (+0,23 ± 0,04 y +0,28 ± 0,05 sobre la 0.7.5), y mejora en las dos mitades del periodo
  (antes y desde 2016): +0,25 % y +0,27 % en la bolsa española (la 0.7.5, +0,06 % y
  +0,02 %); +0,21 % y +0,80 % en el Nasdaq (+0,11 % y +0,39 %).
- Lo que cambia por dentro: acaban en ganancia menos operaciones (40,1 % y 40,4 %,
  frente a 45,7 % y 47,3 %), las que pierden pierden algo menos (−4,44 % y −4,57 % de
  media, frente a −4,58 % y −5,03 %) y las que ganan ganan más (+7,29 % y +8,09 %,
  frente a +5,52 % y +6,17 %). Duran más: 17,7 y 16,6 sesiones de media (antes 12,5 y
  11,9); por sesión dentro también rinden más (0,015 % y 0,033 % por sesión, frente a
  0,003 % y 0,023 %).
- Frente al índice en los mismos días siguen por debajo: −0,06 y −0,25 puntos por
  operación (la 0.7.5, −0,21 y −0,31). Ninguna forma de salir convierte estas señales
  en algo que bata al índice después de comisiones; las más holgadas solo se le
  acercan.
- La mejora viene del objetivo más lejano, no del stop: con ese mismo objetivo, no
  mover el stop daría +0,59 % y +0,99 %. La regla elegida es un término medio: cumple
  la petición (el stop se ajusta con la subida y la operación deja de perder cuando ya
  ha ganado lo que arriesgaba) con el menor coste que se ha encontrado y, con el
  objetivo nuevo, mejora lo que había.
- Cifras con las reservas de siempre: los valores son los que cotizan hoy (los que
  desaparecieron no están) y más sesiones dentro es más exposición al mercado.

En la app: `Riesgo.stopAntes`, `stopRitmo` y `stopPaso` (el stop se mueve en escalones
de una décima de R, para no avisar por céntimos), `ratioBeneficioRiesgo` = 4 y
`sesionesMaximas` = 40. Tal como va en la app, con los escalones, la regla da +0,30 % y
+0,62 % por operación (39,1 % y 39,4 % de aciertos), algo más que la continua de la
tabla; la medición de entradas, que usa la función del motor, da lo mismo. En el
repaso completo con cartera (el que cambia mucho con cualquier detalle) sale +0,6 % al
año en la bolsa española (con la 0.7.5, −6,1 %) y +5,1 % en el Nasdaq (−0,6 %), por
debajo de sus índices (+3,3 % y +13,5 %). Esa cifra no vale ni al entero: en cinco
pasadas del mismo día (de 12:46 a 14:45, con los mismos datos salvo la vela en curso y
lo que Yahoo tenía en cada momento de la sesión anterior) salió +0,6 %, +1,3 %, +2,8 %,
+0,7 % y −2,6 % en la bolsa española y +5,1 %, +4,0 %, +5,1 %, +4,4 % y +3,6 % en el
Nasdaq. Tampoco vale, por lo mismo, la comparación con el −6,1 % de la 0.7.5, que salió
de una sola pasada: lo que sostiene la mejora es la medición señal a señal. El
repaso aprende por el camino (cada operación cerrada retoca los pesos), así que una
diferencia mínima al principio acaba en otra lista de operaciones. La app lo dice ahora
en su aviso diario («orientativo»). Las mediciones señal a señal no tienen ese problema:
entre esas mismas pasadas se mueven una centésima. Las compras por subida fuerte y por noticias (en prueba)
conservan objetivo 2R y su plazo: no se han medido con el nuevo. Las operaciones
abiertas con versiones anteriores conservan su objetivo y su plazo de 20 sesiones. El
repaso diario compara cuatro formas (la de ahora, la de antes, sin mover el stop y a la
par del valor) y Aprendizaje las enseña.

## Oportunidades que se escaparon (versión 0.7.6)

Petición: que la app vea las oportunidades que se le han escapado y revise por qué las
descartó o por qué no las vio.

Qué hace (`app/lib/analisis/escapadas.dart`, `Motor._revisarEscapadas`): al cerrar cada
bolsa, una vez por sesión, mira qué valores de los que sigue han subido un 3 % o más y,
de los que no tenía, dice el motivo:

- **Descartada por puntuación**: los puntos que tenía con el cierre de la víspera, el
  umbral, lo que le faltaba y lo que le restaba, y el motivo que más pesó
  (`motivoPrincipal`: la condición en contra de más peso que se cumplía o, si pesa más,
  la técnica a favor de más peso que no se cumplía). Usa el ranking guardado la víspera
  (con las noticias de entonces); si no lo hay, vuelve a puntuar con las velas.
- **Con orden o señal que no entró**: el precio de compra, el mínimo del día y por qué
  tampoco entró al momento (abrió por encima del tope, no llegó al nivel, o pasó por la
  zona sin que la app estuviera mirando).
- **Con señal pero sin orden**: la cartera estaba completa o los huecos fueron para
  otras con más puntuación (`plan_<bolsa>` guarda lo que se puso para cada sesión).
- **No la analizo**: poca liquidez, precio por debajo de 0,20, menos de 200 sesiones o
  datos con saltos (`filtroDeCalidad`).
- A cada una se le añade lo que decidió el escáner de esa sesión (por qué no la compró
  por impulso al verla subir, o que al cierre sí cumplía las reglas), el puesto que
  tenía en el radar la víspera y si había una noticia a favor en el foco.

Hace la misma cuenta con los valores que han caído un 3 % o más, guarda las 30 últimas
sesiones y solo saca una conclusión cuando hay al menos 30 subidas y 30 caídas fuertes
de valores analizados (compara en cuántas de cada tenía el valor o una señal, con dos
errores típicos de margen). Un descarte solo es un error si deja fuera más subidas que
caídas.

Además, el repaso diario del histórico (`medirCaptura`) mide desde 2005, con los pesos
y el umbral de la app en ese momento, cuántas subidas y caídas fuertes tenían señal de
compra la víspera, y qué pasó al día siguiente con lo descartado según el motivo que
más pesó. Con datos reales (16 de diciembre de 2026, `[ensayo]`):

| | Bolsa española | Nasdaq |
|---|---|---|
| Días-valor analizados | 423.470 | 176.366 |
| Con señal de compra | 13,9 % | 19,2 % |
| Subidas fuertes al día siguiente (de valores analizados) | 27.312 | 13.663 |
| ... de ellas, con señal la víspera | 9,4 % | 14,3 % |
| Caídas fuertes al día siguiente | 25.531 | 12.130 |
| ... de ellas, con señal la víspera | 8,1 % | 14,5 % |
| Tras una señal: sube fuerte / cae fuerte | 4,4 % / 3,5 % | 5,8 % / 5,2 % |
| Un día cualquiera: sube fuerte / cae fuerte | 6,4 % / 6,0 % | 7,7 % / 6,9 % |
| Movimiento medio del día siguiente: tras señal / cualquiera | +0,036 % / +0,036 % | +0,076 % / +0,103 % |
| Subidas fuertes de valores que no se analizan (filtros) | 4.957 | 79 |

Lo descartado, según el motivo que más pesó (días; sube fuerte / cae fuerte al día
siguiente; movimiento medio):

| Motivo principal | Bolsa española | Nasdaq |
|---|---|---|
| Bajo su media de 200 | 180.138; 8,48 % / 8,22 %; +0,024 % | 54.227; 10,88 % / 9,29 %; +0,119 % |
| Le faltaba el cruce 14/50 | 89.439; 4,21 % / 3,69 %; +0,055 % | 56.239; 5,97 % / 5,51 %; +0,111 % |
| Mercado bajista | 51.614; 5,62 % / 5,61 %; +0,016 % | 11.325; 9,02 % / 8,87 %; +0,067 % |
| Le faltaba la tendencia alcista | 22.286; 5,95 % / 5,03 %; +0,056 % | 8.893; 6,32 % / 5,13 %; +0,093 % |
| Sobrecompra | 10.942; 8,16 % / 7,39 %; +0,101 % | 5.588; 7,05 % / 6,10 %; +0,093 % |
| Vela bajista | 8.821; 4,25 % / 3,74 %; +0,104 % | 4.563; 5,39 % / 5,46 %; +0,084 % |
| Demasiado estirada | 1.488; 13,78 % / 14,05 %; −0,054 % | 1.573; 14,11 % / 12,02 %; +0,226 % |

Lo que sale:

- Las señales no anticipan el salto de un día. Las subidas fuertes tienen señal la
  víspera menos veces (9,4 % y 14,3 %) que un día cualquiera (13,9 % y 19,2 %), y casi
  las mismas que las caídas fuertes (8,1 % y 14,5 %). Las señales se dan en valores
  tranquilos y en tendencia; los saltos de un día, en un sentido y en otro, se dan sobre
  todo en valores muy movidos y castigados, que la puntuación deja fuera.
- El motivo de descarte más frecuente entre las subidas fuertes es estar bajo la media
  de 200 sesiones. Lo descartado por eso sube con fuerza más a menudo que un día
  cualquiera (8,5 % frente a 6,4 %), pero también cae con fuerza más a menudo (8,2 %
  frente a 6,0 %): la proporción es la de cualquier día y el movimiento medio del día
  siguiente no es mejor. Con lo que se sabe la víspera, esas subidas no se distinguen
  de las caídas.
- Ningún motivo de descarte deja fuera claramente más subidas que caídas de lo normal:
  el que más, «le faltaba la tendencia alcista», queda en 1,1 veces la proporción de un
  día cualquiera, y la app marca «a revisar» a partir de 1,2. Los que mejor movimiento
  medio tienen al día siguiente son sobrecompra y vela bajista en la bolsa española
  (+0,10 % frente a +0,04 % de un día cualquiera): es una diferencia pequeña, a un día
  vista y sin descontar que los valores se mueven juntos; la estrategia opera a varias
  semanas, así que por sí sola no justifica cambiar los pesos.
- Tampoco es rentable perseguirlas: comprar las subidas fuertes con volumen da de media
  −0,34 % a −0,49 % por operación en la bolsa española (según la pasada) y +0,93 % en el
  Nasdaq (se mide cada día en el repaso del histórico).
- Primer repaso con datos reales (sesión del lunes 14 de diciembre, en la prueba, con una
  cartera recién creada): en la bolsa española subieron
  con fuerza 5 valores; 4 descartados por puntuación (3 por estar bajo su media de 200 y
  1 por poco, con 4,0 puntos de 4,5) y 1 que no se analiza por precio. Ese mismo día, de
  lo descartado cayeron con fuerza 5. En el Nasdaq, 2 subidas fuertes descartadas y 15
  caídas fuertes entre lo descartado.

Reservas: solo se repasan los valores que la app sigue (los que no están en su lista
no los ve); los que no tienen la vela de esa sesión se cuentan aparte; el repaso se
hace con el cierre que da Yahoo unos minutos después de cerrar; y «subida fuerte» es el
cierre frente al cierre anterior, no el máximo del día.

