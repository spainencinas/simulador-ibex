# Simulador IBEX

App de Android que simula inversiones con dinero ficticio en todo el mercado continuo español
(IBEX 35 incluido) y en las 40 mayores empresas del Nasdaq:
analiza el mercado, decide compras con su stop loss y su objetivo, las vigila en tiempo real,
lee noticias, tiene en cuenta los dividendos y aprende de sus aciertos y errores.

- `app/` código de la app (Flutter).
- `motor-python/` motor de análisis y backtest para ordenador (fase 1).
- Cada cambio en `main` compila el APK automáticamente (GitHub Actions) y lo publica en
  https://github.com/spainencinas/simulador-ibex/releases/download/ultima/simulador-ibex.apk
  (hace falta haber iniciado sesión en GitHub, porque el repositorio es privado).

Simulador con dinero ficticio. No es asesoramiento financiero.
