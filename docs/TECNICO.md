# Note tecniche

## Ambiente di sviluppo
- MacBook Pro 16" (MacBookPro18,4), Apple M1 Max, macOS 27.2.1
- Xcode 27.2, Swift 6.4.2; il pacchetto usa la modalità linguaggio Swift 5 (`swiftLanguageModes: [.v5]`)
- Nessun progetto Xcode: Swift Package Manager più [Scripts/build-app.sh](../Scripts/build-app.sh) per creare il bundle `.app`

## Componenti

| Target | Ruolo |
|---|---|
| `FanCore` | Libreria testabile: accesso SMC, sensori, ventole, curve/preset, regolatore Auto, protocollo dell'helper |
| `fanhelper` | Demone root (LaunchDaemon) che scrive le chiavi delle ventole |
| `MacFanOptimizer` | App SwiftUI: `MenuBarExtra` + finestra principale |
| `smcdump` | CLI di sviluppo e misura |
| `FanCoreTests` | 13 test unitari |

### Flusso
```
App (utente) ──JSON su socket Unix──▶ fanhelper (root) ──IOKit──▶ AppleSMC
   │ lettura temperature e ventole (non serve root)
   └─────────────────────────────IOKit──▶ AppleSMC
```

## SMC
- Servizio IOKit `AppleSMC`, `IOConnectCallStructMethod` con selettore 2 e struttura `SMCKeyData` da 80 byte.
  In Swift serve un `padding: UInt16` dopo `keyInfo` perché il layout coincida con quello C.
- Comandi: lettura 5, scrittura 6, chiave per indice 8, info chiave 9. Su questo Mac ci sono 2077 chiavi.
- Tipi decodificati: `flt `, `ui8 `, `flag`, `ui16`, `ui32`, `sp78`, `fpe2`, `ioft`.

### Ventole
| Chiave | Significato |
|---|---|
| `FNum` | numero di ventole (2) |
| `F<n>Ac` / `Mn` / `Mx` / `Tg` | velocità attuale / minima / massima / obiettivo (`flt`) |
| `F<n>Md` | modalità (`ui8`): 0 = sistema, 1 = forzata |

- Ventola 0 = **sinistra**, 1200–5779 rpm; ventola 1 = **destra**, 1200–6241 rpm.
- Su macOS 27 / M1 Max **non esiste `Ftst`**: basta scrivere `F<n>Md=1` e poi `F<n>Tg`.
  Per restituire il controllo a macOS si scrive `F<n>Md=0`.

### Sensori di temperatura (prefissi)
| Prefisso | Gruppo |
|---|---|
| `Tp*` | CPU P-cores |
| `Te*` | CPU E-cores |
| `Tg*` | GPU |
| `Tm*` | Memoria |
| `TC`, `Td`, `Th`, `Ts` + cifra | SoC (altri) |
| `TCMz`, `TCMb`, `TCHP`, `TCDX` | aggregati CPU (media, massima, package…) |
| `TH*` | SSD |
| `TB*` | Batteria |
| `TW*` | Wi-Fi |
| `TP*`, `TV*`, `TR*`, `TS*`, `TM*` | Alimentazione |
| `Ts?P`, `Ta*` | Scocca / poggiapolsi / flusso d'aria |

I valori fuori da 15–130 °C vengono scartati: ad esempio `Ta05`–`Ta0E` riportano ~8–10, cioè differenze, non temperature.

## Helper privilegiato
- Etichetta `com.mingo.macfanoptimizer.helper`; binario in `/Library/PrivilegedHelperTools/`, plist in `/Library/LaunchDaemons/`,
  log in `/var/log/com.mingo.macfanoptimizer.helper.log`.
- Installato da [Resources/install-helper.sh](../Resources/install-helper.sh) tramite `do shell script … with administrator privileges`.
  Prima l'app copia script e binario in una cartella temporanea, perché TCC blocca l'esecuzione da `~/Documents` ("Operation not permitted").
- Socket `/var/run/com.mingo.macfanoptimizer.sock` (permessi 0666). Ogni connessione è controllata con `getpeereid`:
  sono accettati solo root e l'utente della console.
- Protocollo: JSON delimitato da newline. Richieste `ping` / `setRPM {fan, rpm}` / `release {fan?}`; risposta `{ok, version, error}`.
  Versione del protocollo: 1 (`HelperConstants.version`; se cambia, l'app propone di reinstallare l'helper).
- **Sicurezza termica**: l'helper restituisce le ventole a macOS quando l'ultimo client si disconnette, dopo 15 s senza comandi
  e su SIGTERM/SIGINT. Gli rpm vengono sempre limitati all'intervallo min–max della ventola.

## App
- `MenuBarExtra` con stile `.window` più una `Window(id: "main")`. `LSUIElement` è attivo, quindi l'app non compare nel Dock;
  la policy di attivazione passa a `.regular` solo mentre la finestra è aperta.
- Lettura sensori e comandi ogni 2 s su una coda seriale dedicata (`AppModel.io`). La cronologia tiene 450 campioni (15 minuti).
- Impostazioni salvate in `UserDefaults` con la chiave `settings.v1` (JSON): modalità, modalità per ventola, manuale, Auto, preset.
- Avvio al login tramite `SMAppService.mainApp`.
- Il grafico delle curve usa Swift Charts; il trascinamento dei punti passa da `chartOverlay` e `ChartProxy`.

### Modalità
| Modalità | Comportamento |
|---|---|
| Default | `release`: controllo a macOS |
| Manuale | percentuale fissa, unica o per ventola |
| Auto | regolatore PI (sotto) |
| Preset | curva temperatura → % sulla sorgente scelta; le discese sono limitate a 2,5%/s |

Sorgenti di temperatura: media del gruppo chip più caldo (default), massimo chip, media CPU, media GPU.

## Regolatore Auto
Parametri in [Control.swift](../Sources/FanCore/Control.swift):

| Parametro | Valore |
|---|---|
| Obiettivo | 65 °C (regolabile 50–85) |
| Bias | 55% |
| Kp | 7% per °C |
| Ki | 0,6 (con anti-windup) |
| Salita massima | 25%/s |
| Discesa massima | 2,5%/s |
| Smorzamento ingresso | EMA 0,5 |
| Emergenza | sensore chip più caldo ≥ 95 °C → 100% (regolabile 80–105) |
| Velocità minima | 0% (regolabile 0–60) |

Sale in fretta e scende piano, così con i carichi IA a raffica le ventole non oscillano.

### Preset predefiniti
| Nome | Punti (°C → %) |
|---|---|
| Silenzioso | 50→0, 70→20, 85→60, 95→100 |
| Bilanciato | 45→0, 60→30, 75→70, 85→100 |
| IA / Carico pesante | 40→10, 55→50, 65→85, 72→100 |

## Logo
Generato con [Scripts/make-icon.swift](../Scripts/make-icon.swift) (CoreGraphics, 1024 px): riquadro arrotondato con
sfumatura da blu notte a verde acqua, ventola bianca a 7 pale curve, mozzo verde acqua e arco di calore arancio-rosso.
La prima versione a pale a goccia sembrava un fiore ed è stata ridisegnata.
Output: `Resources/AppIcon.png` e `Resources/AppIcon.icns` (via `iconutil`).

## Problemi incontrati
- Esecuzione dello script dell'helper da `~/Documents` bloccata da TCC → copia in una cartella temporanea prima di eseguirlo.
- Conflitto di nomi nel demone (`handle` come variabile e come funzione) → variabile rinominata `input`.
- `Picker` richiedeva `ControlMode: Hashable` → aggiunta la conformità.
- Avvisi di concorrenza su SMC, `SensorReader` e `HelperClient` → `@unchecked Sendable`, usati solo dalla coda seriale.
- I test e la build di debug dell'app usano `--scratch-path .build-test`, per non sovrascrivere lo `smcdump` usato dal benchmark.
