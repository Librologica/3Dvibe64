# GraphicsMode 8 — 2.5D — 1.21.0

> SDK sorgente stabile 1.21.0. [Qualifica](QUALIFICATION-1.21.0.it.md).

Dissolvenza a distanza opzionale nelle modalità1–8: `-DistanceFade off/dither`, `-DistanceFadeStart`, `-DistanceFadeEnd`; default off. Il LOD texture Mode7 resta indipendente. Vedere il [contratto completo](DISTANCE-FADE.it.md).


## Cache e qualifica correnti

Il backend multi conserva la cache per piano da 485 byte e l’helper da 85 byte prima del font a $5800. I 32 slot profili usano second-chance; i profili esattamente nulli condividono 128 byte immutabili e 24 byte helper nel layout_support originale. Coefficienti e stato occupano complessivamente 608 byte. Il margine di codice basso dei template multi è di 3 byte in automatico e 1207 in interattivo, con tutti i limiti assembler attivi. L’helper ad altezza fissa resta di 192 byte a $5500. [Memoria](MODE8-MEMORY.it.md).

La qualifica della release riporta le prove della torcia in VICE x64sc stock, in PAL e NTSC. I percorsi ordinari hanno superato il confronto di identità di PRG e simboli con la dev precedente. [Qualifica](QUALIFICATION-1.21.0.it.md).

Riferimento stabile1.15.1: [ottimizzazioni storiche](RENDER-OPTIMIZATIONS.it.md), [input esterni](EXTERNAL-INPUTS.it.md). Tutte le demo, gli esempi e le prove native sono esterni alla distribuzione sorgente.


Contratto API di base ereditato dalla1.15.1. Il manuale descrive l'exporter ordinario
salvo indicazione esplicita; API delimitate gameplay/configurazione/roll/gruppi
in [GAMEPLAY](GAMEPLAY.it.md). [Indice documentazione](DOCS.md).

Backend 1.10.2 conservato nella 1.12.0: resta il percorso bitmap qualificato. EngineExperiments omesso/none è accettato; all e i flag Mode 8 ritirati/combinazioni sono rifiutati. Vedere note di rilascio.
<!-- maintenance-1.10.1 -->
La 1.10.1 ufficiale richiede provenienza acquisizione per riuso nativo e mantiene i vincoli input con Python ottimizzato. Heading coincidente 64. Il renderer adattivo può perdere discontinuità interne: vedere diagnostica, costo misurato e limite noto. Campionamento runtime invariato.

Nella 1.5.5 mono-portals azzera lo stato all'uscita e include l'identità del piano
frontale nel raffinamento adattivo. Mappe ammesse e API sotto restano invariati:
non aggiunge mondi procedurali né architravi multiple arbitrarie per raggio.
Vedere note di release.

3Dvibe64 1.4.0 aggiunge all'SDK un renderer indipendente per mappe. Per costruire ambienti partire da [Costruire mappe Mode 8](MAPS-2.5D.it.md). Il sottoinsieme è deliberatamente conservativo: tre template completi, validazione per proprietà, partenze fisse e rampe/aperture limitate. Non sono disponibili conversione di mesh o composizione simultanea poligonale/2.5D.

## Build pubblica

Dipendenze minime: PowerShell, libreria standard Python 3.10+ e 64tass. Toolchain qualificata: Python 3.13.14, PowerShell 7.6.5, 64tass 1.60.3243. Usare PATH oppure `PYTHON_EXE` e `TASS64_EXE`; `TASS64_PATH` accetta anche una directory dell'assembler. VICE, Pillow e py65 **non** servono alla normale build.

Dalla radice dell'SDK:

```powershell
pwsh -NoProfile -File work/build-3Dvibe64.ps1 -GraphicsMode 8 -SceneFile ../my-inputs/mode8/perimeter.json -Mode8Run interactive -OutputDirectory ../perimeter-reference-build
```

Il builder indica backend scelto e motivo, prima di applicare parser poligonali. Produce `3Dvibe64.prg`, `3Dvibe64.asm` leggibile, label, listing, log assembler, scena e riepilogo build/memoria. `-ValidateOnly` valida senza assemblare o creare output.

| Opzione | Contratto Mode 8 |
|---|---|
| `-GraphicsMode 8` | Selezione intera, mai 2.5 |
| `-SceneFile` | JSON Mode 8 esplicito obbligatorio |
| `-Mode8Run interactive/auto` | Default interactive; auto segue il percorso ciclico |
| `-OutputDirectory` | Cartella esterna nuova e vuota; default `3Dvibe64-output/mode8` accanto all'SDK |
| `-ValidateOnly` | Validazione completa mappa/percorso; niente output o assembler |
| `-VideoStandard auto` | Rilevamento runtime PAL/NTSC; pal/ntsc espliciti rifiutati |
| `-Mode8Lighting off/torch` | Seleziona il renderer opzionale con torcia per mappe opache |
| `-Mode8TorchMask circle/off` | Maschera circolare o rettangolo completo nel profilo torcia |
| `-DistanceFade off/dither`, `-DistanceFadeStart`, `-DistanceFadeEnd` | Dissolvenza opzionale del renderer ordinario |
| Altre opzioni poligonali | Rifiutate se richieste esplicitamente; i loro default storici non influiscono |

Sono comprese `CameraMode`, `CameraViewport`, `Quality`, `MemoryLayout`, `HeaderText`, opzioni luce/materiali e `SkipCmdUpdate`: non sono controlli Mode 8. Le opzioni `-Mode8Lighting` e `-Mode8TorchMask` sono riservate alla Mode 8. Comandi e default legacy sono conservati. Gli hash correnti dei template pubblici sono in PACKAGE-MANIFEST.json; i rapporti precedenti mantengono gli hash dei PRG originari.

## Profilo torcia

```powershell
pwsh -NoProfile -File work/build-3Dvibe64.ps1 -GraphicsMode 8 -SceneFile ../my-inputs/mode8/perimeter.json -Mode8Run interactive -Mode8Lighting torch -Mode8TorchMask circle -OutputDirectory ../mode8-torch
```

Usa `-Mode8Lighting torch` per compilare il renderer illuminato. `-Mode8TorchMask circle` è il valore predefinito con la torcia. Con `-Mode8TorchMask off` il renderer disegna tutto il rettangolo. Entrambe le varianti usano una bitmap multicolor da 160 × 200 pixel logici (320 × 200 fisici), un campo visivo orizzontale di 82° e la grafica a tutto schermo. In modalità interattiva si usano WASD o il joystick in porta 2. La modalità automatica segue il percorso ciclico della mappa.

La sorgente segue la camera a 3/8 di cella sulla destra. Vicino a una parete torna nella posizione della camera. Un secondo ventaglio riusa il DDA della griglia dalla posizione della luce. Interpola le profondità sulla stessa parete e aggiunge raggi ai cambi di superficie. Le tabelle precalcolate attenuano la luce in base alla distanza e all'angolo del fascio. Le ombre si proiettano su pareti opache, pavimento e soffitto. I retini a scacchiera simulano lo shading dei piani, con contorni d'ombra affinati a quattro scanline.

La maschera circolare da 192 pixel di diametro ha una fascia interna a retino e lascia 24 colonne attive della bitmap. Il renderer salta righe e colonne completamente coperte e usa 26 raggi primari di vista, inclusi i due di guardia. La vista rettangolare usa tutte le 40 colonne e i 40 raggi primari di vista. I due buffer conservano le fasce di pareti e piani e riusano gli aggiornamenti di palette. A camera ferma resta visibile la vista già composta.

Il profilo accetta un perimetro solido, pavimento 0, soffitto 128 e fino a 96 segmenti di parete connessi. La camera iniziale deve avere spazio libero e il percorso ciclico fornito dalla mappa deve convalidare da 2 a 193 waypoint. La build rifiuta aperture, rampe, mappe multilivello e la combinazione con Distance Fade dither. La torcia applica la propria attenuazione. Il valore predefinito `-Mode8Lighting off` seleziona il renderer ordinario della Mode 8. [Memoria](MODE8-MEMORY.it.md) · [Qualifica della release](QUALIFICATION-1.21.0.it.md).

## Renderer e organizzazione dei sorgenti

`work/mode8/build.py` valida la geometria esplicita e istanzia i template qualificati in `work/mode8/asm`. Sono **sorgenti intenzionali**, non dipendenze da vecchie directory di output. Layout automatico e interattivo restano separati. I template multi-level includono la cache di proiezione corrente descritta sopra; intervalli di codice, dati e spazio libero sono in MODE8-MEMORY.it.md. I confronti storici dei byte valgono soltanto per le build originarie.

La scelta dipende dai dati: rampe o più quote pavimento nelle celle libere selezionano l'heightfield multi; altrimenti si verifica l'intero contratto mono, comprese le restrizioni sui volumi superiori. Nessun fallback silenzioso. Le due implementazioni non vengono unificate.

Pipeline del renderer ordinario:

1. IRQ accumula tick logici e aggiorna l'interfaccia testuale.
2. Il foreground consuma i tick: input, simulazione, collisioni e inseguimento automatico.
3. Acquisisce una sola posa camera per tutta la nuova immagine.
4. Il DDA individua le superfici; il raffinamento adattivo risolve le discontinuità.
5. Proietta i profili, ritaglia gli intervalli visibili e riempie bande bitmap multicolor.
6. Segnala il buffer inattivo completo; l'IRQ lo pubblica al confine sicuro.

PAL usa il tick video; NTSC mantiene la cadenza 5/6, circa 50 tick logici/s. **Non significa rendering continuo a 50 FPS**. La camera acquisita non cambia a metà disegno. Un frame lungo produce latenza visibile anche se la velocità media del movimento resta basata sui tick. Nessun cap FPS artificiale o conteggio di viste parziali/colonne alternate.

Mono: 32 raggi principali, endpoint basati su owner/piano e campioni fini aggiuntivi dove necessari. Le aperture continuano nello stesso DDA attraverso il volume superiore ammesso. Multi: 33 raggi di confine per 32 gruppi bitmap; percorsi evento differenti richiedono quattro raggi fini. Gli eventi ordinati ritagliano da vicino a lontano l'intervallo verticale ancora visibile. Restano attivi 32 profili in cache, blocchi lazy da 16 colonne e specializzazioni aritmetiche esatte.

Nel renderer ordinario i pigmenti dipendono dall'orientamento e il soffitto usa un retino ancorato allo schermo. I nomi storici `TEXTURED`, `strip`, `depth` restano dove utili al confronto: non indicano texture UV correnti o uno z-buffer completo per composizione. `select_strips` prepara oggi proiezioni e limiti geometrici. I vecchi commenti sul renderer a caratteri non sono la specifica video corrente.

## Video e memoria

Le dimensioni e lo split della UI qui sotto descrivono la build ordinaria. Il profilo torcia usa un layout bitmap dedicato.

- Bitmap multicolor VIC-II, **128 × 144 pixel logici**, ciascuno 2 × 1 pixel fisici.
- Viewport fisica 256 × 144; 32 × 18 celle bitmap; **4.608 byte attivi per buffer**.
- Bitmap `$6000/$E000`, origini attive `$6660/$E660`.
- Screen RAM `$4000/$CC00`, font separato `$5800/$D800`, UI di tre righe.
- Banking CPU/VIC tramite `$01`, `$DD00`, `$D018` e handler split PAL/NTSC qualificati.
- Inizializzazione e confronti includono i margini pertinenti; il confronto del corpo completo comprende 7.040 byte, non la dimensione del clear attivo per frame.
- I template conservano guardie layout/puntatori sprite e SMC privato del foreground. L'IRQ non deve riutilizzarne lo scratch; runtime non rientrante.
- Cache multi 4.096 byte, coefficienti/stato 608 byte, buffer fine 144 byte attivi/256 riservati.
- Margine low delle mappe originali automatiche 157/120/3 byte: perimetro/aperture/due-livelli. Helper multi 192 byte a `$5500`. La dimensione PRG comprende intervalli riservati, non coincide con RAM utilizzata.

Vedere [mappa memoria](MODE8-MEMORY.it.md) e `build.json`. Dati aggiuntivi devono rispettare le capacità esistenti. Non si riloca, riduce la risoluzione o abbassa la precisione per accettare una scena. C64 stock 64 KB, istruzioni 6510 documentate, senza REU o accelerazione.

## Controlli, limiti e qualificazione

Interattiva: W/S movimento, A/D rotazione. Automatica: itinerario ciclico completo validato. Stessa partenza del template. UI/FPS contano immagini complete. Questo primo contratto non espone override per palette, FOV, viewport o camera iniziale arbitraria.

Solo aperture statiche e formule di rampa previste; niente room-over-room, gradini arbitrari, PVS, traversal avanzato a portali, texture UV delle pareti, texture pavimento o sprite 3D. Il profilo torcia descritto sopra aggiunge luce dinamica alle mappe opache a un piano. Le Mode 1–7 conservano build poligonali distinte.

[Verifiche](TESTING.it.md) e [qualifica](QUALIFICATION-1.21.0.it.md) descrivono i controlli sui PRG, il confronto con il modello software e le misure VICE. I risultati PAL e NTSC riguardano il profilo torcia sulla mappa di prova. Il replay CPU misura i cicli delle istruzioni.

Per la prova hardware: trasferire il PRG interattivo su C64 stockPAL/NTSC, caricarlo/avviarlo, attraversare la scena e i raccordi delle due rampe, verificare split e presentazione, poi eseguire un giro automatico completo. Registrare modello, standard video, loader ed eventuali difetti. Non dichiarare PASS hardware senza esecuzione e registrazione effettive.

## Analisi opzionale

Gli strumenti di profilazione e misura restano esterni alla distribuzione. Usare PRG e simboli della stessa compilazione e distinguere i costi CPU dagli FPS nativi; vedere [la guida mappe](MAPS-2.5D.it.md#7-analisi-dei-costi).

Nota storica: la ricerca è iniziata con un compositore a caratteri a risoluzione ridotta e ha sperimentato altre architetture geometriche/grafiche. Gli archivi non fanno parte dell'SDK. Si promuove il bitmap con backend mono/multi distinti; nessun precedente target prestazionale torna come gate di rilascio.

La cache profili multi conserva 32 slot e 4096 byte e usa una politica second-chance. I 32 byte di stato aggiuntivo occupano $ca00..$ca1f nella finestra layout_support esistente; la cache per piano da 485 byte resta distinta. Il profilo nullo condiviso usa 128 byte e un helper di 24 byte a $ca20..$cab7; coefficienti e stato occupano complessivamente 608 byte, senza nuovi alias. Template automatici e interattivi condividono questo algoritmo. Guardie, geometria, campionamento lazy, input e presentazione restano quelli dei rispettivi contratti.

Il [registro della release](QUALIFICATION-1.21.0.json) riporta i programmi di riferimento e la loro identità.
