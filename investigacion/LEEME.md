# Investigación

Material para medir las ideas con datos reales antes de meterlas en la app.

- `publica.pem`: clave pública con la que GitHub cifra el histórico de precios
  cuando un commit lleva `[datos]` en el mensaje. Los datos solo se pueden
  abrir con la clave privada de quien investiga, así que no se publican.
- Un commit con `[investigacion]` ejecuta `app/test_red/investigacion_test.dart`
  y deja el informe en la rama `investigacion-output`.
