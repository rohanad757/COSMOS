# COSMOS

Your personal universe explorer: a native macOS astronomy app built on real data and tested calculations.

**Status: phases 1 to 5 of 9 are built, with the gaps listed in the progress notes. Phase 6 is in progress.** COSMOS shows a sky map of the Sun, Moon, planets and 118,217 stars
at positions validated against JPL Horizons and Gaia, with the 88 constellations and 12,160 galaxies, nebulae and star clusters. Cosmic Journey shows the solar system in 3D, at true
sizes and distances, in front of the real Milky Way, with real pictures on every planet except Mercury and Venus, and a spaceship that also flies to Proxima Centauri, the centre
of the Milky Way and the Andromeda Galaxy.
See [PROGRESS.md](PROGRESS.md).

## Sky map controls

| Action | How |
|---|---|
| Look around | Drag, or arrow keys |
| Zoom | Scroll, pinch, or + and - |
| Select | Click; Escape clears |
| Pause or run time | Space |
| Find something | Search field: planet, constellation, star, galaxy or nebula by name; HIP, Messier, NGC or IC number |
| See a telescope picture | Zoom in on a famous object; click it for the credit and a larger view |
| Show or hide lines, names, borders, galaxies, pictures, grids | Sky > Show |

The Sky menu has zoom, time and display options too.

## 3D solar system controls

| Action | How |
|---|---|
| Go to a planet | Double-click it, or Solar System > Go To |
| Turn the camera | Drag, or arrow keys |
| Zoom | Scroll, pinch, or + and - |
| Select | Click; Escape clears |
| Pause or run time | Space |
| Show or hide orbits, names, faint stars, the Milky Way, latitude and longitude | Solar System > Show |

## Spaceship controls

Choose **Solar System > Board Spaceship** (Shift-Command-B). Then double-click a planet or use **Fly To**.

| Key | Effect |
|---|---|
| W, S | Forward, backward |
| A, D | Left, right |
| Space, Control | Up, down |
| Shift | Five times faster |
| Drag or arrow keys | Look around |
| Escape | Pause and menu |

The keys can be changed in Settings. **Scientific** flight stays below light speed and keeps distance, speed and time true to each other.
**Cinematic** flight takes seconds; distances stay true, but nothing can travel like that.

**Fly To** also reaches Proxima Centauri, Sagittarius A*, the Milky Way seen from outside, and the Andromeda Galaxy. A scientific flight can
reach Proxima Centauri. The others are too far for any speed below light speed before 2149, when the planetary data ends.
Galaxies and the black hole are reconstructions from published measurements, not photographs.

## Cosmic Science

Black holes, gravitational lensing, neutron stars and pulsars are ready; six more topics are planned. The neutron star shows how gravity lets
you see part of its far side, and the pulsar shows when its beams reach you. Drag either up or down to look from another angle. Drag the black hole to move around it, or drag the light
source behind the lens. The simulations are calculated from general relativity and are labelled as simulations. Every measurement
names its paper. Real pictures from the Event Horizon Telescope, Webb and Hubble are shown separately, with their credit:
EHT Collaboration; ESA/Webb, NASA & CSA, G. Mahler, acknowledgement M. A. McDonald. All CC BY 4.0.

## Build and run

Needs an Apple silicon Mac with macOS 15 or later and Swift 6 (Xcode or the Command Line Tools).

```bash
Scripts/build-app.sh
```

```bash
open ~/Library/Developer/CosmosBuild/COSMOS.app
```

```bash
Scripts/test.sh
```

Build output is kept in `~/Library/Developer/CosmosBuild`, not in the project. iCloud adds metadata to files in a synced
Desktop, and that breaks the app's code signature. Set `COSMOS_BUILD_DIR` to use another folder.

`swift run` also starts the app, but unsandboxed; the System Check in Settings will say so.

## Documents

- [Implementation plan](docs/IMPLEMENTATION_PLAN.md): environment, library choices, phases, risks
- [Architecture](docs/ARCHITECTURE.md): modules, folder structure, security model
- [Accuracy](docs/ACCURACY.md): measured differences from JPL Horizons and Gaia, and their causes
- [Data sources](docs/DATA_SOURCES.md): licences, limits, and what is still unconfirmed
- [Progress](PROGRESS.md): what is done, tested and outstanding

## Credits

Planet positions: JPL DE440s (NASA/JPL-Caltech, NAIF). Time and coordinate routines: ERFA, derived from the IAU SOFA library.
Earth rotation: IERS finals2000A, from the US Naval Observatory.
Sizes, tilts and rotation: IAU Working Group on Cartographic Coordinates and Rotational Elements, 2015 report, as published by NASA/JPL NAIF.
Saturn's rings: NASA/NSSDCA fact sheet.
Surface maps: Earth, NASA Earth Observatory (Blue Marble). Moon, NASA's Scientific Visualization Studio. Mars, USGS Astrogeology and NASA Ames.
Jupiter, Saturn, Uranus and Neptune, NASA/ESA Hubble, OPAL programme (PI: Simon, GO13937), STScI, CC BY 4.0, modified for COSMOS. Pluto, NASA/Johns Hopkins University Applied Physics Laboratory/Southwest Research Institute
(see [Resources/Maps/SOURCE.md](Resources/Maps/SOURCE.md)). NASA and USGS do not endorse COSMOS.
Milky Way: NASA/Goddard Space Flight Center Scientific Visualization Studio, Gaia DR2: ESA/Gaia/DPAC. Scan of Saturn's rings: NASA/JPL/Space Science Institute
(see [Resources/Space/SOURCE.md](Resources/Space/SOURCE.md)).
Stars: Hipparcos and Tycho Catalogues, credit ESA, CC BY-NC 3.0 IGO, modified for COSMOS (see [Resources/Stars/SOURCE.md](Resources/Stars/SOURCE.md)).
Constellations and star names: Stellarium's team, "Modern (IAU)" sky culture, CC BY-SA 4.0, modified for COSMOS
(see [Resources/Constellations/SOURCE.md](Resources/Constellations/SOURCE.md)). Star names approved by the IAU Working Group on Star Names.
Telescope pictures: ESA/Hubble, ESO and NOIRLab, CC BY 4.0, reduced for COSMOS. The credit of each picture is shown with it and listed in
[Resources/Pictures/SOURCE.md](Resources/Pictures/SOURCE.md). Placed with Gaia DR3 (ESA/Gaia/DPAC, CC BY-NC 3.0 IGO).

Galaxies, nebulae and star clusters: OpenNGC, by Mattia Verga and contributors, CC BY-SA 4.0, modified for COSMOS. Globular
clusters: Harris 1996 (2010 edition), https://physics.mcmaster.ca/~harris/mwgc.dat (see [Resources/DeepSky/SOURCE.md](Resources/DeepSky/SOURCE.md)).
The position and motion of Proxima Centauri, and a sample in the test data, are from Gaia DR3, credit ESA/Gaia/DPAC, CC BY-NC 3.0 IGO. Test data also includes the IAU Catalog of Star Names (2022), CC BY.

**The star data may not be used commercially.** Selling COSMOS would need a licence from ESA.

## Privacy

COSMOS runs in the App Sandbox. This version cannot use the network or your files.
It asks macOS for your location only if you choose "Current location" in Settings, and never writes that location to disk.
Its settings are stored in `~/Library/Containers/app.cosmos.explorer`.
