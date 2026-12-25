# COSMOS implementation plan

Written 2026-12-24. Status of each phase is tracked in [PROGRESS.md](../PROGRESS.md).

## 1. Development environment (inspected)

| Item | Found | Consequence |
|---|---|---|
| Hardware | Apple M4, arm64, 10 cores, 16 GB | Matches the target; GPU supports Metal family Apple9 |
| macOS | 27.2.1 | Only version we can test on here |
| Xcode | **Not installed** (Command Line Tools 26.6 only) | See below |
| Swift | 6.3.3 | Swift 6 language mode, strict concurrency |
| SDK | macOS 26.5 | Newest APIs we can compile against |
| SQLite | 3.54.0, system library | No third-party database dependency |
| Signing identities | None | Ad-hoc signing: runs on this Mac, cannot be distributed |
| Deployment target | macOS 15.0 | Has `@Observable`, inspector, SwiftUI scenes we need. Untested below 27.2 |

### Working without Xcode

Verified by building probes, not assumed:

- SwiftUI, Observation, RealityKit, MetalKit, Core Location and SQLite compile and link.
- Swift Testing works once its framework path is passed explicitly (`Scripts/test.sh` does this).
- The offline Metal compiler is absent. Shaders are compiled at launch from bundled source with
  `MTLDevice.makeLibrary(source:)`, which works in the sandboxed app.

Not available without Xcode: GPU frame capture, Instruments, asset-catalogue workflows, `notarytool`.
Xcode is recommended before Phase 4 (GPU profiling) and required before Phase 9 (notarised release).

## 2. Library decisions

| Need | Choice | Why |
|---|---|---|
| Planet, Sun, Moon positions | JPL DE440s kernel, read by our own Swift SPK reader | The source the brief prefers. Small format (Chebyshev segments), 1849-2150, fully offline |
| Time scales, precession, nutation, aberration | ERFA 2.0.1 (C, BSD 3-clause) | Derived from the IAU SOFA library; the de facto reference |
| Rise/set, eclipses, event search; dates outside DE440s | Astronomy Engine 2.1.19 (C, MIT) | Designed for ±1 arcminute; also an independent cross-check |
| Naked-eye stars | Hipparcos | Gaia is unreliable for the very brightest stars |
| Faint stars | Gaia DR3 subset | Later, once level-of-detail streaming exists |
| Deep-sky objects | OpenNGC | Offline and redistributable; SIMBAD/NED for online lookups only |
| Satellites | SGP4 in Swift, checked against the published Vallado test vectors | No live position feed is implied |

Third-party code is limited to those two C libraries. Both are vendored as source, so nothing is fetched at build time.

## 3. Phases and exit criteria

A phase is finished only when its criteria pass.

| Phase | Work | Exit criteria |
|---|---|---|
| 1 Foundation | Package, shell, navigation, theme, SQLite, security audit, Metal bring-up | Builds clean; tests pass; app runs sandboxed; entitlements match the approved list |
| 2 Astronomy engine | Location, time scales, frames, SPK reader, star catalogue | Planets within 1 arcsecond of Horizons (astrometric, 1900-2100 samples); ERFA's own test values reproduced; location denial handled |
| 3 Live Universe | Metal sky renderer, constellations, search, inspector, time controls | Alt/az within 1 arcminute of Horizons above 10° altitude, refraction off; 60 FPS measured |
| 4 Solar System | Textured bodies, orbits, lighting, camera | Positions come only from Phase 2; scale exaggeration always labelled |
| 5 Cosmic Journey | Hierarchical frames, flight, destinations | No visible jitter at any scale; travel-time maths tested; cinematic scale labelled |
| 6 Deep Space | Galaxies, nebulae, imagery | Every image credited and classified |
| 7 Missions and events | SGP4, launches, event calendar | SGP4 matches reference vectors; eclipses match published NASA times; stale data labelled |
| 8 Observatory and AI | Journal, planner, assistant | Works offline; assistant cites sources; external AI off by default |
| 9 Release | Audit, performance, battery, packaging | Section 12 of the brief passes on hardware |

Cosmic Science content (Module C) has no phase in the brief. It is scheduled with Phase 6, which shares its
rendering and imagery work.

## 4. Technical risks

### Numeric precision at scale (highest risk)

Smallest representable step at each distance:

| Distance from origin | Float32 (GPU) | Float64 (CPU) |
|---|---|---|
| Moon | 32 m | 0.06 µm |
| 1 AU | 16 km | 0.03 mm |
| Neptune, 30 AU | 524 km | 1 mm |
| Proxima Centauri | 4.3 million km | 8 m |
| Sagittarius A* | 118 AU | 33 km |
| Andromeda | 15 000 AU | 4 200 km |
| Edge of observable universe | 3 900 light-years | 0.46 AU |

One coordinate space cannot work, even in Float64. Mitigation:

1. Each frame (universe, galaxy, star system, planetary system, body) stores Float64 positions relative to its parent.
2. The camera belongs to one frame. Positions are composed through the nearest common ancestor.
3. The camera is subtracted in Float64 on the CPU; only camera-relative Float32 values reach the GPU.
4. Reversed-Z infinite projection, with separate depth ranges for near and far scenes.
5. Visual scaling is a render-time transform. It never writes back to scientific coordinates.

### Other risks

| Risk | Mitigation |
|---|---|
| Wrong time scale (UTC/UT1/TT/TDB) gives plausible but wrong skies | Distinct Swift types per time scale, so mixing them does not compile |
| UT1-UTC and future leap seconds cannot be predicted | Bundle a dated table; state the error for far dates |
| Refraction near the horizon depends on weather | Label as approximate below 10° altitude |
| Small bodies and comets drift from cached elements | Show element epoch and age |
| Laptop throttles (no fan) | Render on demand when nothing moves; adaptive quality; long-run tests |
| Shaders compiled at launch slow startup | Measured in System Check; precompile once Xcode is installed |
| Light-pollution and weather data licences | Kept optional; see [DATA_SOURCES.md](DATA_SOURCES.md) |

## 5. Limits stated up front

- Most spacecraft do not publish live telemetry. Positions will be labelled as predicted from an ephemeris.
- A Mac without GPS gets a Wi-Fi-derived location. The reported accuracy will be shown.
- Beyond the Local Group, 3D structure is a reconstruction and will be labelled as one.
