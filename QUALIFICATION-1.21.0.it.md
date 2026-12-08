# 3Dvibe64 1.21.0

SDK sorgente stabile.

Venti casi di riferimento coprono le Mode 1–8. I sorgenti della 1.20.1 hanno riprodotto i PRG pubblicati per tutti i casi. Quindici PRG coincidono con quelli della nuova release, insieme a tutti i simboli numerici. Per i cinque casi con codice diverso, VICE Turbo6510 in PAL ha misurato entrambe le versioni a 1×, 20× e 64×. Le due viste campionate coincidono in ciascuno dei 15 confronti.

Nel caso stress-3 a 1×, la finestra standard di 1.024 refresh conta 7 viste sulla nuova release e 8 sulla precedente. Nel controllo a 4.096 refresh il conteggio è 31 contro 32. La mediana dell’intervallo fra viste passa da 2593,54 a 2553,64 ms e il tempo medio di rendering da 2583,31 a 2537,81 ms.

Il profilo torcia della Mode 8 ha riprodotto gli stessi PRG con cui sono state eseguite le prove stock PAL e NTSC. Sulla mappa di prova automatica la maschera circolare ha ottenuto 6,89 FPS in PAL e 7,08 in NTSC. Per la Mode 6, le prove VICE coprono il renderer ordinario, la luce puntiforme in movimento con ombre e i due tipi di faretto.

I test includono 30 verifiche SDK e 3 gruppi di regressione Mode 8 con input esterni. Le misure sono riferite alle scene indicate nel registro. La verifica è avvenuta in emulazione.

[JSON](QUALIFICATION-1.21.0.json)
