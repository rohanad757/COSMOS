# Data sources, licences and limits

Checked 2026-12-24. "Verified" means read on the provider's own page or returned by its own API.

| Provider | Used for | Terms | Limits the app must obey | Checked |
|---|---|---|---|---|
| JPL Horizons | Validation; small bodies | US government data | One request at a time; cache; back off on errors | Verified |
| JPL DE440s (NAIF) | Planet positions | NAIF permits redistribution of unmodified kernels, also in commercial products | Bundled (32.7 MB); checksum tested | Verified |
| IERS finals2000A (US Naval Observatory) | Earth rotation, polar motion | "Approved for public release: distribution unlimited" | Bundled (3.8 MB); measured to 2026-12-24, predicted to 2027-12-31 | Verified |
| IAU cartographic report 2015, from NAIF pck00011.tpc | Size, tilt, rotation | NAIF permits redistribution | Constants copied into the source code | Verified |
| NASA/NSSDCA Saturnian Rings Fact Sheet | Edges and density of Saturn's rings | US government data | Values copied into the source code | Verified |
| ERFA 2.0.1 | Time and frames | BSD 3-clause; keep notice, do not call it SOFA | None | Verified |
| Astronomy Engine | Events; cross-check | MIT | None | Verified |
| Gaia DR3, DR4 | Faint stars | **CC BY-NC 3.0 IGO: non-commercial only**; credit ESA/Gaia/DPAC | Ship a subset; some of the brightest stars are missing | Verified |
| Hipparcos (ESA), from NASA HEASARC | Stars | **CC BY-NC 3.0 IGO: non-commercial only**; credit ESA | Bundled (7.6 MB, modified; see Resources/Stars/SOURCE.md); commercial use needs a licence from ESA | Verified |
| Tycho-2 (ESA), from NASA HEASARC | Fainter stars in close views | ESA states CC BY-NC 3.0 IGO for "the Hipparcos and Tycho Catalogues"; its Tycho-2 page repeats no terms, so the same are applied | Bundled (48.5 MB, modified; see Resources/Stars/SOURCE.md) | Verified, except for that gap |
| Poly Haven | Ground and horizon of the sky map | CC0 | Bundled (22 MB, modified; see Resources/Landscapes/SOURCE.md) | Verified |
| Stellarium constellation drawings, by Johan Meuris | Figures behind the constellations | Free Art License 1.3 (share-alike): name the author, the licence and where the originals are | Bundled (2 MB) as separate files; see Resources/Artwork/SOURCE.md | Verified |
| HYG 4.2 | Alternative bright-star list | CC BY-SA 4.0 (share-alike), but built partly from Hipparcos | Keep as a separate data file | Secondary source |
| Stellarium "Modern (IAU)" sky culture | Constellation lines, borders, names; star names | CC BY-SA 4.0 (share-alike); credit Stellarium's team | Bundled (73 KB, modified; see Resources/Constellations/SOURCE.md), kept as a separate data file | Verified |
| IAU star names (WGSN) | Star names | The names are "free to use" and in the public domain; the texts about them are CC BY | Take the names only | Verified |
| OpenNGC | Galaxies, nebulae, star clusters | CC BY-SA 4.0 (share-alike); credit Mattia Verga | Bundled, reduced, as a separate data file | Verified |
| Harris globular cluster catalogue (2010) | Distances and brightness of globular clusters | Free of charge; anyone passing it on must name the original website and charge nothing | Bundled for 111 clusters | Verified |
| CelesTrak | Satellite elements | Free under usage policy | Fetch at most every 2 hours; use CSV; stop on any non-200 reply; 15 min pause on 500/503 | Verified |
| Launch Library 2 | Launch schedule | Free tier | 15 requests per hour per address | Verified |
| Open-Meteo | Weather | Data CC BY 4.0; free API is **non-commercial only** | 600/min, 5 000/hour, 10 000/day | Secondary source |
| STScI | Imagery | Free to use with credit, except third-party items | Check each image | Verified |
| ESA images | Imagery | CC BY-SA 3.0 IGO where stated | Check each image | Secondary source |
| ESA/Hubble, ESA/Webb, ESO, NOIRLab | Telescope pictures | CC BY 4.0 with the full credit shown | In the app: 36 pictures, reduced (none from ESA/Webb) | Verified |

## Decisions these terms force

- **No TLE parser.** CelesTrak ran out of five-digit catalogue numbers in July 2026, so the old two-line format cannot
  describe new objects. COSMOS will read the CSV format.
- **Selling COSMOS changes two plans.** The free Open-Meteo API would need a paid subscription, and any Hipparcos or Gaia
  data would need a licence from ESA.
- **Share-alike catalogues stay as separate files**, with their own licence notices, not merged into our database.
- **Every network response is cached with its retrieval time**, which also provides the "data age" the interface must show.

## Star catalogue comparison (2026-12-24)

| Catalogue | Naked-eye coverage | Distances and motions | Licence | Paid app |
|---|---|---|---|---|
| Hipparcos | Essentially complete | Yes | CC BY-NC 3.0 IGO | Needs ESA licence |
| Gaia DR3, DR4 | Gaps among the brightest | Yes, the most precise | CC BY-NC 3.0 IGO | Needs ESA licence |
| Yale Bright Star, 5th ed. | Complete to about magnitude 6.5 | Motions; few reliable distances | Unclear; authors or Yale may hold copyright | Unclear |
| HYG 4.2 | Hipparcos, Yale and Gliese combined | Yes | Stated as CC BY-SA 4.0 | Doubtful: contains Hipparcos data |
| SIMBAD | Not measured (service outage) | Yes | Reported as ODbL; not confirmed at the source | Possibly |

- ESA's terms count "any use or application that directly or indirectly generates a financial gain" as commercial.
  Requests go to data.licences@esa.int. ESA's DR3 documentation still says "open and free to use"; the dedicated licence
  page and the archive terms are more specific, so COSMOS follows those.
- Bright-star gap in Gaia: of the 1 423 stars in the USNO Bright Star Catalog, 68 are missing from Gaia EDR3 and another
  114 have no Gaia parallax or proper motion (Zacharias and others, 2022, arXiv:2204.09080). DR4 was not checked.
- NASA's HEASARC says it cannot clarify the Yale catalogue's terms beyond scientific research.
- Counted later the same day: Hipparcos has 8 789 stars brighter than V 6.5. In ESA's archive, of the 165 Hipparcos stars
  brighter than Hp 3, Gaia DR3's own cross-match links 57, and 38 of those have a Gaia parallax. For Hp 6.5 the figures
  are 7 982, 6 386 and 6 201. A missing link does not always mean that the star is missing from Gaia.
- Coverage of Yale is from general knowledge.

**Decision (2026-12-24):** Hipparcos, kept in its own file so that it can be replaced. Gaia has the same licence and
misses some of the most visible stars, so it only makes sense later, for faint stars.

**Addition (2026-12-25):** Tycho-2 for faint stars, instead of Gaia: one official file of a manageable size, with the same licence.

## Constellation data (2026-12-25)

The user approved these three downloads. Only the first is part of the app.

| File | Size | Use | Notes |
|---|---|---|---|
| Stellarium `skycultures/modern_iau/index.json`, commit `5e7045b83926` (2026-12-22) | 142 761 bytes | In the app | Lines as Hipparcos numbers, borders on the 1875 grid, constellation and star names |
| VizieR VI/49 `constbnd.dat`, Harvard mirror | 45 825 bytes | Check of the borders only | Separate digitisation of Delporte (1930); its terms are not stated, so it is not shipped or kept in the project |
| `IAU-CSN.txt`, WGSN secretary's copy, 2022-04-04 | 71 800 bytes | Check of names and constellations only | Lists the constellation and HIP number of each star; older than the names in the Stellarium file |

- All 745 stars used by the lines are in our Hipparcos file.
- Borders: all 255 pairs of neighbours and all 164 382 border pieces are the same in both files.
- Names: 410 of the 411 Hipparcos names in the 2022 list are the same. The exception, HIP 8832, was renamed from Mesarthim to
  Ashvini in December 2026. Of 616 names on the IAU's current page, 614 are identical and two differed only in spelling; COSMOS uses the official spelling.
- All 451 stars in the 2022 list are in the constellation it gives. Those rows are kept as test data (CC BY).
- The IAU defines only the borders and names. Line patterns are a convention; Stellarium's come from the set made by
  Sky & Telescope and published on the IAU's website.
- Not chosen: d3-celestial (BSD 3-clause). It has lines, borders and names in separate files, but its lines are
  coordinates, not star numbers, so they would not move with the stars.
- The Strasbourg server returned "not found" for VI/49. The Harvard mirror has it, except the J2000 borders, which COSMOS does not need.

## Galaxies, nebulae and star clusters (downloaded 2026-12-25)

The four files were downloaded with the user's approval. How they are combined is in
[Resources/DeepSky/SOURCE.md](../Resources/DeepSky/SOURCE.md), the checks in [ACCURACY.md](ACCURACY.md).

| File | Size | Use | Notes |
|---|---|---|---|
| OpenNGC `database_files/NGC.csv`, commit `d839b002484f` (2026-12-13) | 3 943 440 bytes | In the app, reduced | Positions, types, sizes, brightness, names |
| OpenNGC `database_files/addendum.csv`, same commit | 17 496 bytes | In the app, reduced | Pleiades, Hyades, Large Magellanic Cloud and others without an NGC or IC number |
| HEASARC `heasarc_globclust.tdat.gz` (Harris, 2010 edition) | 15 441 bytes | In the app | Distances of 157 globular clusters, of which OpenNGC lists 111 |
| HEASARC `heasarc_messier.tdat.gz` | 6 342 bytes | Check only, not shipped | Compiled mainly from Sky Catalogue 2000.0; OpenNGC used it for some values, so it is not fully independent |

- The files have 14 034 rows. COSMOS uses 12 160; the rest are single and double stars, duplicates, objects that do not
  exist and unclassified ones.
- Some magnitudes are wrong. OpenNGC gives Omega Centauri 5.33, Harris 3.68. See ACCURACY.md for how these are handled.
- **OpenNGC has no distances.** Its parallaxes are usable for star clusters (Hyades: 21.05 mas), but not for galaxies:
  IC 5 has one of 1.15 mas, which cannot be real for a galaxy.
- Not proposed, because no licence is stated at HEASARC or in the CDS catalogue record: the Updated Nearby Galaxy Catalog
  (J/AJ/145/101) and the star cluster catalogues J/A+A/558/A53 and J/A+A/673/A114.

## Surface maps for the 3D solar system (downloaded 2026-12-25)

Sizes come from the servers' own file headers. All five are in use, 53.3 MB in total;
the app contains 21 MB made from them (see [Resources/Maps/SOURCE.md](../Resources/Maps/SOURCE.md)):

| Body | File | From | Size | Pixels |
|---|---|---|---|---|
| Earth | `world.200408.3x5400x2700.jpg` (Blue Marble, August 2004) | NASA Earth Observatory | 1.6 MB | 5400 x 2700 |
| Moon | `lroc_color_poles_4k.tif` (Lunar Reconnaissance Orbiter) | NASA Scientific Visualization Studio | 13.1 MB | 4096 x 2048 |
| Mars | `mars_viking_mdim21_clrmosaic_1km.jpg` (Viking) | USGS Astrogeology | 36.7 MB | 21339 x 10670 |
| Jupiter | `PIA07782.jpg` (Cassini, December 2000) | NASA Photojournal | 0.4 MB | 3601 x 1801 |
| Pluto | `PIA11707.jpg` (New Horizons, July 2015) | NASA Photojournal | 1.4 MB | 5926 x 2963 |

- **Terms.** NASA media are "generally not subject to copyright in the United States"; NASA asks to be named as the source and not
  to be shown as endorsing anything. USGS lists the Mars map as public domain. Cassini and New Horizons images also name their institutes.
- **They are pictures of a date, not live.** Jupiter's clouds, the Great Red Spot included, have moved since 2000. Earth's map has no clouds.
- **Longitudes.** Pluto's map is centred on 180°, the others on 0°. For Jupiter this comes from NASA's version with a grid. All five were
  checked against known features (see [ACCURACY.md](ACCURACY.md)).
- **Pluto's far side** was photographed only from a distance and is blurred. 30 % of the map was never photographed at all.

Without a suitable map for now, and therefore staying plain:

- Mercury: the USGS colour mosaic shows "enhanced" colours that the eye would not see.
- Venus: only clouds are visible from space; the well-known surface maps are radar pictures.
- Saturn, Uranus, Neptune: a first search of NASA's image library found no global map.

Alternative: Solar System Scope textures cover more bodies (CC BY 4.0, read on Wikimedia Commons; 1 to 15 MB each, up to 8192 x 4096).
Their own page could not be read, so how far they were retouched is unknown.

## Realistic sky and planets (2026-12-25, downloaded and in use)

| File | From | Size | Notes |
|---|---|---|---|
| `milkyway_2020_8k.exr` | [NASA Scientific Visualization Studio 4851](https://svs.gsfc.nasa.gov/4851/) | 137.3 MB | All sky on ICRF axes, made from Gaia DR2, without Hipparcos and Tycho stars. 1.7 billion stars in the whole set. Colours balanced by eye; stars without colour are white |
| `hiptyc_2020_4k.exr` | same | 21.3 MB | The brighter stars. Needed for those between about magnitude 8 and 11.5 that are not in Hipparcos |
| Jupiter 2025a, F395N-F502N-F631N `globalmap.tif` | [Hubble OPAL](https://archive.stsci.edu/hlsp/opal) | 19.4 MB | December 2025. It covers both hemispheres; the notes say 0° to 90° |
| Saturn 2026a, same filters | same | 4.9 MB | September 2026. Moons can be visible |
| Uranus 2025a, F657N-F547M-F467M | same | 0.8 MB | October 2025 |
| Neptune 2026a, same filters | same | 0.8 MB | August 2026 |
| `PIA11142.jpg` | [NASA Photojournal](https://photojournal.jpl.nasa.gov/catalog/PIA11142) | 0.7 MB | Scan across the sunlit side of Saturn's rings in natural colour, Cassini |

- NASA material is generally free to use with credit. The archive's [terms](https://archive.stsci.edu/publishing/data-use) are CC BY 4.0 for
  products such as OPAL. Its notes ask for a fixed acknowledgement (NASA/ESA HST, OPAL, PI Simon, GO13937, doi 10.17909/T9G593).
- OPAL colours have slightly raised contrast.
- How the files were changed: [maps](../Resources/Maps/SOURCE.md), [Milky Way and rings](../Resources/Space/SOURCE.md).
- Daily pictures of Earth with clouds exist (NASA GIBS), but need an internet connection.

## Spacecraft speeds (2026-12-25)

| Value | Source |
|---|---|
| Parker Solar Probe's record: about 430,000 mph, used as 192 km/s | [NASA](https://science.nasa.gov/missions/parker-solar-probe/10-things-to-know-about-parker-solar-probe/) |
| Voyager 1: 17.0 km/s relative to the Sun | [NASA](https://science.nasa.gov/mission/voyager/voyager-1/) |

## Stars and galaxies for the spaceship (2026-12-25)

Published numbers, entered by hand. Nothing was downloaded.

| Value | Source |
|---|---|
| Proxima Centauri: position, parallax 768.0665 ± 0.05 mas, motion, radial velocity | Gaia DR3 5853498713190525696, [ESA Gaia archive](https://gea.esac.esa.int/archive/). Credit: ESA/Gaia/DPAC |
| Alpha Centauri: parallax 750.81 ± 0.38 mas | [Akeson et al. 2021](https://arxiv.org/abs/2104.10086) |
| Sagittarius A*: position and motion | [Reid and Brunthaler 2020](https://arxiv.org/abs/2001.04386) |
| Sagittarius A*: 4.30 million Suns, 8,277 parsecs | [GRAVITY 2022](https://arxiv.org/abs/2112.07478) |
| Sagittarius A*: ring of 51.8 ± 2.3 microarcseconds (used as a check) | [Event Horizon Telescope](https://arxiv.org/abs/2311.08680) |
| Milky Way: spiral arms, Sun's speed | [Reid et al. 2019](https://arxiv.org/abs/1910.03357) |
| Milky Way: disc and bar | [Bland-Hawthorn and Gerhard 2016](https://arxiv.org/abs/1602.07702) |
| Andromeda: 761 ± 11 kiloparsecs | [Li et al. 2021](https://arxiv.org/abs/2107.08029) |
| Andromeda: tilt 78° | [Braun et al. 2009](https://arxiv.org/abs/0901.4154) |
| Andromeda: disc and bulge | [Courteau et al. 2011](https://arxiv.org/abs/1106.3564) |
| Andromeda: rings at 10 and 14 kiloparsecs | [Pagani et al. 1999](https://arxiv.org/abs/astro-ph/9909347), [Barmby et al. 2006](https://arxiv.org/abs/astro-ph/0608593) |

## Telescope pictures (downloaded 2026-12-25)

**Licence:** ESA/Hubble, ESO and NOIRLab each release their pictures under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The full
credit must be shown with the picture, unchanged, and changes must be stated. None of the 36 pages below states other terms.
([ESA/Hubble](https://esahubble.org/copyright/), [ESO](https://www.eso.org/public/outreach/copyright/), [NOIRLab](https://noirlab.edu/public/copyright/))

**Placement:** each page gives the centre, field of view and angle of its picture, but the centres are often wrong: eleven by more than an
arcminute, the Eastern Veil Nebula by 22′. COSMOS uses places measured from the stars instead; see [ACCURACY.md](ACCURACY.md).

**Set of 36, 176 MB,** downloaded with the user's approval. COSMOS ships copies reduced to at most 2,048 pixels, 37 MB. Credits, changes and
checksums are in [Resources/Pictures/SOURCE.md](../Resources/Pictures/SOURCE.md). The table gives what the pages state.

| Object | Picture | Size | Field | Light |
|---|---|---|---|---|
| Andromeda Galaxy | [noao-m31](https://noirlab.edu/public/images/noao-m31/) | 5.1 MB | 57.79′ × 58.65′ | Not stated |
| Triangulum Galaxy | [eso1424a](https://www.eso.org/public/images/eso1424a/) | 3.8 MB | 68.01′ × 57.04′ | Visible |
| Large Magellanic Cloud | [eso1914a](https://www.eso.org/public/images/eso1914a/) | 8.1 MB | 461.9′ × 515.88′ | Infrared only |
| Small Magellanic Cloud | [eso1714a](https://www.eso.org/public/images/eso1714a/) | 8.1 MB | 354.37′ × 313.48′ | Infrared only |
| Whirlpool Galaxy | [heic0506a](https://esahubble.org/images/heic0506a/) | 4.1 MB | 9.56′ × 6.64′ | Visible and near infrared |
| Pinwheel Galaxy | [heic0602a](https://esahubble.org/images/heic0602a/) | 5.8 MB | 13.2′ × 10.32′ | Visible and near infrared |
| Messier 81 | [heic0710a](https://esahubble.org/images/heic0710a/) | 6.4 MB | 18.85′ × 12.67′ | Visible and near infrared |
| Messier 82 | [heic0604a](https://esahubble.org/images/heic0604a/) | 9.7 MB | 7.91′ × 6.17′ | Visible |
| Sombrero Galaxy | [opo0328a](https://esahubble.org/images/opo0328a/) | 2.3 MB | 9.57′ × 5.36′ | Visible |
| Messier 83 | [heic1403a](https://esahubble.org/images/heic1403a/) | 12.6 MB | 7.52′ × 4.89′ | Visible and ultraviolet |
| Sculptor Galaxy | [eso0902a](https://www.eso.org/public/images/eso0902a/) | 1.5 MB | 32.87′ × 29.79′ | Visible and near infrared |
| Centaurus A | [eso1221a](https://www.eso.org/public/images/eso1221a/) | 3.4 MB | 33.87′ × 33.12′ | Visible |
| NGC 1300 | [opo0501a](https://esahubble.org/images/opo0501a/) | 3.8 MB | 5.54′ × 3.16′ | Visible and near infrared |
| Antennae Galaxies | [heic0615a](https://esahubble.org/images/heic0615a/) | 6.2 MB | 3.27′ × 3.25′ | Visible and near infrared |
| Leo Triplet | [eso1126a](https://www.eso.org/public/images/eso1126a/) | 2.5 MB | 51.72′ × 41.86′ | Visible and near infrared |
| Orion Nebula | [eso1723a](https://www.eso.org/public/images/eso1723a/) | 2.0 MB | 59.95′ × 46.56′ | Visible |
| Lagoon Nebula | [eso0936a](https://www.eso.org/public/images/eso0936a/) | 4.1 MB | 93.49′ × 62.61′ | Visible |
| Trifid Nebula | [eso0930a](https://www.eso.org/public/images/eso0930a/) | 1.8 MB | 13.89′ × 22.82′ | Visible |
| Eagle Nebula | [eso0926a](https://www.eso.org/public/images/eso0926a/) | 4.1 MB | 32.08′ × 32.08′ | Visible |
| Omega Nebula | [eso1119a](https://www.eso.org/public/images/eso1119a/) | 7.6 MB | 53.4′ × 53.4′ | Visible and near infrared |
| Carina Nebula | [eso0905a](https://www.eso.org/public/images/eso0905a/) | 3.1 MB | 33.37′ × 33.09′ | Visible and ultraviolet |
| Helix Nebula | [eso0907a](https://www.eso.org/public/images/eso0907a/) | 2.2 MB | 28.02′ × 25.94′ | Visible |
| Ring Nebula | [heic1310a](https://esahubble.org/images/heic1310a/) | 3.2 MB | 2.1′ × 2.1′ | Visible |
| Dumbbell Nebula | [eso9846a](https://www.eso.org/public/images/eso9846a/) | 1.8 MB | 6.76′ × 6.82′ | Visible |
| Crab Nebula | [heic0515a](https://esahubble.org/images/heic0515a/) | 6.5 MB | 6.41′ × 6.41′ | Visible |
| Cat's Eye Nebula | [heic0414a](https://esahubble.org/images/heic0414a/) | 0.4 MB | 1.17′ × 1.17′ | Visible |
| Butterfly Nebula | [heic0910h](https://esahubble.org/images/heic0910h/) | 3.6 MB | 2.35′ × 2.74′ | Visible and ultraviolet |
| Messier 78 | [eso1105a](https://www.eso.org/public/images/eso1105a/) | 3.5 MB | 34.43′ × 33.36′ | Visible |
| Horsehead Nebula | [eso0202a](https://www.eso.org/public/images/eso0202a/) | 7.0 MB | 6.53′ × 6.72′ | Visible |
| Tarantula Nebula | [eso1816a](https://www.eso.org/public/images/eso1816a/) | 11.0 MB | 59.41′ × 59.64′ | Visible |
| Eastern Veil Nebula | [noao-ngc6992](https://noirlab.edu/public/images/noao-ngc6992/) | 7.5 MB | 58.03′ × 57.25′ | Not stated |
| Omega Centauri | [eso0844a](https://www.eso.org/public/images/eso0844a/) | 6.9 MB | 31.88′ × 29.99′ | Visible and near infrared |
| 47 Tucanae | [eso1302a](https://www.eso.org/public/images/eso1302a/) | 6.1 MB | 46.89′ × 46.89′ | Infrared only |
| Messier 4 | [eso1235a](https://www.eso.org/public/images/eso1235a/) | 6.6 MB | 31.68′ × 30.61′ | Visible and near infrared |
| Pleiades | [noao-m45](https://noirlab.edu/public/images/noao-m45/) | 3.1 MB | 68.68′ × 50.13′ | Not stated |
| Jewel Box | [eso0940a](https://www.eso.org/public/images/eso0940a/) | 0.6 MB | 6.54′ × 6.56′ | Visible |

- Colours are assigned to filters by the observatories. They are not what an eye would see, most of all in the infrared pictures.
- Some frames show only part of their object, for example the Carina Nebula and the Whirlpool Galaxy's faint outskirts.
- Left out: the Rosette Nebula (the catalogued position lies on the edge of the frame, so its stated place needs checking), and the centres of
  Messier 13, 15, 74 and 106, the Bubble Nebula and NGC 2264, which show a small part, are large files, or are badly centred.
- Pictures from ESA/Webb are also CC BY 4.0. They are infrared and show small fields, so they suit Cosmic Science better than the sky map.

## Space Missions (2026-12-25, in use)

| Service | Used for | Rules kept |
|---|---|---|
| [CelesTrak](https://celestrak.org/NORAD/documentation/gp-data-formats.php) | Orbits of satellites, as CSV | Each list at most every 2 hours by its rules; COSMOS asks every 4 hours at most and stops for a while after an error |
| [JPL Horizons](https://ssd-api.jpl.nasa.gov/doc/horizons.html) | Paths of 16 spacecraft | One request at a time; kept for a week |
| [NASA DSN Now](https://eyes.nasa.gov/apps/dsn-now/dsn.html) | Which antenna talks to which spacecraft | Made for NASA's own page, not promised to last. Read only while Deep Space is open |
| [Launch Library 2](https://thespacedevs.com/llapi) | Launches and people in space | 15 requests an hour without an account; launches at most hourly |

- Requests contain no location, no account and nothing about the user. The services see the internet address, as every website does.
- The set used to test the orbit calculation is [AIAA 2006-6753](https://celestrak.org/publications/AIAA/2006-6753/) by Vallado, Crawford, Hujsak and Kelso.
  It is not part of the app.
- Milestones of the spacecraft were typed in and compared with the notes that Horizons gives with each spacecraft.

## Cosmic Science (2026-12-25)

Black holes and gravitational lensing use single numbers from published papers. Each page names the paper beside the number and links to it; the
list is in `Sources/CosmosScience/BlackHoleTopic.swift` and `LensingTopic.swift`. The numbers were read from the papers' abstracts or, for the
eclipse of 1919, from Lemos (2019), which quotes the original announcement. The Cassini result was read in Titov and Girdiuk
([arXiv 1806.11299](https://arxiv.org/abs/1806.11299)), who quote Bertotti et al. (2003).

Pictures, downloaded 2026-12-25 and kept in `Resources/Science` with their [credits](../Resources/Science/SOURCE.md):

| Picture | File | Size | Credit | Licence |
|---|---|---|---|---|
| Black hole in M87, 2019 | [eso1907a](https://www.eso.org/public/images/eso1907a/), publication JPEG | 413 KB | EHT Collaboration | [ESO, CC BY 4.0](https://www.eso.org/public/outreach/copyright/) |
| Sagittarius A*, 2022 | [eso2208-eht-mwa](https://www.eso.org/public/images/eso2208-eht-mwa/), large JPEG | 571 KB | EHT Collaboration | ESO, CC BY 4.0 |
| Einstein ring seen by Webb, 2025 | [potm2503a](https://esawebb.org/images/potm2503a/), large JPEG | 178 KB | ESA/Webb, NASA & CSA, G. Mahler. Acknowledgement: M. A. McDonald | [ESA/Webb, CC BY 4.0](https://esawebb.org/copyright/) |

The ESA/Hubble site was not reachable that day, so its pictures of lenses were not considered.

Neutron stars and pulsars also use single numbers from papers, read from their abstracts; see `NeutronStarTopic.swift` and `PulsarTopic.swift`.
Periods and their growth for six pulsars come from the [ATNF Pulsar Catalogue](https://www.atnf.csiro.au/research/pulsar/psrcat/) 2.6.0, queried on
2026-12-25. It asks for its address and Manchester et al. (2005) to be named, which the pages do. The catalogue itself is not in the app.
Papers from before 1995 were checked by title, authors and year only.

Candidate pictures, **not downloaded**:

| Picture | File | Size | Credit | Licence |
|---|---|---|---|---|
| Crab pulsar blinking 30 times a second, 1999 | [eso9948h](https://www.eso.org/public/images/eso9948h/), large JPEG, 707 × 476 | 145 KB | ESO | ESO, CC BY 4.0 |
| Afterglow of two merging neutron stars in NGC 4993, 2017 | [eso1733b](https://www.eso.org/public/images/eso1733b/), large JPEG, 2211 × 1665 | 1.2 MB | ESO/A.J. Levan, N.R. Tanvir | ESO, CC BY 4.0 |
| Crab Nebula around its pulsar, infrared, 2024 | [weic2417a](https://esawebb.org/images/weic2417a/), large JPEG, 2958 × 2569 | 2.0 MB | NASA, ESA, CSA, STScI, T. Temim (Princeton University) | ESA/Webb, CC BY 4.0 |
