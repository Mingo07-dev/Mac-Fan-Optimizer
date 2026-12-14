# Mac Fan Optimizer

Controllo delle ventole per Mac Apple Silicon dalla barra dei menu, pensato
per chi usa modelli di IA in locale e preferisce più rumore e temperature più basse.
Testato su MacBook Pro 16" M1 Max con macOS 27.

<img src="Resources/AppIcon.png" width="128" alt="Logo">

## Funzioni
- **Barra dei menu**: icona con la temperatura del gruppo più caldo; modalità Default / Auto / Manuale / Preset;
  slider della velocità (unico o uno per ventola); rpm delle ventole; temperature riassunte per gruppo
  (CPU P-cores, CPU E-cores, GPU, Memoria, SoC, SSD, Batteria…) con media e massimo.
- **Finestra** (si apre avviando l'app o con "Apri finestra…"):
  - **Ventole**: casella "Gestisci tutte le ventole allo stesso modo" (spuntata di default); togliendola si controllano
    sinistra e destra separatamente. C'è anche l'opzione di avvio al login.
  - **Sensori**: elenco completo, raggruppato per tipo.
  - **Curve e preset**: grafico temperatura → velocità con punti trascinabili; preset personalizzati da creare,
    duplicare, eliminare e attivare. Tre modelli pronti: Silenzioso, Bilanciato, IA / Carico pesante.
  - **Modalità Auto**: obiettivo, velocità minima, soglia di emergenza, sensore di controllo e grafico degli ultimi 15 minuti.
- **Default** lascia il controllo a macOS. **Auto** è un regolatore PI che tiene il chip vicino all'obiettivo
  (65 °C di default) senza badare al rumore: sale subito e scende piano.

## Risultati sotto carico IA
Con llama.cpp in esecuzione (dettagli in [docs/BENCHMARK.md](docs/BENCHMARK.md)):

| Ventole | Media CPU | Picco CPU |
|---|---|---|
| macOS (Default) | ~95 °C | fino a 113 °C |
| 100% (Auto sotto carico pesante) | ~78 °C | ~91 °C |

60–70 °C non sono raggiungibili con carichi IA pesanti nemmeno al massimo: Auto in quel caso tiene le ventole al 100%,
che è la temperatura più bassa ottenibile. Le due ventole hanno massimi diversi
(sinistra ~5780 rpm, destra ~6240 rpm): è normale.

## Build e installazione
```bash
Scripts/build-app.sh --install
```
Crea `build/Mac Fan Optimizer.app` e lo copia in `/Applications`.
Al primo uso di una modalità diversa da Default l'app chiede la password di amministratore per installare
l'helper root (`/Library/PrivilegedHelperTools/com.mingo.macfanoptimizer.helper`, LaunchDaemon).
L'helper restituisce le ventole a macOS quando l'app si chiude o non invia comandi per 15 s.

Per disinstallare l'helper:
```bash
sudo Resources/install-helper.sh --uninstall
```

Non usarla insieme ad altre app di controllo ventole in modalità personalizzata: si contenderebbero le ventole.
Lascia le altre app in automatico oppure chiudile.

## Sviluppo
- `swift test --scratch-path .build-test`: test di curve, raggruppamento dei sensori e regolatore Auto (13 test).
- `swift run smcdump temps|fans|keys|watch`: lettura SMC.
- `smcdump set <percento> [secondi]`: forza le ventole tramite l'helper registrando le temperature (usato per la taratura); `smcdump release` le restituisce a macOS.
- `swift Scripts/make-icon.swift Resources/AppIcon.png`: rigenera il logo.

## Struttura
- `Sources/FanCore`: SMC (IOKit), sensori, ventole, curve/preset/regolatore, protocollo e client dell'helper.
- `Sources/fanhelper`: demone root su socket Unix (accetta solo root e l'utente della console).
- `Sources/MacFanOptimizer`: app SwiftUI (MenuBarExtra + finestra).
- `Sources/smcdump`: CLI di sviluppo.
- `Scripts/`: build del bundle e generazione del logo. `Resources/`: script di installazione dell'helper e icone.

## Documentazione
- [docs/BENCHMARK.md](docs/BENCHMARK.md): test sotto carico IA e taratura.
- [docs/TECNICO.md](docs/TECNICO.md): chiavi SMC, sensori, helper, regolatore, problemi risolti.
- [CHANGELOG.md](CHANGELOG.md): cronologia delle versioni.

## Limiti noti
- La finestra si apre a ogni avvio, anche con l'avvio al login.
- Il comportamento di Auto con carichi leggeri non è stato misurato sul Mac (solo test unitari).
- Testata solo su M1 Max: su altri modelli nomi dei sensori e limiti delle ventole possono cambiare.
