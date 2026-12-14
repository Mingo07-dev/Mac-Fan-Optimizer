# Benchmark ventole sotto carico IA

Data: 14 dicembre 2026 · MacBook Pro 16" (MacBookPro18,4, M1 Max) · macOS 27.2.1

## Obiettivo
Capire quanto si può abbassare la temperatura del chip mentre girano modelli di IA in locale
(llama.cpp: `llama-imatrix` / `llama-perplexity` con `-ngl 99`, avviati da un altro progetto)
e tarare di conseguenza la modalità **Auto**. Richiesta iniziale: 60–70 °C o meno, accettando più rumore.

## Metodo
Quattro fasi consecutive da 210 s ciascuna con lo stesso carico, lette ogni 2–5 s con `smcdump`:

```sh
smcdump watch            # fase 1: controllo di macOS (Default)
smcdump set 50 210       # fase 2: ventole forzate al 50%
smcdump set 75 210       # fase 3: 75%
smcdump set 100 210      # fase 4: 100%
smcdump release          # ventole restituite a macOS
```

Le medie qui sotto scartano il primo terzo di ogni fase (assestamento termico).
Log grezzo: [dati/benchmark-2026-12-14.log](dati/benchmark-2026-12-14.log).

## Risultati

| Ventole | rpm sinistra / destra | Media CPU | Picco CPU | Picco GPU |
|---|---|---|---|---|
| macOS (Default) | ~2300 / 2500, poi ~5000 / 5400 | ~92–100 | 100–113 | ~95 |
| 50% | 3490 / 3720 | 97,5 | 111,8 | 101,5 |
| 75% | 4630 / 4980 | 88,8 | 104,3 | 92,0 |
| 100% | 5790 / 6240 | **77,8** | **90,8** | **83,9** |

"Media CPU" è la media dei sensori P-core; "Picco" è il sensore più caldo del gruppo.

### Osservazioni
- **macOS** tiene le ventole sotto la metà (~2300 rpm) finché i P-core non superano ~100 °C;
  solo dopo sale a ~85–90% della velocità massima. È il comportamento che lasciava il chip a 90+ °C.
- **Al 50%** le temperature restano come o peggio del Default, perché macOS a quel punto stava già oltre il 50%.
- **Al 100%** si guadagnano circa 15–20 °C rispetto a macOS: media ~78 °C, picchi ~91 °C.
- **60–70 °C non sono raggiungibili** con questo carico nemmeno al massimo: il limite è la dissipazione
  del portatile, non la velocità impostata.

### Velocità massime diverse tra le due ventole
Lo SMC dichiara massimi diversi: ventola 0 (sinistra) 1200–5779 rpm, ventola 1 (destra) 1200–6241 rpm.
Al 100% si leggono ~5760–5810 e ~6200–6250 rpm: è normale (piccolo sforamento di lettura).

## Verifica della modalità Auto
Con l'app installata in `/Applications` e la modalità Auto attiva (obiettivo 65 °C, sorgente
"Chip (media del gruppo più caldo)"), sotto lo stesso carico:

- le ventole raggiungono il massimo in pochi secondi (5760–5810 / 6200–6250 rpm) e ci restano per tutti i 3 minuti osservati;
- temperature a regime: P-core max ~93 °C, E-core ~93 °C, GPU ~90 °C, memoria ~80 °C
  (in quel momento il carico era più pesante che nella fase 100% del benchmark);
- chiudendo il client le ventole tornano a macOS (`F<n>Md=0`), confermato dal log dell'helper
  (`released fans (client disconnected)`).

## Conclusione e taratura
Con carichi IA pesanti la scelta migliore è **ventole al massimo**, ed è ciò che fa Auto
(l'errore rispetto a 65 °C satura il regolatore). Con carichi leggeri o a raffica Auto riduce
la velocità lentamente (2,5%/s) così le ventole non oscillano tra un picco e l'altro.
Questo secondo comportamento è coperto dai test unitari ma **non è stato misurato** sul Mac:
durante la sessione il carico IA è rimasto sempre pesante.

Parametri di default scelti: vedi [TECNICO.md](TECNICO.md#regolatore-auto).
