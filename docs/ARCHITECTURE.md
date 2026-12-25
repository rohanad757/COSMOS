# Architecture

## Modules

Dependencies point downwards only. The compiler enforces this because each module is a separate package target.

```
Cosmos (executable: @main only)
  └─ CosmosUI            SwiftUI views, AppCoordinator, theme
       ├─ CosmosAstronomy     Time scales, ephemeris, stars, coordinates
       │    └─ CERFA          ERFA 2.0.1, unmodified C source
       ├─ CosmosScience       Physics and text of Cosmic Science
       ├─ CosmosJourney       Flight, routes and travel times (on top of CosmosAstronomy)
       ├─ CosmosOrbits        SGP4, ground stations, passes. Knows nothing of files or the network
       ├─ CosmosMissions      Downloader, and readers for CelesTrak, Horizons, launches and antennas
       ├─ CosmosLocation      Core Location behind a protocol
       ├─ CosmosPersistence   SQLite, migrations, repositories
       ├─ CosmosRendering     Metal context and renderers
       ├─ CosmosSecurity      Entitlement audit
       └─ CosmosCore          Domain types. Imports Foundation only
```

Added in later phases:

| Module | Phase | Contains (names from the brief) |
|---|---|---|
| CosmosObservatory, CosmosAssistant | 8 | ObservatoryRepository, AIService |

Modules are created when they have real content, not before.

## Folder structure

```
Package.swift
Sources/<Module>/        one folder per module
Tests/<Module>Tests/     tests mirror modules
Resources/               Info.plist, entitlements, shaders, ephemeris, stars, constellations, deep-sky objects, sky survey, surface maps, landscapes, constellation drawings, Earth orientation,
                         licences
Scripts/                 build-app.sh, test.sh, build-star-catalogue.py, build-constellations.py, build-deep-sky.py, build-deep-stars.py, prepare-sky-scenery.swift, prepare-survey.sh,
                         prepare-surface-maps.swift
docs/                    this folder
```

## Key decisions

- **Swift 6 language mode.** Data races are compile errors. The database is an actor; UI state is on the main actor.
- **Dependency injection by initialiser.** `AppEnvironment` is the only place that creates concrete services. No singletons.
- **SQLite used directly**, through a small wrapper. All values are bound parameters.
- **Migrations are append-only and transactional.** A database written by a newer version is refused, not modified.
- **A damaged database is never deleted.** The app runs on temporary storage and tells the user.
- **Every value carries its classification** (`DataClassification`): observation, catalogue, calculated, predicted,
  reconstruction or simulation.

## Sky map

`SkyMapModel` (time, camera, selection) → `SkySceneBuilder` (what is visible, labels) → `SkyScene` (plain values) → `SkyRenderer` (Metal).

- **Two passes.** The first adds up light in physical proportions (air, stars, Milky Way, planets, ground). The second turns it into screen colours
  for the eye's adaptation at that moment, then draws lines and names. So stars fade in as the sky darkens, without a special case.
- **`SkyAtmosphere` calculates the air once** into a table (0.1 s, in the background); `SkyConditions` turns Sun and Moon into adaptation and the
  faintest visible star. The GPU and the details panel use the same numbers, and a test compares them.
- **Tycho-2 is a file in 732 cells**, mapped into memory. Only cells in a close view are read.
- **`SkyPlanner` works out the night in the background:** `SkyTimes` finds rising, setting and twilight for the strip and the chart.
- **A 3D view connects to its model only when it enters a window** (`OnDemandMetalView.connect`), and lets go only of what is still its own. SwiftUI sometimes builds a view and closes it unseen.
- **One search field for the whole window** (`SectionSearch`). Two sections with a `searchable` of their own crash AppKit when one follows the other.
- **Controls float over the sky** (`SkyDock`, `SkyTimeStrip`, `SkyObjectCard`) and are ordinary SwiftUI; the map does not know them.
- **The GPU places the stars.** It gets their directions once per tenth of a simulated day and one rotation per picture,
  so 118,217 stars cost the CPU almost nothing. Planets, labels and clicks use the same mathematics on the CPU, and tests compare the two.
- **Constellation lines are star numbers, not coordinates**, so they follow the stars as they move. Lines and borders are
  cut into short pieces that the GPU turns, refracts and draws as smooth quads.
- **Galaxies, nebulae and clusters appear by prominence.** Bright, large, named and Messier objects show in wide views, the
  others when zoomed in. The CPU picks them; the GPU draws their outlines at the catalogue's size and angle.
- **New map options are not mistaken for switched-off ones.** The settings also store which options the version knew.
- **One projection (stereographic)** for every zoom level. It keeps shapes undistorted and has no edge at 90°.
- **Pictures are drawn on demand.** The map redraws just before the sky has moved a quarter of a pixel, or at least once
  a second, and runs at 60 frames per second only while something moves.

- **The real sky is a survey cut into HEALPix tiles.** `SkyTile` knows where each lies, `SkySurvey` chooses the order whose pixels match the screen
  and the tiles in view, and `SurveyTextures` holds up to about 160 of them. Each is stretched over 16 × 16 squares whose corners go through the same
  steps as the stars (aberration, refraction, projection), so images and stars cannot drift apart. Until a sharp tile arrives, part of a coarser one fills its place.
- **Sharper tiles come through `TileDownloader`,** which uses the same `SecureTransport` and list of approved hosts as Space Missions, but its own switch, folder and pauses.

## Spaceship

`Flight` (CosmosJourney: place, view, speed, journey) ← `SolarSystemModel+Ship` (keys, clock, instruments) → the same scene and renderer.

- **The ship is stored relative to the body it is near.** So it keeps up with that body, and small steps stay exact far from the Sun.
- **`Landmark` names every place the ship can be near:** a body of the solar system or a `DistantPlace` (Proxima Centauri, Sagittarius A*,
  Milky Way, Andromeda). Offsets from the nearest one carry the precision; a Float64 position from the Sun alone has steps of 4,000 km
  at Andromeda. Routes are measured from the nearer end for the same reason.
- **Three scales in one picture.** Bodies in kilometres from the camera; stars as direction and distance in light-years, moved by the ship's
  place on the GPU; galaxies in kiloparsecs on the axes of their own disc.
- **Galaxies are computed, not images.** `GalaxyModel` (CosmosAstronomy) turns published numbers into a map of old stars, young stars and dust.
  The GPU adds up light along each line of sight at a quarter of the resolution. Exposure adapts to the surroundings.
- **A scientific journey is a function of the date**, not a sum of steps. It cannot drift, and time running backwards retraces it.
- **A cinematic journey is a function of the seconds watched.** Speed follows the height above the ground at both ends.
- **Instruments are updated 5 times a second**, the picture 60 times. Laying out the window costs more than drawing the scene.
- **Keys come from the view's own events.** COSMOS does not monitor the keyboard, and lets go of all keys when it loses focus.

## Cosmic Science

`CosmosScience` holds the physics (`BlackHole`, `LightPath`, `GravitationalLens`, `Universe`) and the text of each topic (`TopicContent`). It
depends on nothing else, so both can be tested alone. `ScienceRenderer` and `Science.metal` draw the simulations: the GPU follows the light of every
pixel backwards with the same steps as `LightPath`, and tests compare the two. The views are in `CosmosUI/CosmicScience`.

- The black hole is drawn with one sample per pixel while something moves, and once more with four when it rests.
- Lengths are in GM/c² or Einstein radii, so one picture holds for every mass.
- Scrolling over a simulation scrolls the page.
- Neutron stars and pulsars (`NeutronStar`, `SpinGeometry`, `PulsarBeam`, `Pulsar`) are drawn by `SpinningStarRenderer` and `ScienceStars.metal`. The
  exact light paths are calculated once per star in Swift, and the GPU looks them up in a table.
- `SpinClock` is a value that gives the position in the turn for any moment. The picture and the marker on the curve both read it, so they agree
  without telling each other anything. Core Animation moves the marker; doing it in SwiftUI took four times as much CPU.
- One turn always takes four seconds, so nothing flashes more than once in two seconds, whatever pulsar is chosen.
- A new topic needs a `TopicContent`, a simulation view, and a case in `ScienceTopic.content` and `TopicPage.simulation`.

## 3D solar system

`SolarSystemModel` (time, camera, selection) → `SolarSystemSceneBuilder` → `SolarSystemScene` → `SolarSystemRenderer`.

- **Positions stay in Float64 kilometres on the CPU.** Everything is made relative to the camera before it becomes Float32 for
  the GPU, so nothing jitters near a planet 6 billion kilometres from the Sun.
- **Planets are not meshes.** For every pixel the GPU calculates where the line of sight meets the flattened ball and the ring
  plane. Outlines are exact at any zoom, and shadows follow from the same geometry.
- **Surface maps come in two sizes.** `SurfaceMapStore` loads a small one (1,024 pixels wide) for any body that is more than a dot,
  and the full one only while the body is large on screen. Files are decoded in the background, and full maps are dropped when no
  longer needed: all five together would take about 500 MB. If a map cannot be opened, the body stays plain and the view says so.
- **The size of a pixel on the map is calculated**, not left to the GPU, which would draw a line where the map's edges meet.
- **Depth is 1 km divided by distance.** Float32 then has the same relative precision from 1 km to 200 AU, so one picture needs
  no separate near and far passes.
- **Nothing is enlarged.** Bodies too small to see become dots, and the view says so.
- **The sky map and the 3D view share** the on-demand drawing (`OnDemandMetalView`), the label layout and the time controls.

## Names in the brief and in the code

| Brief | Code |
|---|---|
| TimeEngine | `AstronomicalTime`, `Epoch<Scale>` |
| EphemerisService | `SPKKernel` |
| StarCatalogueService | `StarCatalogue` |
| DeepSpaceCatalogue | `DeepSkyCatalogue`, `ConstellationCatalogue`, `SurveyMap` |
| DataProviderManager | `Downloader`, `NetworkPolicy`, `DownloadRepository` |
| SatelliteTrackingService | `SGP4`, `SatelliteSwarm`, `TrackerModel`, `PassFinder`; in the sky map `SkyWatch` and `SkySatellites`, which only read saved orbits |
| (not named) Earth rotation, time zones | `EarthOrientationTable`, `TimeZoneFinder` |
| (not named) Music in Live Universe | `MusicPlayer`, `MusicLibrary`; `AppCoordinator` decides when it plays |
| CoordinateEngine, AstronomyEngine | `AstronomyEngine` |
| SolarSystemRenderer | `SolarSystemRenderer`, fed by `SolarSystemSceneBuilder` and `SolarSystemModel` |
| SkyMapRenderer | `SkyRenderer`, fed by `SkySceneBuilder` and `SkyMapModel` |
| LocationManager | `CoreLocationProvider`, `LocationModel` |
| SettingsManager | `SettingsRepository` |

## Security model

- App Sandbox and hardened runtime are on from the first build.
- An entitlement is added only in the phase that uses it.
- All network traffic goes through one `Downloader`. It asks only hosts on the list of data providers, only over HTTPS, without cookies,
  only while Space Missions is open and the setting allows it, and never more often than a provider permits, even after a restart.
  No request contains the location.
- The approved list lives in `EntitlementPolicy`. The build script and the running app both compare against it.

| Entitlement | Phase | Reason |
|---|---|---|
| `app-sandbox` | 1 | Isolation |
| `personal-information.location` | 2 | Sky from the current location, with permission |
| `network.client` | 7 | Outbound HTTPS to listed providers |
| `files.user-selected.read-only` | 6 | Read the one music file the user picks in macOS's own window. COSMOS then plays its own copy, so it needs no lasting access |
| `files.user-selected.read-write` | 8 | Import photographs, export records the user picks |
