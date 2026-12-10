# Simulador IBEX

App de Android que simula inversiones en el IBEX 35 y el mercado continuo con dinero ficticio:
analiza el mercado, decide compras con su stop loss y su objetivo, las vigila en tiempo real,
lee noticias, tiene en cuenta los dividendos y aprende de sus aciertos y errores.

- `app/` código de la app (Flutter).
- `motor-python/` motor de análisis y backtest para ordenador (fase 1).
- Cada cambio en `main` compila el APK automáticamente (GitHub Actions) y lo deja en la rama `build-output`.

Simulador con dinero ficticio. No es asesoramiento financiero.
