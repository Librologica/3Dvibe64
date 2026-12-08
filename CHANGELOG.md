# Changelog — 1.21.0

## Mode 8

Mode 8 adds an optional camera-mounted torch with dynamic shadows for opaque single-level maps. [English notes](RELEASE-NOTES-1.21.0.en.md).

La Mode 8 aggiunge una torcia opzionale solidale alla camera, con ombre dinamiche per le mappe opache a un solo livello. [Note italiane](RELEASE-NOTES-1.21.0.it.md).

## Rendering / Rendering

The integer convex edge walker uses a biased remainder to detect each interpolation correction through carry. It handles the last scanline once, preserving exact coverage and existing allocation fallbacks.

Il tracciatore intero dei bordi convessi usa un resto traslato per rilevare dal carry ogni correzione di interpolazione. Elabora una sola volta l’ultima scanline e conserva la copertura esatta e i percorsi alternativi dell’allocatore.

## Rendering / Rendering

The Mode 6 Gouraud rasterizer keeps the Bayer shade index in a register across pixels in partial bitmap bytes and advances the interpolation directly between bitmap bytes. Both changes preserve exact shade interpolation and fit the existing allocator constraints.

Il rasterizzatore Gouraud della Mode 6 mantiene in un registro l’indice Bayer tra i pixel di un byte bitmap parziale e avanza direttamente l’interpolazione tra byte bitmap. Entrambe le modifiche conservano l’interpolazione esatta e rispettano i vincoli dell’allocatore.

## Rendering / Rendering

Mode 6 dynamic lighting skips leading zero quotient bits in near-plane projection while preserving exact arithmetic.

L’illuminazione dinamica della Mode 6 salta i bit iniziali nulli del quoziente nella proiezione vicino al piano di clipping, preservando l’aritmetica esatta.

## Dynamic lighting / Illuminazione dinamica

Mode 6 adds an optional point light, independently switchable hard shadows, a world or camera spotlight, and sparse volumetric samples. Distance Fade can classify groups of faces. / La Mode 6 aggiunge una luce puntiforme opzionale, ombre dure selezionabili separatamente, spot mondo o camera e campioni volumetrici sparsi. Il Distance Fade può classificare gruppi di facce.

## 1.20.1

Modes 1 and 2 reduce work in shallow wire spans, material caching and near-plane projection. Mode 8 speeds up ray traversal and inner rendering routines in its mono and multilayer backends. / Le Mode 1 e 2 riducono il lavoro negli span wire poco inclinati, nella cache dei materiali e nella proiezione vicino al piano di clipping. La Mode 8 accelera la percorrenza dei raggi e le routine interne dei backend monolivello e multilivello.

## 1.20.1-dev11

Faster material cache hits, rounded Q6 products and affine span setup. / Accessi alla cache dei materiali, prodotti Q6 arrotondati e preparazione degli span affini più rapidi.

## 1.20.1-dev10

Faster polygon outlines and multilayer profile sampling. / Contorni poligonali e campionamento dei profili multilivello più rapidi.

## 1.20.1-dev9

Faster Gouraud shading and affine texture compositing. / Shading Gouraud e composizione delle texture affini più rapidi.

## 1.20.1-dev8

Faster polygon outlines and wireframe point updates. / Contorni dei poligoni e aggiornamenti dei punti wireframe più rapidi.

## 1.20.1-dev7

Faster material range updates and affine texel addressing. Mode 8 batches traversal counts per ray and reuses the selected profile slot and endpoint ratio. / Aggiornamenti più rapidi degli intervalli materiale e degli indirizzi texel affini. La Mode 8 aggiorna i contatori di attraversamento una volta per raggio e riusa lo slot del profilo e il rapporto dei due estremi.

## 1.20.1-dev6

Faster wireframe writes and affine texture setup. / Scritture wireframe e preparazione delle texture affini più rapide.

## 1.20.1-dev5

Faster polygon outlines and multilevel map traversal. / Contorni dei poligoni e traversata delle mappe multilivello più rapidi.

## 1.20.1-dev4

Faster Gouraud material cache and affine Mode 7 shading. / Cache materiali Gouraud e shading affine Mode 7 più rapidi.

## 1.20.1-dev3

Exact clipping divider for eligible spans. / Divisore esatto per il clipping nei casi compatibili.

## 1.20.1-dev2

Exact integer edge traversal, material spans and affine texture optimizations. / Ottimizzazioni esatte degli spigoli interi, degli span di materiale e delle texture affini.

English · Italiano.

## 1.20.1-dev1

Skip zero quotient prefix steps in the Q8 fixed-length divider used by wireframe and nonprojective polygons. / La divisione Q8 a lunghezza fissa per wireframe e poligoni non prospettici salta il prefisso di quoziente zero.

English · Italiano.


## 1.20.0

Optional Distance Fade for modes 1–8; exact shading, texture and multilevel-map work reuse; AnimatedMesh and RuntimeScene APIs within their documented profiles. Updated English/Italian scene-design, memory, API and build guidance. Source-only package, without demos or benchmarks. English notes · Note italiane.

Distance Fade opzionale nelle modalità 1–8; riuso esatto del lavoro su shading, texture e mappe multilivello; API AnimatedMesh e RuntimeScene nei profili documentati. Guide italiane e inglesi aggiornate per scene, memoria, API e compilazione. Pacchetto sorgente senza demo o benchmark.

### Documentation revision / Revisione documentale

Public documentation uses release versions and feature descriptions. Original runtime identities, measurement anchors and verification records are preserved. No rendering or performance changes.

La documentazione pubblica usa versioni di release e descrizioni delle funzioni. Identità del runtime, riferimenti delle misure e registri di verifica originali restano conservati. Nessuna modifica al rendering o alle prestazioni.

## 1.15.1

Exact renderer optimizations and optional circle/sphere API, with consolidated IT/EN contracts and source-only distribution. / Ottimizzazioni esatte del renderer e API cerchi/sfere opzionale, con contratti IT/EN consolidati e distribuzione sorgente.

English notes · Note italiane.

## 1.15.0

Optional exact Mode4 kernels, bounded wire/stream interfaces and frozen-lighting support. / Kernel Mode4 esatti opzionali, interfacce wire/stream delimitate e illuminazione congelata.

English notes · Note italiane.

## Archived history / Storico archiviato

Published release notes are listed under [Releases](https://github.com/Librologica/3Dvibe64/releases). / Le note pubblicate sono elencate nella pagina [Release](https://github.com/Librologica/3Dvibe64/releases).
