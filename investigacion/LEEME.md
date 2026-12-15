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
- `[investigacion] prueba=nombre`: ejecuta `app/test_red/nombre_test.dart` y
  deja el informe en la rama `investigacion-output`.
