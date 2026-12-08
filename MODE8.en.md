# GraphicsMode 8 — 2.5D — 1.21.0

> Stable source SDK 1.21.0. [Qualification](QUALIFICATION-1.21.0.en.md).

Optional distance fade in Modes1–8: `-DistanceFade off/dither`, `-DistanceFadeStart`, `-DistanceFadeEnd`; default off. Mode7 texture LOD stays independent. See [complete contract](DISTANCE-FADE.en.md).


## Current cache and qualification

The multi backend retains the 485-byte plane-unit cache and 85-byte helper before the font at $5800. Its 32 profile slots use second-chance replacement; exact zero profiles share 128 immutable bytes plus 24 helper bytes inside the original layout_support. Total coefficient/state data is 608 bytes. Canonical multi low-code margins are 3 bytes in automatic mode and 1207 in interactive mode, with all assembler bounds enforced. The 192-byte fixed-height helper remains at $5500. [Memory](MODE8-MEMORY.en.md).

This release records stock PAL and NTSC torch tests in VICE x64sc. The ordinary paths matched the previous development’s reference programs and numeric labels. [Qualification](QUALIFICATION-1.21.0.en.md).

Stable reference 1.15.1: [historical optimizations](RENDER-OPTIMIZATIONS.en.md), [external inputs](EXTERNAL-INPUTS.en.md). All demonstration projects and raw native evidence remain external to the source distribution.


Base API contract inherited from1.15.1. This manual describes the ordinary exporter unless
explicitly stated otherwise; bounded gameplay/configuration/roll/group APIs
are documented in [GAMEPLAY](GAMEPLAY.en.md). [Documentation index](DOCS.md).

Inherited 1.10.2 backend in 1.12.0: only the qualified bitmap path remains. EngineExperiments omission/none is accepted; all and retired Mode 8 flags/combinations are rejected. See release notes.
<!-- maintenance-1.10.1 -->
Official 1.10.1 requires capture acquisition provenance for native reuse and retains mandatory input checks under optimized Python. Coincident heading is 64. The adaptive renderer can miss interior discontinuities: see diagnostic, measured cost and known limit. Runtime sampling is unchanged.

In 1.5.5, mono-portals clears exit state and includes front-plane identity in
adaptive refinement. The map subset and build API below are unchanged; this
does not add procedural worlds or arbitrary multiple lintels per ray.
See release notes.

3Dvibe64 1.4.0 adds an independent map renderer to the source SDK. For making environments, start with [Building Mode 8 maps](MAPS-2.5D.en.md). The supported subset is intentionally conservative: three complete templates, property validation, fixed camera starts and restricted ramps/apertures. No mesh conversion or simultaneous polygon/2.5D composition is provided.

## Public build

Minimum dependencies: PowerShell, Python 3.10+ standard library, and 64tass. Qualified toolchain: Python 3.13.14, PowerShell 7.6.5 and 64tass 1.60.3243. Put tools on PATH or set `PYTHON_EXE` and `TASS64_EXE`; `TASS64_PATH` also accepts an assembler directory. VICE, Pillow and py65 are **not** build dependencies.

From the SDK root:

```powershell
pwsh -NoProfile -File work/build-3Dvibe64.ps1 -GraphicsMode 8 -SceneFile ../my-inputs/mode8/perimeter.json -Mode8Run interactive -OutputDirectory ../perimeter-reference-build
```

The builder prints the selected backend and reason. It dispatches before any polygon parser. Outputs include `3Dvibe64.prg`, readable `3Dvibe64.asm`, labels, listing, assembler log, input scene and a build/memory summary. Use `-ValidateOnly` to validate without assembling or creating an output directory.

| Option | Mode 8 contract |
|---|---|
| `-GraphicsMode 8` | Required integer-valued mode selection; never 2.5 |
| `-SceneFile` | Required explicit Mode 8 JSON |
| `-Mode8Run interactive/auto` | Defaults interactive; auto follows the cyclic route |
| `-OutputDirectory` | New empty external directory; default `3Dvibe64-output/mode8` beside the SDK |
| `-ValidateOnly` | Full map/route validation; no output or assembler needed |
| `-VideoStandard auto` | Runtime PAL/NTSC detection; explicit pal/ntsc rejected |
| `-DistanceFade off/dither`, `-DistanceFadeStart`, `-DistanceFadeEnd` | Optional; map-cell distance policy in DISTANCE-FADE.en.md |
| `-Mode8Lighting off/torch` | Selects the optional opaque torch renderer |
| `-Mode8TorchMask circle/off` | Circular aperture or full rectangle with torch lighting |
| All other polygon options | Rejected when explicitly requested; their legacy defaults do not affect Mode 8 |

This includes `CameraMode`, `CameraViewport`, `Quality`, `MemoryLayout`, `HeaderText`, lighting/material switches and `SkipCmdUpdate`: they are not Mode 8 controls. `-Mode8Lighting` and `-Mode8TorchMask` apply to Mode 8. Existing legacy commands/defaults are retained. Current public-template build hashes are recorded in PACKAGE-MANIFEST.json; older reports retain their original PRG hashes.

## Torch profile

```powershell
pwsh -NoProfile -File work/build-3Dvibe64.ps1 -GraphicsMode 8 -SceneFile ../my-inputs/mode8/perimeter.json -Mode8Run interactive -Mode8Lighting torch -Mode8TorchMask circle -OutputDirectory ../mode8-torch
```

Set `-Mode8Lighting torch` to build the illuminated renderer. `-Mode8TorchMask circle` is the default with torch lighting. Use `-Mode8TorchMask off` to draw the entire rectangle. Both use a 160 × 200 multicolor bitmap (320 × 200 physical pixels), an 82° horizontal field of view and full-screen graphics. Interactive builds use WASD or a joystick in port 2. Automatic builds follow the cyclic route supplied in the map.

The source follows the camera and sits 3/8 of a cell to its right. Near a wall it moves back to the eye. A second fan reuses the grid DDA from the light origin. It interpolates depths along a single wall and adds rays at ownership changes. Precomputed tables handle attenuation with distance and beam angle. Shadows reach opaque walls, the floor and the ceiling. The floor and ceiling use checkerboard shading, with shadow boundaries refined at four scanlines.

With the circle enabled, its 192-pixel diameter and dithered inner edge limit the image to 24 active bitmap columns. The renderer skips fully covered rows and columns, and traces 26 primary camera rays including the two guards. The rectangular view uses all 40 columns and primary camera rays. The two buffers retain wall and plane spans and use cached palette updates. An unchanged camera pose leaves the displayed frame in place.

This profile accepts a solid outer border, floor 0, ceiling 128 and up to 96 connected wall segments. It accepts a clear initial camera and a validated cyclic route of 2–193 nodes from the input map. The build rejects apertures, ramps, multi-level maps and combined Distance Fade dither. The torch uses its own attenuation. The default `-Mode8Lighting off` chooses the ordinary Mode 8 renderer. [Memory layout](MODE8-MEMORY.en.md) · [Release qualification](QUALIFICATION-1.21.0.en.md).

## Renderer and source organization

`work/mode8/build.py` validates explicit geometry and instantiates qualified source templates in `work/mode8/asm`. These ASM files are **intentional sources**, not a dependency on an old output directory. Automatic and interactive layouts remain separate. The multi-level templates include the current projection cache described above; current code, data and free-space ranges are documented in MODE8-MEMORY.en.md. Historical byte comparisons apply only to their original builds.

Selection is by content, not name: ramps or multiple free-cell floor values choose the multi-level heightfield; otherwise the full monolevel contract is validated, including its upper-volume restrictions. There is no silent fallback. The two different runtime implementations are not unified.

Ordinary renderer pipeline:

1. IRQ accumulates logical ticks and updates the textual interface.
2. Foreground consumes pending ticks: input, simulation, collisions and automatic pursuit.
3. Latch one camera pose for the entire new image.
4. DDA determines surfaces; adaptive refinement resolves discontinuities.
5. Project profiles, clip visible intervals and fill multicolor bitmap bands.
6. Mark the inactive buffer complete; IRQ publishes it at a safe boundary.

PAL uses the video tick; NTSC applies the existing 5/6 cadence, approximately 50 logical ticks/s. This is **not a continuously rendered 50 FPS view**. The foreground does not change the latched camera halfway through a frame. Long rendering delays remain visible latency even though average motion speed is tick-based. No artificial FPS cap or partial/alternating-column frame counting is used.

Monolevel: 32 main rays, owner/plane-aware endpoints and additional fine samples where needed. The aperture path continues through the qualified upper volume in the same traversal. Multi-level: 33 boundary rays for 32 bitmap groups; differing event paths trigger four fine rays. Ordered events clip the remaining visible vertical interval front-to-back. Up to 32 cached profiles, lazy 16-column blocks and exact arithmetic specializations remain active.

The ordinary Mode 8 renderer uses orientation-based wall pigments and a screen-anchored ceiling stipple. Historical internal names `TEXTURED`, `strip` and `depth` are retained where renaming would obscure comparison: they do not advertise current UV textures or a complete compositing z-buffer. `select_strips` now prepares geometric bounds/projections. Old comments about the character renderer are not the current display specification.

## Video and memory

The following sizes and UI split describe the ordinary build. The torch profile has its own bitmap layout.

- Bitmap multicolor VIC-II, **128 × 144 logical pixels**, each 2 × 1 physical pixels.
- 256 × 144 physical viewport; 32 × 18 bitmap cells; **4,608 active bytes per buffer**.
- Bitmap bases `$6000/$E000`; active origins `$6660/$E660`.
- Screen RAM `$4000/$CC00`; separate text font `$5800/$D800`; three-row UI.
- CPU/VIC banking uses `$01`, `$DD00`, `$D018` and the qualified PAL/NTSC split handlers.
- Clear/initialization and comparisons include the appropriate margins; full body comparison is 7,040 bytes, not the per-frame active clear size.
- Source templates retain layout guards, sprite-pointer guards and private foreground SMC. IRQ must not reuse foreground scratch. The runtime is not reentrant.
- Multi profile cache: 4,096 bytes; coefficient/state: 608 bytes; fine buffer: 144 active bytes, 256 reserved.
- Current automatic low-code free space: 157/120/3 bytes for perimeter/apertures/two-levels. Multi helper code is 192 bytes at `$5500`. PRG file size includes reserved gaps; it is not a RAM-used metric.

See [memory map](MODE8-MEMORY.en.md) and each build's `build.json`. Additional scene data must fit existing capacities. There is no relocation, automatic resolution reduction or precision downgrade to force acceptance. Stock 64 KB C64, documented 6510 instructions, no REU or acceleration required.

## Controls, limits and qualification

Interactive: W/S movement, A/D rotation. Automatic: the complete validated cyclic itinerary. Both start at the same template pose. UI and FPS count complete images. No public palette, FOV, viewport or arbitrary initial-camera override in this first contract.

Static apertures only; fixed supported ramp formulas; no room-over-room, arbitrary steps, PVS, advanced portal traversal, wall UV texture mapping, floor textures or 3D sprites. The torch profile above provides dynamic light for opaque single-level maps. Modes 1–7 remain distinct polygon-renderer builds.

[Testing](TESTING.en.md) and [qualification](QUALIFICATION-1.21.0.en.md) cover build checks, comparisons with the software model and native VICE timings. The PAL and NTSC results apply to the torch profile on the test map. CPU replay measures instruction cycles.

For a hardware check: transfer the appropriate interactive PRG to a stock PAL/NTSC C64, load/run it, traverse the scene including both ramp joins, inspect split stability and buffer presentation, then run its automatic counterpart for a full loop. Record machine model, video standard, loader and observed faults. Do not claim a hardware PASS without performing and recording this test.

## Optional analysis

Profiling and measurement tools remain external to this distribution. Use PRG and symbols from the same compilation and distinguish CPU cost from native FPS; see [the map guide](MAPS-2.5D.en.md#7-optional-cost-atlas).

Historical note: the research began with a low-resolution character-based compositor and tested other geometric/rendering approaches. Those archives are not part of this SDK. The promoted path is bitmap with separate monolevel and multi-level implementations; no old performance target is reintroduced as a release gate.

The multi profile cache retains 32 slots and 4096 bytes with second-chance replacement. Its 32 extra state bytes occupy $ca00..$ca1f in the existing layout_support window; the 485-byte plane-unit cache is separate. The shared zero profile uses 128 bytes and a 24-byte helper at $ca20..$cab7; total coefficient/state data is 608 bytes, without new aliases. Automatic and interactive templates share this algorithm. Guards, geometry, lazy sampling, input and presentation retain their respective contracts.

The [release ledger](QUALIFICATION-1.21.0.json) records the reference program identities.
