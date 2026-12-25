# Accuracy of calculated positions

Measured 2026-12-24 against 260 positions from JPL Horizons (ephemeris DE441): 10 bodies, 13 dates from 1853 to 2099,
seen from Greenwich and Cerro Paranal. `Scripts/test.sh --filter HorizonsValidation` repeats the comparison offline.

## Largest differences

| Body | Astrometric | Apparent | Altitude/azimuth, 1985-2026 | Altitude/azimuth, other dates | Distance (relative) |
|---|---|---|---|---|---|
| Sun | 0.0002″ | 0.37″ | 0.58″ | 3.2″ | 9e-10 |
| Moon | 0.08″ | 0.36″ | 0.60″ | 3.4″ | 2e-7 |
| Mercury | 0.0001″ | 0.37″ | 0.59″ | 3.2″ | 7e-10 |
| Venus | 0.0002″ | 0.37″ | 0.60″ | 3.4″ | 5e-10 |
| Mars | 0.0001″ | 0.37″ | 0.58″ | 3.3″ | 4e-10 |
| Jupiter | 0.04″ | 0.38″ | 0.62″ | 3.4″ | 2e-7 |
| Saturn | 0.05″ | 0.41″ | 0.65″ | 3.4″ | 2e-7 |
| Uranus | 0.59″ | 0.95″ | 0.60″ | 3.7″ | 4e-7 |
| Neptune | 0.10″ | 0.27″ | 0.57″ | 3.3″ | 1e-7 |
| Pluto | 0.09″ | 0.34″ | 0.64″ | 3.4″ | 4e-7 |

Astrometric and apparent columns use Horizons' own value of TDB - UT, so they test the positions alone. With COSMOS's
own time model, every body stays within 0.51″ from 1900 on; the Moon is the worst case.

The five dates from 1985 to 2026 use measured Earth-rotation data. The other eight, before 1973 or after 2027, have none.

The naked eye resolves about 60″.

## Why the differences exist

- **Uranus.** Horizons places the planet using a separate satellite file (`ura184_merged`) that sits up to 8 800 km
  from the position in its own planetary ephemeris (0.6″ in 1853, 0.09″ today). COSMOS uses the planetary ephemeris.
- **Jupiter, Saturn, Neptune, Pluto.** DE440s stores the centre of mass of each planet with its moons, not the planet's centre.
- **Apparent positions.** Horizons uses the IAU 1976/1980 precession and nutation models. COSMOS uses IAU 2006/2000A.
  The gap grows with distance from the year 2000.
- **Altitude and azimuth.** From 1973-01-02 to 2027-12-30 COSMOS uses the IERS file finals2000A.all: measured UT1 and polar
  motion up to 2026-12-24, predictions after that. The rest of the difference is similar in size to the one in apparent
  positions. Outside those dates COSMOS sets UT1 equal to UTC; they have differed by up to 0.9 s since 1972, which is
  up to 14″ of sky rotation, and could differ by more if leap seconds are abolished.

## Stars

Hipparcos measured the stars around 1991. COSMOS moves them to the chosen date. The check compares 264 of them with
the positions Gaia DR3, a different mission, measured for 2016.

| | Median | 95 % within | Largest |
|---|---|---|---|
| With each star's motion (263 stars) | 0.03″ | 0.09″ | 0.33″ |
| Without it | 0.66″ | | 29″ |

- The remaining star, HIP 53947 (magnitude 11.4), is 3.1″ off. Hipparcos flags it as a close pair and gives its parallax
  as 28 ± 25 mas. It is excluded from the table, not hidden.
- The sample favours well-behaved single stars (Gaia RUWE below 1.2), and most are faint. Expect more for close pairs.
- Altitude and azimuth agree with ERFA's own all-in-one routine to 0.000001″ for five stars. Both use the
  same Earth-rotation data, so the limits described above apply to stars too.

Limits specific to stars:

- 262 stars, four of them visible to the naked eye, have only an approximate position with no motion or distance.
- Speed towards or away from us is not in the catalogue. Leaving it out costs about 6″ per century for Barnard's Star,
  the worst case, and about 1″ for naked-eye stars such as 61 Cygni.
- Distances are withheld unless the parallax is known to better than 20 %.
- 73 spectral types are marked "comp" and may describe a companion, so the app shows them as uncertain. A few others
  disagree with the star's colour without being marked, for example Almach ("B8V") and Izar ("A0").

### Fainter stars (Tycho-2)

Close views add 2.4 million stars that Hipparcos does not have. Compared with Gaia DR3 for 2016:

| | Median | 90 % within |
|---|---|---|
| 67 stars that are in both | 0.16″ | 0.65″ |

They have no distance. Their brightness is converted from Tycho's own colour bands. 109,445 of them have no motion, so they
drift out of place over decades. The catalogue is nearly complete to about magnitude 11; fainter stars are missing.

## Brightness, size and phase

Compared with 80 geocentric Horizons values for the Sun, Moon, planets and Pluto. Magnitudes follow Mallama and Hilton (2018).

| | Largest difference |
|---|---|
| Magnitude: Neptune, Uranus, Mars | 0.08, 0.08, 0.07 |
| Magnitude: Pluto | 0.01 |
| Magnitude: the others | 0.003 |
| Phase angle | 0.012° |

No magnitude is given for the thinnest crescents of the Moon and Mercury, where the formulas do not hold.
Refraction moves objects near the horizon but does not flatten the discs of the Sun and Moon.

## Constellations

- The borders are those of Delporte (1930), defined for the equator and equinox of 1875. COSMOS turns a position to that
  date with ERFA before looking up its constellation. All 451 stars of the IAU's 2022 name list are placed correctly.
- The 88 areas add up to the whole sky to better than a millionth of a square degree.
- Borders are drawn as short straight pieces that stay within about 3″ of the curved border.

## Galaxies, nebulae and star clusters

- **Position:** of 14,027 catalogue entries with coordinates, 14,026 lie in the constellation the catalogue names. The
  exception, Melotte 72, is given as Puppis and lies in Monoceros by the official borders. Messier objects agree with a
  second list (HEASARC, partly the same origin) within 6′, except seven large open clusters without a sharp centre.
- **Brightness:** the median difference from that list is 0.08 magnitudes and the largest 1.4 (M76). For 111 globular clusters COSMOS uses
  Harris, because 37 of OpenNGC's values differed from his by more than 0.4. Implausible values are withheld, not corrected.
- **Distance from parallax** (324 star clusters): the Hyades, Coma, Praesepe, M7 and NGC 2232 agree with the average of their
  Hipparcos stars within 2 %. The Pleiades do not (7.36 against 8.35 mas), a known problem of Hipparcos; radio
  interferometry gives 7.35 mas.
- **Distance from redshift** (7,717 galaxies): an estimate only. A galaxy's own motion of a few hundred km/s changes it by about 10 % at
  the nearest distance used, and other values of the Hubble constant by about 5 %. It is given to two digits. Nearer galaxies have no distance.
- They are treated as fixed. The nearest, the Hyades, moves about 0.1″ a year.

## Real sky (Digitized Sky Survey)

- **Place:** Gaia and Hipparcos stars on 14 tiles at full detail lie 1.0″ (median) from their place in the images, 2.6″ at most. One pixel is 0.8″.
  In the built-in map one pixel is 52″; 454 of 457 Hipparcos stars checked are where the map puts them, with and without a horizon.
- **Date:** photographed between 1975 and 1999, not live. Fast stars have moved since. Positions follow the shown time; the look of nebulae and
  galaxies does not change visibly in a lifetime.
- **Colour:** made by CDS from a red and a blue photograph; green is their average. So hydrogen looks orange, not pink. Eyes would see almost no colour.
- **Brightness** is stretched and tells nothing about how bright something looks. The middle of the Orion Nebula and of other bright objects is overexposed.
- **Seams** between photographic plates, rings and spikes around bright stars, and ghost images are part of the photographs. Eleven blue plates, mainly near the
  Milky Way, are missing, so a few places are red only. Nothing was retouched.
- The two coarser levels for wide views were made for COSMOS by averaging the light of four pixels at a time.
- The survey fades in from a view of 90° to one of 40°. The Milky Way, which is made of catalogue stars, fades out from 26° to 11°. In between both add up, so the band looks
  brighter than either alone.
- The map draws its own stars on top, in the same place. Closer than about 0.3° the images become blurred.

## Sky map

- Objects are drawn within 0.1 point of their calculated place, refraction included.
- Star directions are recalculated when the time shown changes by a tenth of a day; the Earth's rotation is applied to
  every picture. At one week per second the recalculation lags behind, and by then stars may be shown up to about 0.4″
  per day of lag from their place, which is not visible.

### Rising, setting and twilight

Compared with the times published by the US Naval Observatory for Greenwich and Sydney:

| | Difference |
|---|---|
| Rising, setting, noon, twilight | At most 60 seconds; the published times are rounded to the minute |
| Moon highest | Within 10 minutes: COSMOS gives its greatest altitude, the Observatory its passage of the meridian |

They are for a level horizon and a standard atmosphere. Hills, and air that bends light differently, change them by minutes.

### Light of the sky

| What | Status |
|---|---|
| Daylight and twilight | Calculated: sunlight scattered by air, ozone and thin haze, more than once, seen from sea level. By day, Sun and sky together light the ground within 25 % of the US Naval Observatory's formula, which rests on measurements. After sunset the method loses light, so it is scaled to that formula (within 10 %) |
| Faintest star you can see | From the calculated brightness of the sky at that spot and the loss in the air, with Hecht's formula in Schaefer's version (1993): magnitude 6.2 to 6.8 overhead on a dark night, about 4 in a city |
| Moonlight | The same calculation with the Moon's brightness for its phase. A high full Moon gives a sky of 17.8 to 19.3 magnitudes per square arcsecond; measured skies have about 18 to 19 |
| Planets and the Moon | Real maps, true size, phase, tilt and rotation. Earth's shadow is drawn during lunar eclipses |
| Milky Way | Measured, but shown 2.4 times brighter than real so that a screen can show it |
| Colours at night, strength of the blue by day, brightness on screen, glare of stars, light on the dark side of the Moon | Chosen to look like the eye's impression. Not measurements |
| Landscape | A photograph from South Africa, lit by the calculated sky. Its hills hide what is behind them on the map only |
| Clouds, light pollution at your place, volcanic dust | Not considered. Light pollution can be set by hand |

## 3D solar system

Compared with 126 values from JPL Horizons, 1905 to 2090. `Scripts/test.sh --filter SolarSystemState` repeats it offline.

| Quantity | Largest difference |
|---|---|
| Position relative to the Sun | 10 m |
| Point of the surface that faces the observer | Jupiter 0.015°, Saturn 0.012°, Neptune 0.007°, the others below 0.005° |
| Direction of the pole | 0.003° (Moon), 0.002° (Jupiter), the others below 0.001° |

- Jupiter's small periodic terms are left out. Horizons uses a different lunar frame.
- For the giant planets the rotation is that of the interior. Clouds move at other speeds.
- From Mars outwards the position is the centre of mass of planet and moons. For Pluto that is about 2,100 km from its centre.
- Orbits are sampled at 720 points over one period around the date shown, so between points a line cuts the curve by at most
  about a hundred-thousandth of its size. Their ends do not meet exactly, because the planets disturb each other.
- The Moon's shadow on Earth ignores the time light takes from the Moon, which shifts it by about
  38 km: in those 1.3 seconds both bodies move on around the Sun at 30 km/s.

### Light and colour

The view imitates a camera, so brightness and colour follow measurements, but the exposure is a choice.

- Stars: the 108,000 catalogue stars down to magnitude 10, by magnitude and B-V colour. Five magnitudes are a factor of 100 in light until the
  middle of a star is overexposed. The faintest shown is magnitude 10, or 6.5 with "Stars Too Faint for the Eye" switched off.
  The catalogue is complete only to 7.3 to 9, so the faint end is thinner than the real sky.
- The Milky Way is NASA's map of the light of 1.7 billion stars measured by Gaia, plus the brighter stars that Hipparcos lacks.
  - Position: 3,877 stars of magnitude 5 to 6.5 in the map's twin lie within a hundredth of a pixel (0.001°) of their catalogue places.
    A test checks the Galactic Centre, the dark Coalsack and both Magellanic Clouds.
  - Brightness: tied to the stars through the map's own stars of magnitude 5 to 9, then doubled by choice so the band shows on a screen.
  - Colours are those of NASA's map, which were balanced by eye. About a quarter of Gaia's stars had no colour and count as white.
  - Glowing gas and other galaxies such as Andromeda are not in it, because it is made of stars only.
  - It is right as seen from the solar system and its neighbours. Between 200 and 2,000 light-years out it gives way to the galaxy model.
- No camera could record faint stars and a sunlit planet or the Sun in one exposure. Showing them together is a choice.
- Planets too small to have a size are points as bright as they would look from the camera. Tested against photometry
  (Mallama et al. 2017, table 3) for a fully lit planet: within 0.12 magnitudes. Seen from the side they are treated as matt
  balls. Saturn's rings are left out of its brightness. No planet is ever drawn too faint to be found.
- Colours of planets without a map come from measured blue, green and red albedos (the same paper, table 7). The blue and red
  values of the Moon and Pluto are estimates; both have maps, so this only affects them as points.
- Giant planets darken towards the edge as measured in green light by Hubble's OPAL programme. The Moon and Mercury use a law
  for lunar dust (McEwen, as in the USGS program ISIS).
- The Sun is white, the colour of its 5,772 K surface. Its glare is a visual effect; it vanishes when a planet covers the Sun.
- Jupiter, Saturn, Uranus and Neptune: the clouds are Hubble's, the mean colour is measured. The files' numbers are taken as proportional
  to light, which fits the limb correction described for them; their contrast is slightly raised. For all but Jupiter only the brightness
  is used, because the colours in the files are far from natural. Areas that Hubble did not see are filled in smoothly.
- Saturn's rings: colour and fine structure from one Cassini scan. Its scale was fitted to seven gaps and edges with published radii; the
  Maxwell, Huygens, Laplace and Encke gaps then agree to about 50 km. The scan was taken at low angles; other angles are calculated from one
  typical optical depth for each ring, so how much light passes is simplified. The F ring is not shown.
- Earth's air and its thin rim are a simple approximation.

### Surface maps

Tests look straight down at known places and check the colour that is drawn there:

| Body | Places |
|---|---|
| Earth | Sahara, Amazon, central Australia, Greenland, Pacific |
| Moon | Mare Crisium, Mare Moscoviense, Tycho |
| Mars | Syrtis Major, Arabia, Hellas |
| Jupiter | The Great Red Spot at 322° west, near where its drift puts it in December 2025 |
| Pluto | Sputnik Planitia, Belton Regio, the area never photographed |

This rules out mirrored or shifted maps, but not errors of a degree or two.

- The maps are pictures of a date, not live. The giant planets' clouds are those of 2025 and 2026 and turn with the interior.
- They are pictures of colour, not of height: mountains cast no shadows. Mars and Pluto have some shading from the original pictures.
- The blue haze over Earth is a simple approximation chosen by eye. Clouds and city lights are not shown.

## Spaceship

- **True:** places, distances, speed, travel time and time on board of scientific journeys. Planets move while the ship flies, and it meets
  them where they will be.
- **Left out:** gravity, the time to speed up and brake, and how the sky would look close to light speed. Routes are straight, with a small
  bend where a body is in the way. Real spacecraft take curved paths that last much longer.
- **Not possible:** no engine that exists could make these journeys. The fastest spacecraft, Parker Solar Probe, reached 192 km/s by falling
  towards the Sun. Voyager 1 leaves the Sun at 17.0 km/s.
- **Proxima Centauri:** place, distance (4.2465 ± 0.0003 light-years) and motion from Gaia DR3; radius from interferometry. Its surface and
  colour are a reconstruction, and its planets are not drawn.
- **Stars seen from the ship** use Hipparcos distances. These are good nearby and poor beyond some hundred light-years, so star patterns become
  unreliable there. Stars without a known distance fade out between 20 and 200 light-years from the Sun. Alpha Centauri uses a newer distance
  (Akeson et al. 2021), because Hipparcos puts its two stars at different distances. Stars do not change with the light's travel time.
- **Milky Way:** arms measured on the Sun's side (Reid et al. 2019) and continued with the same pitch on the far side, where little is known.
  Colours, brightness and thickness of the arms are approximate. It is left out near the Sun and fades in between 200 and 2,000 light-years.
- **Andromeda:** disc, bulge, tilt and rings as published; spiral arms left out. Its distance is known to 1.4 %.
- **Sagittarius A\*:** the dark disc is √27 times half the horizon radius, for a black hole without spin. The ring is a drawing. The bending of
  the light of stars behind it, and the stars that circle it, are not shown. Its distance is known to about 0.4 %, or 100 light-years.
- **Motion of distant places** is a straight line at constant speed, which is ample for the years COSMOS covers. For galaxies it is left out where
  it is not known.
- **Cinematic flights** can be faster than light, which nothing can be. Distances and sizes stay true and the view says so.

## Satellites and spacecraft

`Scripts/test.sh --filter 'SGP4Tests|SpaceStationTests'` repeats these comparisons offline.

| Compared with | Result |
|---|---|
| Published SGP4 test set (AIAA 2006-6753) | 666 of 666 computable positions within 0.0000001 km |
| JPL Horizons, International Space Station | 0.2 km at the date of the orbit data, 2.1 km after 21 hours, 5.7 km after 47 hours |

- The calculation is exact; the orbit data is not. It is about 1 km off when new, and gets worse as air drag and engine firings change the orbit.
  COSMOS states an expected error that grows with the age. These steps are rules of thumb, not a measurement for each satellite.
- More than 30 days from the date of its orbit data a satellite is not shown.
- Between calculations every few seconds, positions are carried on with Earth's gravity; the test allows at most 0.1 km difference.
- A pass counts as visible from 10° above the horizon while the Sun is 6° or more below it and lights the satellite. Earth's shadow is
  calculated without the bending of light by the air, so a satellite may fade some seconds earlier or later.
- Passes of low satellites more than 4 days after the orbit data are marked "About".

In Live Universe (`Scripts/test.sh --filter 'SkySatelliteTests|SpaceStationTests'`):

- The position of the International Space Station in the sky is checked against JPL Horizons, to within 8 km, and its drawn place against the same positions.
- Satellites are shown up to 10 days from the date of their orbit data, with a warning after 4 days.
- One is drawn only if it is above the horizon, at least partly in sunlight, and bright enough for the calculated sky.
- **Brightness is not measured.** The orbit data do not contain it. The International Space Station is drawn at magnitude -1, because NASA describes it as
  [like a very bright star](https://spotthestation.nasa.gov); all others at magnitude 2. Real ones vary with distance, angle and tumbling, and some would be invisible to the eye.
- The short trail behind a satellite covers its last 8 seconds. It shows direction and speed; the eye sees only a moving point.
- Spacecraft paths come from JPL Horizons as tables with 1-hour to 20-day steps, joined by curves that use position and velocity. For Juno and
  BepiColombo, which circle a planet, the place within the orbit is only approximate. The Voyager paths are predictions from radio tracking up to 1992.
- "Light and radio take" is the distance now divided by the speed of light.

## Cosmic Science

| Quantity | Calculated | Measured |
|---|---|---|
| Dark disc of M87*, without spin | 39.7 µas | ring 42 ± 3 µas |
| Dark disc of Sagittarius A*, without spin | 53.3 µas | ring 51.8 ± 2.3 µas |
| Bending at the Sun's edge | 1.75″ | 1.98 ± 0.12″ and 1.61 ± 0.30″ in 1919 |
| Einstein radius of NGC 6505 from its stars' speeds | 2.3″ (2.1″ to 2.6″) | 2.5″ |

- The glowing ring and the edge of the dark disc are not exactly the same thing; the ring lies at or a little outside the edge.
- The simulated black hole does not spin, and the observer hovers at a fixed place. Spin would shift and slightly flatten the dark disc.
- The disc of gas is flat and infinitely thin. Its flux follows Page and Thorne (1974). Its extent (6 to 20 GM/c²), greatest temperature
  (7,000 K) and opacity are chosen for a clear picture.
- The lens is a point or a singular isothermal ellipsoid. The amount of light uses a smooth round source, so it is approximate for the spiral.
- Distances between redshifts use the Planck 2018 values in a flat universe, without radiation.
- Neutron star: the bending is exact for a star that hardly turns. Real pulsars turn up to 716 times a second, which flattens them slightly and
  shifts the colour and brightness of their spots. The spots are 14° in radius, opposite each other and evenly bright, without an atmosphere.
- Pulsar: age, field and power follow the catalogue's usual formulas (a magnet turning in empty space, a moment of inertia of 10³⁸ kg m²) and are
  rough. For the Crab they give 1,260 years, though its supernova was seen in 1054. Speeds at the equator assume a radius of 12 km.
- The beams' shape and width are chosen. Only the times at which they reach the observer are calculated. Gravity does not bend them here.

## Limits

- Dates outside 1849-12-26 to 2150-01-22 are refused, not extrapolated.
- Before 1960, TT - UT1 comes from the Espenak and Meeus polynomials, which differ from Horizons by up to about 3 seconds
  in the tested dates. The Moon moves about 0.5″ per second.
- Future leap seconds are unknown, so the current offset is held.
- The Earth-rotation file is part of the app and does not update itself. Settings > System check shows when it ends.
  By the end of 2027 its own error estimate reaches 0.025 s, or 0.4″.
- Refraction assumes a standard atmosphere and is approximate below 10° altitude.
- A location from macOS may be off by a kilometre or so, which tilts the horizon by about 0.5 arcminute.
