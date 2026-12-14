# Changelog

## 0.1.0 — 2026-12-14
Prima versione.

### Aggiunto
- Lettura SMC via IOKit: 2077 chiavi, sensori di temperatura raggruppati per tipo, stato delle ventole.
- Helper root (LaunchDaemon) su socket Unix con controllo dell'utente, rilascio automatico delle ventole
  a macOS (disconnessione, 15 s senza comandi, SIGTERM) e installazione con richiesta della password di amministratore.
- App dalla barra dei menu con modalità Default / Auto / Manuale / Preset, slider, riepilogo delle temperature per gruppo.
- Finestra principale: controllo delle ventole (sincronizzate di default o separate), elenco completo dei sensori,
  editor grafico delle curve, preset personalizzati, impostazioni e grafico della modalità Auto, avvio al login.
- Regolatore Auto PI (obiettivo 65 °C, salita 25%/s, discesa 2,5%/s, emergenza a 95 °C).
- CLI `smcdump` per lettura, monitoraggio e benchmark.
- Logo dell'app (`Resources/AppIcon.png`, `.icns`).
- 13 test unitari.
- Benchmark sotto carico IA: al 100% la CPU scende da ~95 a ~78 °C di media ([docs/BENCHMARK.md](docs/BENCHMARK.md)).
