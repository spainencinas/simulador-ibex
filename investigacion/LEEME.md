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
- `[pantallas]` (junto a `[analizar]`, para que no se compile ni se publique, o junto a
  `[ensayo]`): dibuja las pantallas de `app/test_pantallas` con las fuentes de verdad y
  deja las imágenes en la rama `pantallas-output`. Sirve para ver una pantalla nueva
  antes de publicarla, ya que aquí no hay móvil donde probarla. Las letras que pinta un
  `CustomPainter` no heredan la fuente: hay que pasársela (`GraficoPrecio` lo hace).
- `[podcasts]`: ejecuta `recoger_podcasts.py` (listas de Apple Podcasts, búsquedas y
  canales) y deja en la rama `podcasts-output` los episodios cifrados con `publica.pem`
  (títulos y notas: no se publican en claro) y, en claro, `canales.tsv` con las cifras
  de cada canal.
- `[analizar]` e `[investigacion]` escriben en la misma rama (`investigacion-output`):
  no van juntos en un mismo commit.
- Rama `desarrollo`: para trabajar en lo siguiente sin tocar `main`, que así se puede
  publicar en cualquier momento. En ella funcionan `[analizar]`, `[pantallas]`,
  `[investigacion]` y `[ensayo]`; sin `[ensayo]` no se compila, y desde `desarrollo` no
  se publica nunca (los pasos que publican exigen la rama `main`).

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

## Podcasts de bolsa (versión 0.7.7)

Petición: que la app analice los podcasts de economía (como El Club de Inversión), los
españoles y, para el Nasdaq, los de Estados Unidos; a diario y remontándose al menos 20
años «para coger información de cómo debe actuar»; que una vez al mes revise qué
podcasts nuevos hay; y que lo haga la propia app, no una IA desde fuera.

### Qué archivo hay (`recoger_podcasts.py`, trabajo `[podcasts]`, 17/12/2026)

- Candidatos: las listas de Apple Podcasts de Inversión (género 1412) y Noticias de
  negocios (1490) de España y de Estados Unidos (100 primeros de cada una), diez
  búsquedas por país y uno puesto a mano (El Club de Inversión). 731 canales; 712
  leídos (18 no respondieron); 371.881 episodios, con título, notas, fecha y duración.
- Veinte años de podcasts de bolsa no existen. En las listas de España hay 201.688
  episodios desde marzo de 2009, pero 36 son de 2009, 3.036 de 2016, 8.046 de 2019 y
  40.391 de 2026. En las de Estados Unidos, 170.193 desde 2006: 26 de 2006, 264 de 2007,
  1.515 de 2016 y 39.664 de 2026. Los canales de programas de radio solo guardan los
  últimos 500 episodios. En la práctica el archivo útil empieza hacia 2016-2018.
- Solo se lee el texto que publica cada episodio (título y notas). El audio no: la
  transcripción que cuelga el propio podcast (`podcast:transcript`) solo la llevan
  27.765 de los 201.688 episodios de las listas españolas y 18.718 de los 170.193 de las
  de Estados Unidos.

### Qué valores nombran (`menciones_podcasts.py`)

- De las notas se quita lo que el podcast repite de un episodio a otro (enlaces a redes,
  avisos legales, patrocinios: el 34 % de las frases) y los nombres de las plataformas
  donde se escucha («en Apple Podcasts», «síguenos en Instagram»), que no son hablar de
  esas empresas. Las empresas se buscan con el mismo `Vigilante` de las noticias.
- 338.293 episodios en español o en inglés de 636 canales; 54.646 (16,2 %) nombran algún
  valor de los que sigue la app; 19.386, en el título.

### Qué hizo el valor después (`estudio_podcasts.py`)

Un caso por podcast, valor y sesión (la primera que cierra con el episodio ya
publicado): 71.475, del 13/10/2006 al 14/12/2026, de 142 valores (quitados los 18
canales que salen con dos fichas en Apple). Se mide lo que hizo el valor frente a su
índice menos lo que ese valor hacía de media frente al índice ese año; el margen es el
error típico agrupando por meses. Se excluyen las 62 sesiones de alrededor de un salto
diario de más del 60 % (datos rotos: salía una media absurda por DIA) y se recortan las
colas al 0,5 %.

| Exceso sobre lo normal del valor (%) | Casos | 20 sesiones antes | +1 | +5 | +20 | +60 | A favor a 20 |
|---|---|---|---|---|---|---|---|
| Valores españoles, podcasts en español | 15.221 | +0,57 ±0,23 | −0,01 ±0,02 | −0,03 ±0,05 | −0,15 ±0,17 | −0,21 ±0,38 | 48 % |
| Nasdaq, podcasts en inglés | 46.529 | +1,29 ±0,47 | −0,07 ±0,03 | −0,13 ±0,11 | −0,32 ±0,25 | −0,61 ±0,53 | 47 % |
| Nasdaq, podcasts en español | 8.796 | +1,37 ±0,63 | −0,15 ±0,05 | −0,38 ±0,13 | −0,84 ±0,30 | −1,50 ±0,60 | 45 % |

- Los podcasts hablan de lo que ya ha subido (columna «antes»). Después de nombrarlo, el
  valor no lo hace mejor que de costumbre; más bien algo peor, y solo en el Nasdaq
  nombrado en español la diferencia se sale del margen.
- No cambia por salir en el título o solo en las notas, por el tono del título ni por
  cuántos podcasts lo nombran el mismo día. Por años no hay nada constante. Ningún
  podcast suelto tiene un resultado positivo fiable: los que destacan son los que cabe
  esperar por azar al mirar cientos.
- Conclusión: que un podcast nombre un valor no sirve de señal de compra. La app enseña
  y mide las menciones; no compra por ellas.

### Qué hace la app (`app/lib/noticias/podcasts.dart`, `podcasts_lista.dart`, `ui/podcasts.dart`, `Motor._escuchar`)

- Lista de partida: 48 podcasts (22 en español, 26 en inglés): de los que siguen
  publicando, los que más han nombrado valores seguidos en los últimos doce meses, más
  El Club de Inversión, que se pidió por su nombre. Cada uno lleva lo medido en su
  archivo (casos, media a 20 sesiones y veces a favor), que la app enseña.
- Lectura: al final de cada ciclo, hasta 12 canales (los que llevan más tiempo sin
  leerse; los diarios cada 8 horas y el resto cada 24). Un canal trae todo su archivo
  (el mayor pesa 28 MB): la descarga se corta a los 120 KB de texto y se entiende el XML
  aunque llegue a medias, quedándose con los episodios enteros. Con `If-None-Match` y
  `If-Modified-Since`, si no hay nada nuevo el servidor no envía nada.
- De cada episodio de los últimos 4 días: valores del título y de las notas (sin lo
  repetido). Se apunta una mención por podcast, valor y sesión, y a las 5 y a las 20
  sesiones se mide el mismo exceso del estudio (aquí lo normal del valor es su media de
  las 250 sesiones anteriores, que es lo que hay en el móvil). Cada podcast, cada bolsa
  y el total van teniendo su historial, a la vista.
- Aviso cuando un episodio nuevo nombra un valor que está en la cartera o tiene orden
  (una vez al día por valor). No se compra ni se vende por ello.
- Revisión mensual (`Escucha._revisar`), la primera nada más instalar: las cuatro
  listas de Apple; las fichas que no estaban entre las 731 revisadas aquí, ni
  descartadas en los últimos 90 días, ni seguidas ya (hasta 40, de cuatro en cuatro por
  ciclo). Se empieza a seguir un podcast si su canal está en español o en inglés, ha
  publicado al menos dos episodios en 30 días, no saca 30 episodios en día y medio y
  habla de varios de los valores seguidos: en español, al menos 3 episodios recientes,
  el 15 % de ellos y 3 valores distintos; en inglés, 4 episodios, el 20 % y 6 valores
  distintos. Seis nuevos por revisión como mucho y 24 a la vez; los que encontró la app
  y llevan 60 días sin publicar se dejan de seguir. Si Apple no contesta, se reintenta
  al día siguiente.
- Por qué se pide variedad: con solo «3 episodios y el 15 %», de los 409 podcasts
  activos de las listas pasaban 138, entre ellos los de un solo tema (transporte de
  mercancías, criptomonedas, marketing) que nombran casi siempre a la misma empresa; en
  el primer ensayo la app empezó a seguir dos así. Con la regla de ahora pasan 84 (21
  en español y 63 en inglés), que son los de bolsa; de los 48 de la lista de partida la
  cumplen 37 (los otros 11 están por su archivo o porque se pidieron).

### Prueba con la red de verdad (`app/test_red/podcasts_test.dart`, 17/12/2026)

- Los 48 canales responden al lector de la app y se entienden cortados a 120 KB: de 8 a
  40 episodios cada uno; 5 (semanales) sin episodios de los últimos 4 días.
- El ciclo los lee todos en cuatro pasadas de 12 (alrededor de 1 a 3 segundos cada una
  desde GitHub): 281 episodios de 4 días, 205 menciones apuntadas, 180 KB guardados.
- Datos: 48 lecturas ocupan 1.205 KB por la red para 6.765 KB de texto (25 KB de media
  por lectura; solo un canal va sin comprimir). Al volver a leer 12 canales, 11
  contestaron «sin cambios» sin enviar nada. Con 33 podcasts diarios a tres lecturas y
  15 a una, son como mucho unos 3 MB al día.
- Datos, repetido: 1.216 KB por la red para 6.878 KB de texto; al volver a leer 12
  canales, los 12 contestaron «sin cambios».
- La revisión mensual: en las listas de ese día había 7 fichas con canal que no estaban
  entre las 731. Con la regla floja la app empezó a seguir 2; con la de ahora, ninguna
  (las 7 nombran poco o siempre lo mismo).

### Escuchar el audio

No está hecho. La app, en el móvil y sin servicios de fuera, puede leer el texto de
cada episodio, no escucharlo. Convertir el audio en texto pide un modelo de
reconocimiento de voz: o un servicio de pago (del orden de 0,04 a 0,36 dólares por hora
de audio según el proveedor, a finales de 2026:
[AssemblyAI](https://assemblyai.com/blog/speech-to-text-api-pricing),
[Startupik](https://startupik.com/speech-to-text-api-pricing-2026/),
[Rework](https://resources.rework.com/tools/ai-data-infra/deepgram-vs-assemblyai-vs-whisper))
o un servidor propio; son decenas de horas de audio al día. Queda a decisión del
usuario; con lo medido arriba no hay indicio de que fuera a dar una señal aprovechable.

## La operación dibujada en la ficha (versión 0.7.7)

Petición: que al entrar en una posición abierta se vean la entrada, el stop modificado
y la salida, y que se vea sobre el gráfico cómo está trabajando.

- `app/lib/ui/operacion.dart`: tarjeta «Esta operación» con la entrada (precio y
  fecha), el precio de ahora y el resultado; el stop inicial, el stop modificado y el
  objetivo (la salida prevista), cada uno con lo que ganaría o perdería la operación
  vendiendo ahí, con comisiones; las sesiones que lleva y las que quedan; cada subida
  del stop con su fecha; y con qué cierre volvería a subir
  (`cierreParaSubirElStop`, en `estrategia.dart`: el primer cierre con el que
  `stopDeSeguimiento` lo mueve, redondeado hacia arriba al céntimo).
- `app/lib/ui/grafico.dart`: con una operación, el gráfico pasa de la línea de cierres
  del último año a las velas del tramo de la operación (desde unas 30 sesiones antes de
  la compra), con un hueco a la derecha para las próximas sesiones. Encima: un punto en
  la compra, el stop como una escalera que solo sube (cada escalón, al cierre de la
  sesión en que se subió), el stop inicial en puntos, el objetivo, la zona de lo que
  puede ganar, la de lo que arriesga y la de lo que el stop ya asegura, y el fin del
  plazo si cae cerca. Las etiquetas del margen se separan solas si coinciden.
- Lo mismo para las operaciones cerradas (botón «Verla en el gráfico» en Historial y en
  Simulaciones): hasta unas sesiones después de la venta, con el punto de la venta y
  los niveles en tenue después, para ver qué habría pasado.
- Tropiezo: una función genérica como `math.max` puesta de operando de una resta entre
  enteros se infiere como `num` y no compila al pasarla donde se espera un `int`; con
  el tipo de la variable a la vista, sí.
- Las pantallas se revisaron en imagen (`app/test_pantallas/operacion_pantalla_test.dart`
  y `podcasts_pantalla_test.dart`, con precios y episodios inventados), no en un móvil.

## Aviso de entrada con lo invertido (versión 0.7.8)

Petición: que cuando el simulador entre en un valor lo diga, con la cantidad invertida en
ese momento y el resultado del valor.

- `Motor._avisarEntrada`: un solo aviso para las cinco formas de entrar («He entrado en
  X», con «al momento», «a mitad de sesión», «por subida fuerte» o «por una noticia»
  entre paréntesis). El texto (`textoDeEntrada`) dice las acciones y el precio, lo
  invertido en el valor, cómo va (ya con comisiones) y lo invertido en toda la cartera.
- `resumenDeCartera` abre el aviso de cada cierre; el aviso de venta dice sobre cuánto
  invertido es el resultado y lo que queda invertido.
- En Hoy: «Invertido ahora» en la cabecera, la tarjeta de entradas recientes y, en cada
  operación, lo invertido, lo que vale y el resultado.

## Cómo salen las compras según esté la bolsa (20/12/2026)

Pregunta de fondo: por qué en estas semanas solo salen pérdidas. `medirSalidas` separa
ahora el resultado de las señales (con la forma de salir del momento) según el índice
esté por encima o por debajo de su media de 200 sesiones y más alto o más bajo que 20
sesiones antes (clave `entornos`). Con las reglas iniciales y la salida de la 0.7.7,
desde 2005 (20.412 señales en la bolsa española y 11.297 en el Nasdaq):

| Entorno al dar la señal | Bolsa española | Nasdaq |
|---|---|---|
| Índice sobre su media de 200 | +0,31 % (±0,06) · 18.874 casos | +0,63 % (±0,09) · 10.984 |
| Índice bajo su media de 200 | +0,16 % (±0,21) · 1.538 | +0,40 % (±0,52) · 313 |
| Índice más alto que hace un mes | +0,25 % (±0,07) · 14.192 | +0,63 % (±0,10) · 8.575 |
| Índice más bajo que hace un mes | +0,42 % (±0,11) · 6.220 | +0,62 % (±0,18) · 2.722 |
| Bajo la media y cayendo | +0,26 % (±0,29) · 868 | +0,13 % (±0,77) · 172 |

- No hay una diferencia que se sostenga: con el índice bajo su media sale algo menos,
  pero dentro del margen de error (son pocos casos: las reglas iniciales ya penalizan
  comprar ahí). Desde 2016, bajo la media: −0,05 % y +0,16 %. No da para una regla de
  «no comprar con la bolsa bajista» mejor que la penalización que ya hay.
- Lo que sí se ve por años (misma medición): el resultado medio por operación es
  negativo en muchos de ellos (bolsa española: 2007, 2009-2011, 2014, 2015, 2018,
  2021-2023; en 2026, −0,01 %; Nasdaq 2026, −0,56 %) y el total sale positivo por unos
  pocos años muy buenos (2005, 2006, 2012, 2013, 2016, 2025). Ganan 4 de cada 10
  operaciones: tres pérdidas seguidas al empezar pasan casi 1 vez de cada 4.
- Sin el 1 % de operaciones mejores, la media de la bolsa española queda en −0,07 %
  (+0,23 % en el Nasdaq): el resultado depende de no cortar las pocas que suben mucho.
  De ahí lo siguiente.

## Objetivo que sube con el valor y stop que acelera (versión 0.7.8)

Petición: subir más el stop cuando el valor sube y, mientras la estimación sea que
sigue con buen ritmo, seguir subiendo el precio de venta y el stop.

### Banco de pruebas local (`investigacion/salidas/`)

Para probar muchas reglas sin esperar a GitHub en cada una:

- `app/test_red/senales_test.dart` (`[investigacion] prueba=senales`) exporta cada señal
  del histórico tal como la da la app (valor, fechas, entrada, stop, objetivo y el
  resultado con la salida vigente) y la puntuación diaria de cada valor. Salen cifradas
  (carpeta `RESERVADO` del trabajo de investigación: llevan precios de Yahoo); en claro,
  solo recuentos. `[datos]` exporta además petróleo (BZ=F, CL=F), tipos (^TNX, ^IRX),
  oro, gas, dólar y criptomonedas.
- `seguir.c` + `sim.py` repiten en local el seguimiento de `medirSalidas` (compilar con
  `gcc -O3 -march=native -shared -fPIC -o libseguir.so seguir.c -lm`). `validar.py`:
  con la salida de la 0.7.7 da lo mismo que la app en 20.407 de 20.412 operaciones
  españolas y en 11.296 de 11.297 del Nasdaq (el resto, velas que cambian entre dos
  descargas). `reglas.py` repite las funciones de `estrategia.dart` para calcular lo
  que tienen que dar las pruebas.

### Lo medido (resultado medio por operación, %, ya con comisiones)

Referencia, la salida de la 0.7.6-0.7.7 (stop a la mitad de la subida, objetivo fijo en
4R, 40 sesiones): +0,30 % y +0,62 %; frente al índice en los mismos días, −0,04 y −0,23.

| Cambio (lo demás, igual que la referencia) | Bolsa española | Nasdaq |
|---|---|---|
| Stop a 0,6 desde 1R | +0,27 (−0,03 ± 0,01) | +0,58 (−0,05 ± 0,01) |
| Stop a 0,75 desde 1R | +0,22 (−0,08 ± 0,01) | +0,52 (−0,11 ± 0,02) |
| Stop a la par desde 1R | +0,14 (−0,15 ± 0,02) | +0,43 (−0,20 ± 0,03) |
| Objetivo 6R, 60 sesiones | +0,54 (+0,25 ± 0,03) | +0,92 (+0,30 ± 0,04) |
| Sin objetivo, 120 sesiones | +0,79 (+0,51 ± 0,06) | +1,43 (+0,84 ± 0,09) |
| Solo objetivo móvil (plazo fijo) | +0,37 (+0,08 ± 0,02) | +0,72 (+0,09 ± 0,03) |
| Solo seguir pasado el plazo si gana (objetivo fijo) | +0,46 (+0,17 ± 0,02) | +0,79 (+0,17 ± 0,03) |
| **Objetivo móvil + seguir si gana + stop 0,75 desde 4R (0.7.8)** | **+0,78 (+0,50 ± 0,05)** | **+1,26 (+0,64 ± 0,08)** |
| Lo mismo sin acelerar el stop | +0,80 | +1,37 |
| Lo mismo con el stop a 0,75 desde 1R | +0,47 | +0,83 |
| Lo mismo sin mover el stop | +2,05 | +2,99 |

- Subir el stop más deprisa resta siempre, tanto más cuanto antes se empieza. Con las
  reglas nuevas, acelerarlo desde 4R cuesta 0,03 ± 0,02 y 0,13 ± 0,04 puntos; desde 3R,
  0,05 y 0,20; desde 1R, lo de la tabla. Se deja desde 4R (afecta al 6 % de las
  operaciones, las que más han subido): es donde menos cuesta atender la petición.
- Lo que más cambia es dejar correr: que el objetivo se aleje mientras el valor sigue
  con ritmo y no vender por plazo lo que va ganando. La regla elegida mejora en las dos
  mitades del periodo (bolsa española +1,16 y +0,51; antes +0,29 y +0,30; Nasdaq +0,41
  y +1,91; antes +0,26 y +0,90), frente al índice en los mismos días pasa a +0,28 y
  +0,10, y por sesión dentro rinde más (0,030 % y 0,051 %; antes 0,016 % y 0,036 %).
  Por años mejora a la referencia en 13 de 22 (bolsa española) y 16 de 22 (Nasdaq): en
  los años malos queda parecido o algo peor y en los buenos, bastante mejor.
- Cómo decidir que «sigue con buen ritmo» casi no cambia el resultado (cierre sobre la
  media de 14 con la media subiendo, mejor cierre reciente, puntuación de compra...):
  cerca del objetivo el valor siempre va fuerte. Se usa la más fácil de explicar.
- Margen del objetivo: 1R +0,59/+1,00; 2R +0,75/+1,24; 3R +0,79/+1,34; 4R +0,83/+1,33.
  En escalones de medio R sale igual que continuo y avisa menos. Tope de sesiones: 80
  +0,62/+1,09; 120 +0,75/+1,24; 250 +0,87/+1,51 (se deja en 120).
- Acercar el stop cuando el valor pierde el ritmo, resta (−0,03 a −0,17 y −0,11 a
  −0,26). No mover nada antes de ganar 1R daría +0,10 y +0,20 más; se mantiene la mitad
  de la subida, que fue la petición de la 0.7.6.
- Reservas de siempre, aquí más: las reglas nuevas ganan por la cola (bolsa española:
  sin el 1 % de operaciones mejores la media queda en +0,03 %; Nasdaq, +0,41 %), los
  valores son los que cotizan hoy y más sesiones dentro es más exposición a un mercado
  que en el periodo subió. «Sin mover el stop» es lo que más da y lo que más se
  aprovecha de eso: solo gana 1 de cada 5 operaciones y tiene 43 sesiones de media.

### Comprobado con el código de la app

- `medirSalidas` de la app con las mismas cuatro formas (20/12/2026, `prueba=senales` y
  la prueba con datos reales del ensayo): ahora +0,77 % y +1,25 %; antes +0,30 % y
  +0,62 %; sin mover el stop +2,05 % y +2,98 %; subiéndolo más +0,47 % y +0,82 %. Lo
  mismo que en local, a la centésima.
- Repaso con cartera (orientativo: cambia de una pasada a otra), con las reglas nuevas:
  bolsa española +4,7 % al año (índice +3,4 %), caída máxima −28 %, 34 % de aciertos,
  0,43 % de media al mes y 4 meses de 263 por encima del 10 %; Nasdaq +7,0 % al año
  (índice +13,9 %), caída máxima −26 %, 40 % de aciertos, 0,64 % al mes y 3 meses de
  263 por encima del 10 %. Con la 0.7.7: +1,7 % (caída máxima −70 %) y +5,5 %.
- Con velas reales (posiciones de prueba compradas 12 sesiones antes): el objetivo de
  dos de ellas subió un escalón y las copias «compradas de verdad» dieron sus alarmas
  (una de venta al tocar el stop subido y dos de subir el stop) sin cerrarse solas.

### En la app

- `estrategia.dart`: `Riesgo.stopDesde2`/`stopRitmo2` (4R y 0,75), `objetivoMargen`
  (3R), `objetivoPaso` (0,5R), `sesionesTope` (120); `sigueConRitmo`, `nivelDeObjetivo`
  y `revisarAlCierre`, que es la revisión de cada cierre (plazo, objetivo, stop) y la
  usan igual el motor, el repaso con cartera y `medirEntradas`.
- `Posicion.objetivo` ya no es fijo: `objetivoInicial`, `cambiosObjetivo` y
  `objetivoMovil` (las compras por señal técnica; las abiertas con la 0.7.6 o la 0.7.7
  pasan a serlo; subidas fuertes y noticias, no: no se han medido). Avisos: «Subo el
  stop y el objetivo de X» y «Mantengo X pasado el plazo».
- `variantesDeStop` (lo que la app mide cada día y enseña en Aprender): `ahora`, `antes`
  (0.7.6-0.7.7), `fijo` y `pegado` (0,75 desde 1R), las dos últimas con el objetivo y el
  plazo de ahora. `versionDeReglas` = 3 para que el repaso se rehaga.

## Compradas por mí y alarmas fuertes (versión 0.7.8)

Petición: un botón para pasar a «comprados» los valores que la app marca como
interesantes y, desde ahí, alarmas muy fuertes para comprar, vender o ajustar el stop.

- `Cartera.reales` (posiciones con `real: true` y `precioReal`), `operacionesReales` y
  `vigiladas` (órdenes con la alarma de compra pedida). `Motor.marcarComprada` copia el
  plan de la operación del simulador si la hay (misma entrada de referencia, stop,
  objetivo y sesiones; el coste y las acciones, los del usuario); con solo la orden usa
  su stop y pone el objetivo a 4R del precio pagado; sin nada, stop a 2 ATR.
- `_gestionarPosiciones(reales: true)`: las mismas reglas, pero cuando toca vender no
  cierra: apunta motivo, precio y sesión en la posición y crea un aviso de tipo
  `alarma` («VENDE X: ha tocado el stop»); lo recuerda una vez al día hasta que se
  marca vendida (`marcarVendida`) o se deja de seguir. Las subidas de stop y de
  objetivo también son alarmas («SUBE EL STOP de X a…»). La alarma de compra
  («COMPRA X») suena cuando el simulador entra en un valor vigilado.
- `servicios/notificaciones.dart`: canal `alarmas_v1` con importancia máxima, sonido de
  alarma del sistema por el canal de alarmas, vibración larga y, de 8:00 a 22:30,
  insistente durante un minuto; debajo queda el aviso normal. No se ha probado en un
  móvil de verdad: si el canal falla, queda el aviso normal.
- Límites que la app dice en pantalla: no es una recomendación, no compra ni vende, y
  la alarma depende del análisis de cada 20 minutos (Android puede retrasarlo): no
  sustituye a un stop puesto en el bróker. El resultado de las compradas de verdad no
  incluye las comisiones del bróker del usuario.

## Repaso de escenarios antes de comprar (versión 0.7.8)

Petición: que, cuando la app estime que hay que comprar, repase cómo puede salir en
distintos escenarios (una guerra, un cambio de presidente o de gobierno, una subida del
petróleo...).

Lo que se puede hacer con rigor en el móvil es mirar qué hizo ese valor las otras veces
que pasó algo así (`app/lib/analisis/escenarios.dart`):

- Escenarios con fecha, de una lista: guerras y ataques (11-S, Irak 2003, Ucrania 2022,
  Gaza 2023, Israel-Irán 2025 y la guerra de Estados Unidos e Israel con Irán, que
  empezó el fin de semana del 28 de febrero de 2026) y cambios de gobierno (España:
  elecciones de 2004 y 2011, moción de censura de 2018 y elecciones del 29 de noviembre
  de 2026; Estados Unidos: elecciones de 2000, 2008, 2016, 2020 y 2024). Se mide del
  último cierre anterior al suceso a 20 sesiones después. Si el suceso es de hace menos
  de 30 días, el escenario sale como «se está dando ahora».
- Escenarios medibles con precios: tramos de 20 sesiones, sin solaparse, en los que el
  Brent sube un 15 % o más (45 desde 2007), el índice de la bolsa cae un 10 % o más o
  el tipo del bono de Estados Unidos a 10 años sube medio punto o más. Se mide lo que
  hizo el valor en ese mismo tramo. «Se está dando ahora» = las últimas 20 sesiones lo
  cumplen. La app descarga para esto el Brent (`BZ=F`) y el bono (`^TNX`).
- De cada escenario: casos en los que el valor cotizaba, lo que hizo de media, lo que
  hizo su índice, en cuántos subió, el peor y en cuántos el mínimo del tramo habría
  hecho saltar un stop a la distancia del de la operación.
- Se hace al poner cada orden de compra (se guarda con ella y se resume en su aviso) y,
  a petición, en la ficha de cualquier valor. No cambia la decisión de comprar: informa.
  No se ha medido que evitar las compras con un escenario adverso «en marcha» mejore el
  resultado.

Comprobado: `investigacion/escenarios/ref.py` hace lo mismo en Python con el histórico
exportado y `app/test_red/escenarios_test.dart` (`prueba=escenarios`) lo hace con el
código de la app y datos recién bajados: los seis valores probados dan lo mismo en los
cinco escenarios (20/12/2026). Por ejemplo, con el Brent subiendo un 15 % o más (45
casos): Repsol +9,8 % de media (IBEX +2,8 %), Santander +5,5 %, IAG +4,2 % (31 casos),
Inditex +2,4 %; con el IBEX cayendo un 10 % o más (35 casos): Santander −15,3 %, Repsol
−9,7 %, Inditex −6,1 %, y el stop habría saltado casi siempre.

Límites: pocos casos en los escenarios con fecha (seis guerras, tres o cuatro cambios
de gobierno, menos si el valor es reciente); lo que pasó en esas 20 sesiones no fue
solo por el suceso; y es historia, no pronóstico. Las fechas de 2026 salen de la
prensa: [guerra con Irán](https://www.montevideo.com.uy/Noticias/Petroleo-sube-un-55-a-nivel-global-tras-el-primer-mes-de-la-guerra-en-Medio-Oriente-uc957409),
[elecciones del 29 de noviembre](https://www.rtvcnoticias.com/internacional/partido-popular-gano-las-elecciones-generales-en-espana).

## Vídeos de YouTube (versión 0.7.9)

Se pidió (20/12/2026) que la app revisara también los vídeos de YouTube de gente de
economía, «tipo Nico Cabrera y Fran de Olza». Al día siguiente se aclaró que la app
solo sigue acciones (no criptomonedas), así que de esos canales la app saca lo que
digan de las empresas que sigue. El análisis «on-chain» que se había pedido a la vez
queda fuera por lo mismo: es de criptomonedas.

### Cómo se lee un canal

- Cada canal de YouTube tiene un canal público de novedades (Atom):
  `https://www.youtube.com/feeds/videos.xml?channel_id=UC…`, con sus 15 últimos vídeos
  (también los cortos y los directos): título, enlace, fecha y descripción. No hace
  falta cuenta ni clave. Pesa entre 16 y 84 KB; no admite «sin cambios»
  (`If-None-Match`), dice que vale 15 minutos (`max-age=900`).
- La app lee solo eso. No ve el vídeo ni oye lo que se dice en él, no lee comentarios y
  no usa el buscador de YouTube. El identificador de cada canal (`UC…`) va en la lista
  de la app: se sacó una vez, desde GitHub, de la página de cada canal (el enlace a sus
  novedades que anuncia la propia página). La app no abre esas páginas.
- El lector es el de los podcasts (`interpretarPodcast`), que ya entendía Atom; se le
  añadió leer la descripción, que YouTube pone dentro de `<media:group>`. Lo que se
  repite en todas las descripciones de un canal (redes, patrocinios, avisos) se quita
  igual que en los podcasts, y «YouTube», «Instagram» o «Apple Podcasts» no cuentan
  como hablar de Alphabet, Meta o Apple.

### De quién es cada canal

Hay canales que llevan el nombre de gente conocida sin ser suyos, o sin que se pueda
saber de quién son. En la búsqueda salieron, entre otros: con el nombre de usuario
`@XTBEspana`, un canal que no es el del bróker (el suyo es
[`@xtbes`](https://www.youtube.com/channel/UCvOJuZVrABFHxz4VttghTKA)); con el nombre de
José Luis Cava, al menos otros dos canales además del suyo
([`@JoseLuisCavatv`](https://www.youtube.com/@JoseLuisCavatv)); y con el de Fran De
Olza, al menos otros tres además de
[`@frandeolza`](https://www.youtube.com/@frandeolza), cuya descripción avisa de los
perfiles falsos. Por eso:

- No se añade ningún canal sin comprobar a mano que el nombre de usuario, el nombre
  que da el canal de novedades y lo que publica cuadran. De los dos que se pidieron:
  [Nico Cabrera](https://www.youtube.com/@nicocabrera) (su canal se describe como de
  criptomonedas, inversiones y finanzas personales) y
  [Fran De Olza](https://www.youtube.com/@frandeolza).
- Quedaron fuera los que no se pudieron comprobar (por ejemplo, el canal de Expansión:
  con ese nombre hay uno de España y otro de México), los que llevan meses sin publicar
  y los de bancos que se nombran a sí mismos en cada vídeo.
- La app no busca canales nuevos por su cuenta, como hace con los podcasts: no se ha
  encontrado una lista pública de canales por tema que se pueda leer sin cuenta, y una
  regla automática no distingue un canal de su imitación.

### La lista (`app/lib/noticias/videos_lista.dart`)

40 canales: 22 en español y 18 en inglés. Los dos pedidos; analistas y divulgadores
(José Luis Cava, Pablo Gil, Arte de invertir, Héctor Chamizo, Bolsa General, Alberto
García Sesma, Gregorio Hernández, Javier Alfayate, Josef Ajram, Juan Ramón Rallo,
VisualEconomik, Value School, El Club de Inversión); medios y casas de análisis
(Negocios TV, Estrategias de inversión, Rankia, BolsamaniaTV, XTB España, elEconomista,
Finect); y en inglés CNBC Television, CNBC, Yahoo Finance, Bloomberg Television, Schwab
Network, Investor's Business Daily, The Motley Fool, Benzinga, TheStreet, Morningstar,
Meet Kevin, The Compound, Amit Kukreja, Tom Nash, Everything Money, Ticker Symbol: YOU,
Financial Education y Patrick Boyle. Los que publican casi a diario se leen cada 8
horas y el resto cada 24.

### El servidor de novedades falla a menudo

Lo más llamativo de las pruebas (`app/test_red/youtube_test.dart`, `prueba=youtube`,
desde GitHub, el 21/12/2026 entre las 06:10 y las 07:25 UTC): el servidor contesta
«503» a la mayoría de las peticiones, sin que dependa del canal, y a ratos a casi
todas.

- Primera prueba (06:10 UTC), una petición por canal: contestaron bien 17 de 54.
- Segunda (06:20), 101 canales en cinco pasadas (cada pasada vuelve a pedir los que
  fallaron, con 20 a 90 segundos entre una y otra): 29 de 101, 30 de 72, 14 de 42, 9
  de 28 y 8 de 19. En total 262 peticiones y 90 leídas: falló el 66 %.
- Tercera (06:40), ya con el código de la app (tres intentos por canal, con 2 y 4
  segundos de espera) sobre los 39 canales de la lista de ese momento: 17 de 39 en la
  primera pasada, 13 de 22 en la segunda, 3 de 9 y 0 de 6. De 183 peticiones fallaron
  150 (el 82 %); quedaron leídos 33 de 39.
- Cuarta (06:55), con los 40 de la lista definitiva: 12 de 40, 3 de 28, 6 de 25 y 4 de
  19. De 303 peticiones fallaron 278 (el 92 %); quedaron leídos 25 de 40.
- Quinta (07:08): 23 de 40, 6 de 17, 5 de 11 y 2 de 6. Fallaron 132 de 168 (el 79 %);
  leídos 36 de 40.
- Sexta (07:13), nueve pasadas seguidas: 11 de 40, 7 de 29, 11 de 22, 1 de 11, 1 de 10,
  0 de 9, 2 de 9, 0 de 7 y 0 de 7. Fallaron 359 de 392 (el 92 %); leídos 33 de 40.
- Entre las cuatro pruebas hechas con el código de la app, los 40 canales de la lista
  se han leído al menos una vez, y el nombre que da YouTube es el esperado en todos. De
  1.046 peticiones fallaron 919 (el 88 %).
- Pedir las mismas novedades por la lista de subidas del canal (`playlist_id=UU…`)
  falla igual: 6 de 24.

No es cosa de esta app: desde diciembre de 2025 hay avisos de que ese servidor de
YouTube falla a ratos, con errores 404 y 500, y de que va por horas del día
([foro de Google para desarrolladores](https://discuss.ai.google.dev/t/youtube-rss-feed-endpoint-returns-404-errors/113379),
[foro de n8n](https://community.n8n.io/t/youtube-rss-feed-endpoint-returns-404-errors/241692),
[WP RSS Aggregator](https://finder.wprssaggregator.com/rss-feeds/platform/youtube)).

Por eso la app:

- pide cada canal hasta tres veces (`intentosDeVideo`) y, si no sale, lo vuelve a
  intentar al cuarto de hora (`Escucha.reintentoDeVideo`; un podcast espera una hora);
- lee en cada ciclo hasta 12 canales de YouTube además de los 12 podcasts
  (`Escucha.videosPorCiclo`), para que los reintentos de unos no quiten el sitio a los
  otros;
- enseña en la vista cuándo leyó cada canal y, si falló, por qué.

Con un fallo del 80 al 90 % cada canal necesita varios ciclos: los vídeos pueden tardar
horas en aparecer. No se ha podido probar desde un móvil en España: puede que allí
falle menos (o más) que desde GitHub, y tampoco se ha comprobado que el canal de
novedades no pida el consentimiento de cookies que sí piden las páginas de YouTube en
Europa.

### Qué entiende (tercera prueba, 495 vídeos de 33 canales)

- 139 vídeos (el 28 %) nombran algún valor de los que sigue la app: 67 en el título y
  96 en la descripción. Lo más nombrado, con diferencia, Nvidia (en 19 canales);
  después Alphabet, AMD, Micron, Amazon y Apple.
- 27 de los 33 canales nombraban algún valor en sus 15 últimos vídeos. Los seis que
  no: Fran De Olza (criptomonedas), José Luis Cava y Héctor Chamizo (índices, oro,
  economía), Josef Ajram (cortos sin descripción), elEconomista y CNBC Television.
  Nico Cabrera se leyó en las pruebas siguientes: tampoco nombraba ninguno en sus 15
  últimos vídeos. Es decir, de los dos canales pedidos, hoy no saldría ninguna mención.
- Algunos vídeos nombran muchos valores a la vez (hasta 17, en los repasos semanales
  del IBEX): cuentan como una mención de cada uno. 356 de los 495 no nombran ninguno.
- Los títulos y las descripciones de esa prueba no están en el repositorio: salieron
  cifrados y se revisaron a mano.

### Qué hace la app

- Vista «Vídeos» en la pestaña Foco (`ui/podcasts.dart`, `VistaPodcasts(videos: true)`):
  los vídeos de los últimos 3 días que nombran valores, los que hablan de lo que hay
  en cartera, los más nombrados de la semana, lo medido y la lista de canales con su
  estado. Tocar un vídeo o un canal lo abre en YouTube.
- Aviso «Vídeos: hablan de…» cuando un vídeo nuevo nombra un valor de la cartera, con
  orden puesta o comprado de verdad por el usuario (una vez al día por valor).
- Cada mención se mide a las 5 y a las 20 sesiones igual que en los podcasts, en una
  cuenta aparte (`_videos`), porque de los vídeos no hay archivo con el que comparar:
  el canal de novedades solo da los 15 últimos. No se compra ni se vende por una
  mención; en el archivo de los podcasts, que nombraran un valor no anticipó subidas.

### Lo que no hace

- No sabe lo que se dice en el vídeo. Los títulos de estos canales a menudo no nombran
  ninguna empresa, y la descripción suele ser corta o de enlaces. Transcribir el audio
  pide lo mismo que en los podcasts (ver «Escuchar el audio»); no se ha mirado si
  YouTube lo permite.
- No sigue criptomonedas, que es de lo que más hablan los dos canales pedidos.
- No hay historial previo: lo que valga cada canal se sabrá con el tiempo.

## Cambiar un valor sin fuerza por otro con más (versión 0.7.10)

Se pidió (28/12/2026) que la app note cuándo un valor ha perdido la fuerza con la que
se compró y, si hay otros más interesantes, plantee la venta o lo venda para comprar
esos, «para llegar antes al 10 % mensual».

### Lo medido

- **Señal a señal** (`investigacion/salidas/fuerza.py`, ≈31.700 operaciones desde 2005,
  300 formas de «ha perdido fuerza»: lleva N sesiones, gana menos de g × R, cierra bajo
  su media de 14 con la media bajando, lleva K sesiones sin marcar un cierre mejor).
  Ninguna mejora el resultado por operación (España +0,78 %, EE. UU. +1,26 % con la
  regla actual): la mejor resta 0,04 ± 0,02 y 0,01 ± 0,01. Tampoco mejora lo que rinde
  cada sesión que el dinero está dentro: España de 2,99 a 2,94 centésimas de punto por
  sesión en la mejor; EE. UU. de 5,13 a 5,17, dentro del error.
- **Con cartera** (`app/test_red/fuerza_test.dart`, `prueba=fuerza`; 10.000 €, 5 o 3
  operaciones a la vez, 383 meses; `'rotar'` en `entrenarConHistorico`): vender una
  posición sin ritmo para dejar sitio a un candidato. Sin cambiar: España +3,45 % anual
  (caída máxima −27 %) y EE. UU. +5,49 % (−33 %) con 5 operaciones. Cambiando, 22
  variantes: en España van de −4,1 % a +3,95 % (solo una supera a no cambiar, y nueve
  pasan de −50 % de caída); en EE. UU. de +5,1 % a +6,3 %, parecido a no cambiar. Con 3
  operaciones, lo mismo: España de −5,8 % a +4,2 % frente a +2,4 %; EE. UU. de +4,1 %
  a +5,8 % frente a +4,7 %. Los resultados saltan mucho de una variante a la de al
  lado: no hay una forma que gane con claridad.
- La cartera está llena la mitad de los días en España y tres de cada cuatro en EE. UU.,
  así que casi siempre hay algún candidato esperando.

### Lo que hace la app

El usuario pidió que la app tenga esta capacidad y decida ella en cada caso, así que
está hecha y se puede regular (`Cartera.rotacion`: `vender`, por defecto; `avisar`;
`no`). En `_rotar` (motor.dart), al analizar cada cierre y antes de elegir compras: con
la cartera llena, una posición se cambia si lleva al menos 5 sesiones
(`Riesgo.rotarDesde`), su puntuación de hoy ha bajado del umbral de compra y hay un
candidato sin sitio con al menos 1 punto más (`Riesgo.rotarVentaja`). No es un cambio directo, son dos órdenes: primero la venta (al precio del momento si
la bolsa está abierta; si no, queda ordenada y se hace en la apertura siguiente,
`_venderProgramadas`, antes que las compras) y después la compra del candidato por el
camino normal (orden limitada), así que puede no llegar a comprarse. Una posición con
la orden de venta puesta ya no ocupa sitio (`Cartera.ocupadas`). Cada venta así se mide a las 20 sesiones (`_medirRotaciones`):
qué hizo después el valor vendido, y se apunta en el diario. Las «Compradas por mí» no
entran: ahí la app no vende.

Límites: la regla de la app (puntuación bajo el umbral) no es exactamente ninguna de
las probadas en el histórico (que usan el ritmo y los cierres), porque la prueba con
cartera no guarda la puntuación diaria con noticias.
