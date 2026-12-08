# 3Dvibe64 1.21.0

Stable source SDK for Commodore 64.

- **Mode 8** adds a camera-mounted torch with dynamic shadows on walls, the floor and the ceiling in opaque single-level maps. Enable it with `-Mode8Lighting torch`. The circular mask clips drawing to the beam and can be disabled with `-Mode8TorchMask off`.
- **Mode 6** adds an optional moving point light or a world-space or camera-mounted spotlight. Hard shadows and sparse volumetric sampling can be enabled separately.
- **Polygon rendering** reduces convex edge-walking and related setup work in the supported paths. Renderer options and supported scene profiles are described in the mode guides.

The SDK includes English and Italian documentation and correctness tests. The release archive contains source files, with no bundled demos or precompiled Commodore 64 programs.

[Mode 8 guide](MODE8.en.md) · [Mode 6 lighting](ASSEMBLY-GUIDE.en.md#dynamic-lighting) · [Qualification](QUALIFICATION-1.21.0.en.md)
