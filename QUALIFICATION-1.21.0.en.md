# 3Dvibe64 1.21.0

Stable source SDK.

Twenty reference cases cover Modes 1–8. The 1.20.1 source reproduced every published reference program. Fifteen programs and their entire numeric symbol tables match the new release. For the five cases with changed code, VICE Turbo6510 ran both versions in PAL at 1×, 20× and 64×. Two sampled views match in each of the 15 comparisons.

In the stress-3 case at 1×, the standard window of 1,024 refreshes counts 7 views on the new release and 8 on the previous release. The 4,096-refresh follow-up counts 31 and 32 views respectively. The median interval between views goes from 2593.54 to 2553.64 ms, and average render time from 2583.31 to 2537.81 ms.

The Mode 8 torch profile reproduces the programs used for the stock PAL and NTSC qualification. On the automatic test map, the circular mask achieved 6.89 FPS on PAL and 7.08 FPS on NTSC. Mode 6 VICE runs cover the ordinary renderer, the moving point light with shadows and both spotlight configurations.

Testing includes 30 SDK checks and 3 external-input Mode 8 suites. Measurements apply to the scenes identified in the ledger. Qualification used emulation.

[JSON](QUALIFICATION-1.21.0.json)
