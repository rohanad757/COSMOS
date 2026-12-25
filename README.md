# COSMOS

Your personal universe explorer: a native macOS astronomy app built on real data and tested calculations.

**Status: phases 1 to 5 of 9 are built, with the gaps listed in the progress notes. Phases 6 and 7 are in progress.** COSMOS shows a sky map of the Sun, Moon, planets and 2.5 million stars
at positions validated against JPL Horizons and Gaia, with the 88 constellations and 12,160 galaxies, nebulae and star clusters. Cosmic Journey shows the solar system in 3D, at true
sizes and distances, in front of the real Milky Way, with real pictures on every planet except Mercury and Venus, and a spaceship that also flies to Proxima Centauri, the centre
of the Milky Way and the Andromeda Galaxy.
Space Missions tracks about 17,000 satellites and 16 distant spacecraft, tells when a space station crosses your sky, and lists the next launches.
See [PROGRESS.md](PROGRESS.md).

## Sky map controls

The sky is as bright as it would be at the shown time and place: daylight, twilight, moonlight and the Milky Way are calculated.
The ground is a photograph from South Africa, not your own surroundings; choose another one, or none, in the display menu.

| Action | How |
|---|---|
| Look around | Drag, or arrow keys |
| Zoom | Scroll, pinch, or + and - |
| Select | Click; Escape clears |
| Go to an object and fill the view with it | Double-click, or Go Closer in its card |
| Move through the day and night | Drag the strip at the bottom; the arrows beside the date change the day |
| See when it rises, stands highest and sets | Select it; the chart is in its card |
| Red light for observing outdoors | The eye in the dock |
| Show only the sky | Shift-Command-H |
| Play your own music | The note in the dock, or Settings > Music: choose a file (MP3, M4A, WAV, AIFF, FLAC). Shift-Command-M switches it on and off |
| Pause or run time | Space |
| Find something | Search field: planet, constellation, star, galaxy or nebula by name; HIP, Messier, NGC or IC number |
| See real nebulae and galaxies | Zoom in, or Go Closer; try M42, M31, the Horsehead Nebula or the Veil Nebula |
| See the Space Station and bright satellites | Show in the panel at the top left goes to the next pass; Next Visible Pass in a satellite's card does the same for others. Search for "ISS" or a satellite's name |
| Show or hide satellites, lines, names, drawings, borders, the real sky, grids, daylight, ground | The dock, or Sky > Show |

The Sky menu has zoom, time and display options too.

Satellites need orbits that Space Missions saved. Open it once with internet access, and every few days after that. Live Universe itself never downloads them.
They are predictions, and appear only while the Sun lights them and the sky is dark enough. They are hidden when time runs faster than 10 minutes per second.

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

## Space Missions

| Page | What it shows |
|---|---|
| Satellites | Earth in 3D with the satellites of the list you choose. Click one for its orbit, double-click to follow it, or look out from it |
| Passes | When a satellite can be seen from your location in the next days, with a chart of the sky |
| Deep Space | 16 spacecraft from Parker Solar Probe to Voyager 1, and which of them NASA's antennas are talking to now |
| Launches | The next launches, as exact as the source states them |
| People | Who is in space, and for how long |

Satellite and spacecraft positions are predictions, not live telemetry; each shows the age of its data. The Missions menu has all controls.
Data: CelesTrak (Dr. T.S. Kelso), JPL Horizons, NASA's Deep Space Network, and Launch Library 2 by The Space Devs.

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

`Scripts/make-dmg.sh` packs the app into a disk image in Downloads, for dragging it to Applications. The logo is drawn by `Scripts/make-icon.swift`.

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
Stars: Hipparcos and Tycho Catalogues, credit ESA, CC BY-NC 3.0 IGO, modified for COSMOS. Fainter stars: Tycho-2, Høg et al. 2000, credit ESA (see [Resources/Stars/SOURCE.md](Resources/Stars/SOURCE.md)).
Constellations and star names: Stellarium's team, "Modern (IAU)" sky culture, CC BY-SA 4.0, modified for COSMOS
(see [Resources/Constellations/SOURCE.md](Resources/Constellations/SOURCE.md)). Star names approved by the IAU Working Group on Star Names.
Constellation drawings: Johan Meuris, from Stellarium, Free Art License 1.3 (see [Resources/Artwork/SOURCE.md](Resources/Artwork/SOURCE.md)).
Landscapes: Greg Zaal, Poly Haven, CC0, modified for COSMOS (see [Resources/Landscapes/SOURCE.md](Resources/Landscapes/SOURCE.md)).
Real sky: Digitized Sky Survey, STScI/NASA, coloured by CDS, Strasbourg, CC BY-NC-SA 4.0; full credit in [Resources/Survey/SOURCE.md](Resources/Survey/SOURCE.md).

Galaxies, nebulae and star clusters: OpenNGC, by Mattia Verga and contributors, CC BY-SA 4.0, modified for COSMOS. Globular
clusters: Harris 1996 (2010 edition), https://physics.mcmaster.ca/~harris/mwgc.dat (see [Resources/DeepSky/SOURCE.md](Resources/DeepSky/SOURCE.md)).
The position and motion of Proxima Centauri, and a sample in the test data, are from Gaia DR3, credit ESA/Gaia/DPAC, CC BY-NC 3.0 IGO. Test data also includes the IAU Catalog of Star Names (2022), CC BY.

**The star data and the sky survey may not be used commercially.** Selling COSMOS would need licences from ESA and the owners of the survey.

## Privacy

COSMOS runs in the App Sandbox and cannot read your files, except a music file that you choose; it keeps a copy of that one for itself. It downloads data over HTTPS from five services. Four are used only while Space Missions is open:
celestrak.org, ssd.jpl.nasa.gov, eyes.nasa.gov and ll.thespacedevs.com. The fifth, alasky.cds.unistra.fr, is used only while you zoom in Live Universe, and learns
which part of the sky you look at. COSMOS sends no location and nothing about you. Settings > Internet has a switch for each of the two and deletes what was downloaded.
Without internet Live Universe shows its built-in images, and Space Missions what it already has. Everything else never needs it.
It asks macOS for your location only if you choose "Current location" in Settings, and never writes that location to disk.
Its settings are stored in `~/Library/Containers/app.cosmos.explorer`.
