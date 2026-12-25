# Progress

## Version 0.2.0 as a setup file, with a logo (2026-12-25)

- Logo: a ringed planet and a star, drawn by `Scripts/make-icon.swift` in every size macOS needs. An illustration, not a real planet.
- `Scripts/make-dmg.sh` builds the app and packs it into a disk image of 212 MB with a shortcut to Applications. It contains no music.
- Checked: the image is intact, the signature and the four permissions are right, macOS shows the logo, and the app starts from the image.
- Not done: the full tests were not run for this build, at the user's request. All 357 passed shortly before; after that only the start folder and texts of the
  music file window changed (13 related tests passed), and the logo was added.
- Not notarised by Apple, which needs a paid developer account. It opens on this Mac; other Macs will warn or refuse.

## Music in Live Universe (2026-12-25)

The user wanted the theme of the film *Interstellar* when Live Universe opens. It is copyrighted, so COSMOS does not contain or download it. It plays a file that the user chooses.

| Change | How it was checked |
|---|---|
| Fades in within 3 seconds when Live Universe opens, fades out and pauses on leaving, and repeats at its end | Tests with a silent stand-in, for every section |
| COSMOS keeps its own copy; a file that cannot be played does not replace the present one; removing leaves the original alone | Tests |
| Note in the dock with switch and volume, Settings > Music, Sky menu | Note, its panel and the menu seen in the running app |
| New permission: read files the user picks (`files.user-selected.read-only`) | The build script compares the list; the file window opens in the running app |
| The user's own file, a 51-minute MP3 | Opened and played without sound by the real player, outside the sandbox |

All 357 tests pass, run in parts. Music files are in `.gitignore`, because the repository is public.

In the installed app the user's file starts by itself when COSMOS opens in Live Universe, stops in Space Missions and starts again on return; macOS reported
the sound output each time. The file was put into the app's own folder by hand, at the user's request.

### Not checked

- Choosing a file in the file window of the installed app. macOS does not let test tools click there.

## Satellites in Live Universe (2026-12-25)

The Space Station and about 170 bright satellites cross the sky map, calculated for the user's place and time from the orbits that Space Missions saved.
Live Universe reads these files and never downloads them.

| Change | How it was checked |
|---|---|
| Satellites at their true place, moving smoothly, only when sunlit and the sky is dark enough | The Space Station against JPL Horizons, by calculation and in the drawn picture; tests by day, in Earth's shadow and with old data |
| Path of the selected satellite with times, dim in Earth's shadow | Against the pass calculation; test picture; running app |
| Panel with the next visible pass of the Space Station; Show goes there and follows it | Test; running app |
| Search, click, card with distance, height, sunlight and age of the data; Next Visible Pass | Tests; the card in the running app |
| Switch in the dock and in Sky > Show | Running app |
| The view stops following a satellite that sets, instead of turning into the ground | Found in the running app, fixed, test added |

All 352 tests pass, run in parts. The app is 228 MB and has the same three permissions.

### Not checked

- A real pass with one's own eyes, or against another program.
- Searching and clicking on a satellite by hand in the running app, and frames per second with the window in view.

## The real sky instead of pictures (2026-12-25)

The user did not want single pictures in Live Universe, but raw stars, the galaxy and the actual nebulae, from real data. The 36 pictures are gone. One continuous
survey of the whole sky takes their place, untouched, with the 2.5 million catalogue stars on top.

| Change | How it was checked |
|---|---|
| Nebulae, galaxies and dust in the sky itself, without frames | Test pictures looked at from 60° to 0.5°: Orion, Horsehead, Rosette, Veil, Andromeda, Whirlpool, Pleiades, Cygnus |
| Everything in its true place, not mirrored | Known stars on 14 tiles at full detail: 1.0″ median, 2.6″ at most. 454 of 457 stars in the built-in map |
| No gaps anywhere, from 100° to 0.3° | Test |
| Sharper images load while zooming; coarse ones fill in until then and without internet | Tests, and real downloads in the test pictures |
| Switch in Settings > Internet; nothing is asked for without it, by day, or outside the picture | Tests |
| Kept images are used again and limited to 500 MB; pauses after errors | Tests |
| Symbols, star numbers and constellation lines make way in close views | Test; test pictures |
| In the installed app | Orion Nebula reached by double-click and seen sharp; switching the images off showed the softer built-in ones, switching on the sharp ones again |

All 340 tests pass, run in parts. The app is 227 MB and has the same three permissions. Close to the Orion Nebula a picture took about 6.5 ms of processor and 4 ms of GPU
time; 60 per second need less than 16.7 ms each. With sharp images loaded COSMOS used 376 MB of memory.

One test, a flight in Cosmic Journey, cannot run while the Mac is locked, because macOS then stops continuous drawing. It failed for that reason, with the last committed version
too, and passed after unlocking. It is now skipped on a locked Mac, with the reason shown.

### Not checked

- Dragging and pinching over the real sky by hand, and frames per second with the window in view. The window was on another desktop.
- The app without any internet connection. Tests cover it.


## Live Universe rebuilt (2026-12-25)

The user found the sky map too plain next to the paid Stellarium. The sky, the ground, the planets and all controls were rebuilt.

| Change | How it was checked |
|---|---|
| Daylight, twilight, moonlight and night sky calculated from the scattering of light | Against the US Naval Observatory's formula, by day within 25 %, in twilight within 10 %; sky under a full Moon as measured; test pictures and the running app looked at |
| Stars fade in and out with the sky's brightness | Test: the GPU hides the same stars as the calculation says the eye loses |
| 2.4 million more stars in close views (Tycho-2) | 67 stars against Gaia: 0.16″ median, 90 % within 0.65″ |
| Milky Way, real surfaces of planets and Moon, Saturn's rings, Earth's shadow on the Moon | Test pictures; Saturn seen in the running app. Shadow against the eclipse of 7 September 2025 |
| Photographed ground: hilltop or desert, both in South Africa | Test: the hills hide what is behind them |
| 85 constellation drawings | Test: held by their stars, not mirrored. Not seen in the running app |
| Card for the selected object with rising, highest point, setting and a chart of the night | Against Naval Observatory times for two places and three dates, within a minute; seen in the running app |
| Strip of the day and night, "Show Tonight", dock, red night light, hiding all controls | Laid out off screen at two sizes; strip, dock and "Show Tonight" seen in the running app |
| Search steps back after a close view | Test |

**A crash was found and fixed.** Going from Live Universe straight to Space Missions ended the app, because both sections added a search field to
the toolbar. macOS had recorded five such crashes that day. The window now has one shared search field, and `WindowTests` opens
every section after every other one in a real window. In the installed app, Live Universe to Space Missions and back was tried too, without a crash.

**A second fault came with that fix, and is fixed too.** After Live Universe or Space Missions, Cosmic Journey redrew only about once a second when
dragged or zoomed. Live Universe did the same after Cosmic Journey, and so did the Deep Space page. SwiftUI builds views that it never shows, and closing
such a view cut the visible one off from its controls. A view now connects only when it appears in the window. `ResponseTests` checks all four 3D
views after every other section; it fails with the old code.

All 334 tests pass. The app is 222 MB and still has three permissions: sandbox, location and outgoing connections. The running test copy had no
network connections and used about 6 % of one CPU core in real time, with 430 to 530 MB of memory.

### Not checked

- Frames per second on screen. In tests a picture took the GPU 1 to 13 ms, with other tests running at the same time; 60 per second needs less than 16.7 ms.
- Red light, drawings, hiding the controls, and dragging the time strip in the running app. They pass automated tests or were looked at off screen.

## Phase 7: Space Missions and Events (started 2026-12-25)

Space Missions is built and works with live data. Celestial Events is not started.

### Done and checked

| Item | How it was checked |
|---|---|
| Satellite orbits (SGP4 and SDP4, own Swift code) | All 666 computable results of the published test set (AIAA 2006-6753) within 0.0001 m |
| Space Station against NASA | JPL Horizons: 0.2 km apart at the date of the orbit data, 2.1 km after 21 hours, 5.7 km after 47 hours. Passes over Greenwich agree |
| 3D view of up to 16,975 satellites | Test: each satellite in front of Earth is drawn where the calculation puts it. The full list seen in the running app |
| Follow a satellite, look out from it, its orbit, ground track and circle of visibility | Tests of the geometry; test pictures. Following and looking out seen in the running app |
| Passes with sky chart | Tests of order, limits and directions of the chart; seen in the running app |
| 16 spacecraft in the solar system with paths and milestones | Voyager 1 drawn at JPL's position to 1 km; all 16 seen in the running app |
| Spacecraft milestones | Dates compared with the notes in JPL Horizons |
| NASA's antennas: who is on the radio now | Seen in the running app. A status older than 10 minutes is not shown |
| Launches and people in space | Tests with real answers; seen in the running app |
| Downloads | Tests: waiting times, errors, refused hosts, switched off, old data kept. Only the four listed services; nothing before Space Missions is opened |
| No internet | Test: stored data stay visible with their age and the reason |

With all 16,975 satellites the app used 3 to 15 % of one CPU core in the background and 360 MB of memory. The frame rate on screen was not measured.
All 311 tests pass. The app has three permissions now: sandbox, location and outgoing connections.

### Not checked or not done

- Search, dragging, scrolling and pinching in Space Missions were not tried by hand. The off switch and "Delete Downloaded Data" were tested automatically only.
- Satellites have no brightness: the data does not contain it, so COSMOS does not guess.
- Clouds are not considered in passes.
- Spacecraft telemetry is limited to what NASA's antenna status shows: which spacecraft, which antenna, data rate.
- MAVEN is left out, because NASA has had no contact with it since 6 December 2025.

## Phase 6: Deep Space (started 2026-12-25)

Live Universe shows the real sky from the Digitized Sky Survey; it replaced 36 single telescope pictures (see the top of this page). Cosmic Science has four of its ten topics: black holes, gravitational lensing, neutron stars and pulsars.

### Done and checked

Cosmic Science, black holes and gravitational lensing. Each has an explanation, observations, a simulation, measurements and sources:

| Item | How it was checked |
|---|---|
| Bending of light by a black hole | Against the known series far away (1 part in 10 million), the known limit close by, and a separate step-by-step calculation |
| Size of the dark disc | Synge's formula; on the drawn picture to within 1.5 pixels at three distances. For M87* and Sagittarius A* it lies within the errors of the rings measured by the Event Horizon Telescope |
| Stars behind the hole | Drawn where the separate calculation puts them, to 0.006 radians |
| Disc of gas | Brightness formula against a numerical integration of Page and Thorne's equations; the approaching side is brighter in the picture |
| Lens images, ring and cross | Pixels of test pictures against the lens equation; magnification against the known formula |
| Einstein radius of NGC 6505 | From its stars' speeds 2.3″, with 2.1″ to 2.6″ allowed by their error; Euclid measured 2.5″ |
| Real pictures of M87*, Sagittarius A* and an Einstein ring | Tests that each has its shape, credit, link and note of changes; laid out off screen and looked at; M87* and the Einstein ring seen in the running app |
| Pages, controls and links between them | Seen in the running app with clicks; dragging and arrow keys by tests with the events macOS sends |

Drawing a black hole took 3 to 6 ms of GPU time per quick picture in tests, and 10 to 25 ms for the smooth one drawn once things rest.
COSMOS used 126 MB of memory on the lensing page and had no network connections.

Cosmic Science, neutron stars and pulsars:

| Item | How it was checked |
|---|---|
| Light leaving a neutron star | Exact integral against the separate step-by-step calculation (2 parts in 100,000) and Beloborodov's published formula; for the Sun it gives half of the known 1.75″ |
| Picture of the star | Its size to 0.06 km; a spot on the far side appears where the step-by-step path puts it, and not at all without gravity |
| X-ray curve of the hot spots | Within 3 % of Beloborodov's formula for a small spot; smooth |
| Pulsar beam and pulses | Angles against the spherical law of cosines; length of a pulse against its brightness; picture and curve flash together, in tests and in the running app |
| Age, magnetic field and power of five pulsars | The values printed in the ATNF catalogue, to their printed digits |
| Pages and controls | Seen in the running app: both pages, turning, stopping, "Two Pulses". Dragging and arrow keys by tests with the events macOS sends |

While the star turns, COSMOS used 6 to 10 % of one CPU core and 150 MB, and 1 to 5 ms of GPU time per picture. Nothing is drawn while the star
stands still, and only four pictures per second while it is scrolled out of sight. With less motion chosen in macOS it does not start by itself.

### A more realistic Cosmic Journey (2026-12-25)

The user found the view unreal: few stars, black and white. Causes: stars fainter than magnitude 6 were left out, stars were
flat discs, planet colours were chosen by eye, and the light of the Milky Way was missing.

| Change | How it was checked |
|---|---|
| 108,000 catalogue stars instead of 5,000, drawn like points in a photograph | Test: light grows by the right factor with magnitude. Orion, Hyades and Pleiades recognised in test pictures |
| Planets as points of light with their real brightness | Within 0.12 magnitudes of published photometry for eight planets |
| Measured colours for the Sun and planets, measured darkening of the edges | Seen in test pictures |
| Sun's glare, hidden when a planet covers the Sun | Test |
| Speed | 1.3 ms per picture on the graphics chip, measured off screen |

Then seven files were added (185 MB downloaded, about 45 MB in the app):

| Change | How it was checked |
|---|---|
| Milky Way from Gaia's stars, behind everything | Test at known places in the sky. It found that the file was stored upside down, which is fixed |
| Clouds on Saturn, Uranus and Neptune; newer clouds on Jupiter | Great Red Spot in the right place; the rest seen in test pictures |
| Ringlets and gaps in Saturn's rings, also in their shadow | Test of known gaps and rings |
| Speed | 0.9 to 4.8 ms per picture on the graphics chip, measured off screen |

All 268 tests pass. The app is now 149 MB. In the running app the Milky Way, orbits, stars and Earth were seen; the giant planets close up were not.

On 2026-12-25 the 3D view failed for the user with `missingFunction("galaxyVertex")`: the app had been rebuilt while an older copy was
open, and that copy read the new drawing code. COSMOS now notices this and asks to be quit and opened again. Installing over an open copy
should still be avoided; `COSMOS_BUILD_DIR` builds somewhere else.
Still missing: clouds on Earth, surfaces of Mercury and Venus, other planets' moons.

### Not done

- Cosmic Science: supernovae, stellar evolution, exoplanets, galaxy formation, dark matter and the expansion of the
  universe. They are listed in the app as planned.
- Not tried in the running app: dragging and pinching on the Cosmic Science pages, and opening their links. The larger view of a picture opened,
  but could not be seen. The window was on another desktop, where only menus, clicks and scrolling work.
- Real pictures on the neutron star and pulsar pages. Three candidates are listed in [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md); none is downloaded.
- The simulated black hole does not spin.

## Phase 5: Cosmic Journey (2026-12-25)

A spaceship to fly through the solar system, to Proxima Centauri, to the centre of the Milky Way, out of it and to Andromeda. No data was downloaded for the distant places: their published numbers are listed in [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md).

### Done and checked

| Item | How it was checked |
|---|---|
| Scientific journeys: constant speed below light speed, meeting the moving planet | Distance, speed and time agree to 1 part in a million; the end is within 0.1 km of the planet's place at arrival, for 5 speeds and 6 destinations. Earth to Mars flown in the running app |
| No journey leads through a planet or the Sun | All pairs of bodies, from several sides, at two speeds |
| Time on board (relativity) | Known factor of 7.0888 at 99 % of light speed |
| Cinematic journeys | Tests: no jumps, end beside the body; flown in the running app |
| Free flight: forward, back, left, right, up, down, faster | Tests only |
| Keys can be changed and are saved | Tests of the choice and the saving; the settings panel was not tried |
| Pause and its menu | Tests; Escape and the menu seen in the running app |
| Keep a body in view, look around, end a journey, return to Earth | Tests; following and Return to Earth used in the running app |
| Boarding and leaving do not move the picture | Tests; boarding seen in the running app |
| No jitter 5 billion km from the Sun | The picture of Pluto moves evenly to within 0.05 point at 192 km/s |
| Coordinates, distances and travel times at the speeds of light, Parker Solar Probe and Voyager 1 | Tests; seen in the running app |
| Places of Proxima Centauri, Sagittarius A* and Andromeda | Proxima within 0.1″ of where Hipparcos saw it in 1991, Andromeda within 1″ of OpenNGC; distances equal the published ones |
| Scientific flight to Proxima Centauri | 42.4 years at 10 % of light speed, 4.3 at 99 %; ends within 100 km of the planned place by the moving star. Started in the running app |
| Journeys that would outlast the planetary data (2149) are refused with the reason | Tests; seen in the running app |
| Cinematic flights to all four distant places and back | Picture by picture: the change of distance never jumps. The flight out of the Milky Way was watched in the running app |
| No jitter 27,000 light-years from the Sun | Steps of 1,000 km beside Sagittarius A* are even to within 1 m |
| Stars shift and change brightness as the ship moves | Pixels of test pictures; from Proxima the Sun stands in Cassiopeia |
| Shape of the Milky Way | Sun's place, bar, and arm radii compared with Reid et al. 2019 |
| Tilt of Andromeda | Projected on our sky, its disc has the observed angle, and the north-western side is nearer |
| Size of the black hole's dark disc | Calculated from its mass, it agrees with the ring that the Event Horizon Telescope measured (51.8 ± 2.3 microarcseconds) |

Measured in the running app during a cinematic flight between planets, hidden and with App Nap off for that launch: 56 to 61 frames per second,
1.1 ms CPU and 2.4 ms GPU per frame. No network connections.

Flight out of the Milky Way: 56 to 61 frames per second, up to 5.6 ms GPU per frame, hidden and with App Nap off for that launch. In a visible window the same launch showed 59 to 60 during a journey; some earlier readings were 16 to 49 while the app was being used by hand. The view draws only when something changes, which may explain them; this was not confirmed.

### Outstanding in phase 5

- Searching for a destination by name. Destinations are chosen from the Fly To menu or by clicking.
- Only one star can be visited. Others would need the same care with distance and radius.

### Not checked

- Arriving at Sagittarius A* and Andromeda in the running app; only test pictures were looked at. Arrival at Proxima Centauri was seen.
- The last three text changes (refusal message, nearest body among the stars, note about reconstructions) in the running app; tests only.
- Steering with keys and the mouse, changing keys, and leaving the ship in the running app. The window was on another desktop, where only menus, clicks and Escape work.

## Phase 4: 3D Solar System (2026-12-25)

The Sun, planets, Pluto and the Moon in 3D, under Cosmic Journey. Every body but the Sun, Mercury and Venus shows pictures
taken by spacecraft.

### Done and checked

| Item | How it was checked |
|---|---|
| True positions around the Sun | 60 Horizons positions and velocities, 1905 to 2090: within 10 m |
| Size, flattening, tilt and rotation (IAU 2015) | 66 Horizons values: the point facing the observer within 0.02°, the pole within 0.003° |
| Orbits, from the ephemeris and not idealised ellipses | Each runs exactly through its body, for three dates per body; seen in the running app |
| Outlines, day and night side, rings, shadows, what hides what | Pixels read back from test pictures and compared with geometry |
| Everything together | The eclipse of 2027-08-02 puts the Moon's shadow on Egypt at 10:07 UTC, with Cairo in partial shadow |
| Camera: go to a body, turn, zoom, two overviews | Tests; going to bodies, turning and selecting used in the running app |
| Time up to one year per second | Used in the running app |
| Surface maps of five bodies, in the right place and not mirrored | Colours at 16 known places read back from test pictures; all five seen in the running app |
| Full maps only while a body is large; missing map leaves it plain | Tests: 2 MB far away, 183 MB near Mars, 2 MB again |
| Details panel, menus, switches for orbits, names and grid | Tests; panel, menus and one switch used in the running app |

Measured in the running app on the M4 MacBook Air: 60 frames per second at Mars, Jupiter and Saturn with one hour per second, and
for the whole solar system with one year per second. Per frame about 1 to 2 ms CPU and 2.4 to 3 ms GPU. Memory 250 to 375 MB, most
near Mars. About 27 % of one CPU core while moving and 2 % in real time. No network connections.

**Slow readings explained.** Earlier tests sometimes showed 9 to 17 frames per second. That is App Nap: about 25 seconds after
COSMOS is hidden, macOS lowers its priority (from 54 to 4) to save power. With App Nap switched off for one launch, a hidden COSMOS
kept 60 for all of a 55-second test at Jupiter. App Nap stays on, because it saves battery. The frame log now records whether the
window is visible. A long measurement with the window in view is still to be done.

### Outstanding in phase 4

- Maps of Mercury: only in exaggerated colours or as a 4.2 GB file. Venus: none in visible light.
- Moons other than ours: the ephemeris file does not contain them.

### Known limits

- The Sun, Mercury and Venus have no surface detail. Their colours are measured (see [docs/ACCURACY.md](docs/ACCURACY.md)).
- Maps are pictures of a date: Earth in August 2004 without clouds, the giant planets' clouds in 2025 and 2026. Very close up they become blurred.
- Saturn's rings are a reconstruction: measured edges, one typical density each. The faint rings of the other giants are left out.
- Positions are for one instant everywhere, not as seen from Earth. Mars and beyond are drawn at the centre of mass of planet and moons;
  only for Pluto is that visible (about 2,100 km off).
- Night sides are drawn slightly brighter than they are, and sunlight does not get weaker with distance.
- Bodies too small to see are points of light as bright as they would look, but never too faint to be found. The view says so.

### Not checked

- Pinch, scroll and keyboard in the running app; long sessions; battery use.

## Phase 3: Live Universe (2026-12-25)

The sky map with stars, constellations, galaxies, nebulae, star clusters, Sun, Moon, planets and Pluto. The phase is not finished; see "Outstanding".

### Done and checked

| Item | How it was checked |
|---|---|
| Metal sky map: 118,217 stars, Sun, Moon, planets, Pluto | Drawn within 0.1 point of the calculated place, from 0.1° to 130° field of view |
| Positions on the map | A click where the validated engine puts a star or planet selects it, with and without a location |
| Moon and planet phases, sizes and brightness | 80 Horizons values, see [docs/ACCURACY.md](docs/ACCURACY.md); the bright side faces the Sun on screen |
| Drag, scroll and keyboard | Real AppKit events sent to the view in a test. Selecting, following and zooming also used in the running app |
| Time: pause, speeds up to one week per second, reverse, chosen date, return to now | Tests; reverse, one hour per second and return to now used in the running app |
| Details panel, visibility text, daylight and twilight notes | Tests; used in the running app |
| Search by name or HIP number | Tests of the results only |
| Ground, compass points, names, two coordinate grids, each optional and saved | Tests; used in the running app |
| Constellation borders | All 164,382 border pieces match an independent digitisation; the 88 areas add up to the whole sky |
| Constellation of any star or planet | 451 of 451 stars on the IAU's 2022 name list; tests |
| Constellation lines and names | Lines start and end at their stars and pass where the camera says; each name lies inside its borders; seen in the running app |
| 618 star names | 410 of 411 match the IAU's 2022 list, and the other one was renamed in 2026 |
| Search by constellation name, meaning or abbreviation; constellation details | Tests only |
| Lines, names and borders can each be hidden | Tests; borders, lines and names switched in the running app |
| 12,160 galaxies, nebulae and star clusters | 14,026 of 14,027 catalogue positions lie in the constellation the catalogue gives; Messier objects compared with a second list; see [docs/ACCURACY.md](docs/ACCURACY.md) |
| Their outlines | Size and angle of Andromeda measured back from the picture; a click where the engine puts four of them selects them |
| Search by name, Messier, NGC or IC number; details | Tests; the Orion Nebula was clicked and its details read in the running app |
| Galaxies, nebulae and clusters can be hidden | Tests; switched in the running app. Settings saved by earlier versions keep their choices and gain the new objects |
| No location: the sky as seen from Earth's centre | Tests; used in the running app |
| Real location from macOS | Arrived in the running app and gave the map its horizon |

Measured on the M4 MacBook Air for 25 seconds with time at one hour per second, ground and grid on: 60 frames per second
in 22 of 23 readings and 56 in the first. Per frame: about 0.6 ms CPU, 3.3 ms GPU. The whole app used about 20 % of one
CPU core and 196 MB. In real time the map draws only about once a second.

With constellations added, the same test gave 60 frames per second for about 15 seconds, and 9 to 17 for most of the rest.
Hiding the constellations made no difference, and each frame took under 4 ms of CPU and 2 ms of GPU time where the limit is 16.7 ms.
Measured again later on 2026-12-25, for 22 seconds with the same speed: 60 frames per second in all but the first two readings.
The earlier slow readings fit App Nap, which was found to slow the 3D view in the same way (see phase 4).

### Outstanding in phase 3

- Distances of nearby galaxies such as Andromeda, and of most nebulae: a source with clear terms is still to be found.

### Known limits

- Clouds are not considered. The landscape is a photograph from elsewhere. Mercury and Venus have no surface maps, and other planets' moons are missing.
- Galaxies, nebulae and clusters are outlines, not pictures. Telescope images are phase 6. Where the angle is unknown a circle is drawn.
- 4,008 of them have no distance, 684 no magnitude, and 16 magnitudes are withheld because the catalogue contradicts itself.
- 7,484 magnitudes are for blue light, and say so. Distances from redshift are rough estimates, and say so.
- 46 of the 157 globular clusters in the Harris catalogue are not on the map, because OpenNGC does not list them.
- Constellation lines are a convention, not an IAU definition. Some figures use stars beyond their own borders.
- Eleven officially named stars known only from Gaia, HR 6220 and some companion stars are missing: Hipparcos has no separate entry for them.
- The colours of planets are approximate and chosen by eye. Star colours are calculated from the measured B-V index.
- In wide views the Sun and Moon are drawn larger than they are, so that the phase can be seen.
- Close views look emptier than the real sky, because Hipparcos is complete only for the brighter stars.

### Not checked

- Typing in the search field and using the toolbar in the running app. The window was on another desktop, where the test tools cannot type.
- The date picker, battery use and long sessions.

## Phase 2: Astronomy engine (2026-12-24)

### Done and checked

| Item | How it was checked |
|---|---|
| ERFA 2.0.1 vendored | Every file matches the official git tag; ERFA's own test program passes in our build |
| DE440s kernel vendored | Matches NASA's published checksum, tested on every run |
| Time scales as separate types (UT1, TT, TDB) | Leap-second values; within 5 s of Horizons back to 1853 |
| SPK kernel reader | Damaged and truncated files refused; velocity checked against position |
| Sun, Moon, planets and Pluto | 260 Horizons positions; see [docs/ACCURACY.md](docs/ACCURACY.md) |
| Measured Earth rotation and polar motion | Values compared with the file; leap second of 2016; damaged files refused |
| Altitude, azimuth, refraction | Within 0.7 arcseconds of Horizons from 1985 to 2026, 4 arcseconds on other dates tested (refraction off) |
| Manual location | Unit tests; used in the running app |
| Time zone for an entered location | Unit tests; the picker and its suggestion were seen in the running app, but not applied there |
| Location denied, restricted or changed | Tests with a simulated provider |
| Current location never saved | Test reads the database |
| Live position table on Overview | Compared with Horizons for the same minute |
| Star catalogue: 118,217 Hipparcos stars | Count, order and Sirius' values checked against the source files; damaged files refused |
| Star positions with proper motion and parallax | 263 stars compared with Gaia DR3 (median 0.03 arcseconds); five stars compared with ERFA's own all-in-one routine |
| Brightest stars table on Overview | Used in the running app; tests that only risen stars are listed |

The user chose Hipparcos on 2026-12-24, for a free, personal app: it is licensed for non-commercial use only.
See the comparison in [docs/DATA_SOURCES.md](docs/DATA_SOURCES.md).

### Known limits

- The suggested time zone comes from the nearest reference city and can be wrong: Cerro Paranal in Chile gets an
  Argentinian zone. The app asks the user to check it. Zone boundaries would need another data file.
- The Earth-rotation file ends on 2027-12-31 and is replaced by hand until COSMOS has network access.

### Not checked

- The macOS location prompt itself, and refusing it. A real location did arrive on 2026-12-25.

## Phase 1: Foundation (2026-12-24)

### Done and checked

| Item | How it was checked |
|---|---|
| Swift 6 package with compiler-enforced module boundaries | Clean debug and release builds, no warnings |
| Navigation: 8 sections, sidebar, Go menu | Used in the running app; coordinator tests |
| Sections that do not exist yet say so and name their phase | Test fails if a section claims an already finished phase |
| Data sources panel | Checked in the running app |
| SQLite with migrations | Tests: rollback, upgrade, newer version refused, damaged file left untouched, hostile text |
| Settings saved between launches | Tests; relaunch of the real app |
| App Sandbox, hardened runtime, one entitlement | Build script, unit test and running app each compare against the approved list; an extra entitlement was confirmed to fail the build |
| Prohibited API scan | Test over all sources, plus a test that the scan detects violations |
| Metal rendering without Xcode | Draws off screen and reads back a pixel, in tests and in the sandboxed app |
| UTC, local time and Julian Date (UTC) | Tested against published values |
| Network policy (HTTPS and host allow-list) | Unit tests only; nothing uses it until the first online feature |

Measured on the M4 MacBook Air while idle: about 1 % CPU, 62 MB memory, no open network sockets,
shader compilation 25 ms on first launch and under 1 ms once macOS has cached it. These are single readings, not a performance study.

### Not checked

- macOS 15 and 26: only 27.2.1 was available.
- Light appearance (Settings > Match macOS): this Mac is in dark mode.
- VoiceOver, long sessions and battery use.

### Known limits

- Ad-hoc signed, so it runs on this Mac only.
- No app icon yet.

