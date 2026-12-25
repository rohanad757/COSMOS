# deep-sky.json

12,160 galaxies, nebulae and star clusters. Made by `Scripts/build-deep-sky.py`.

**Credit: OpenNGC by Mattia Verga and contributors**, https://github.com/mattiaverga/OpenNGC.
**Licence of the original and of this modified version: CC BY-SA 4.0**, https://creativecommons.org/licenses/by-sa/4.0/

**Distances and brightness of 111 globular clusters:** W. E. Harris, McMaster University, "Catalog of Parameters for Milky Way
Globular Clusters", 2010 edition, https://physics.mcmaster.ca/~harris/mwgc.dat; Harris 1996, AJ 112, 1487.
Anyone who passes these values on must name that website and charge no fee.

| Input | SHA-256 |
|---|---|
| OpenNGC `database_files/NGC.csv`, commit d839b002484f4de9b3c3ead060df2bf12bc1e072 | e78523ee0cf278d6e6baa74ea967b2e128f5a4567912d7be56620f860b93f63c |
| OpenNGC `database_files/addendum.csv`, same commit | c93f983dda6780b76b7b2e9271a856a892627710148a982ee98101a54c642fdd |
| https://heasarc.gsfc.nasa.gov/FTP/heasarc/dbase/tdat_files/heasarc_globclust.tdat.gz | 985518eb00afe332db53e7dcde5cb123f67688fa16eb9a0997f116c79bacb85b |

## Changes

- Single and double stars, unclassified and non-existent entries are left out. Duplicates became alternative numbers.
- Magnitudes are visual where the catalogue has a plausible one, otherwise blue (marked `B`). Where the blue and visual
  values contradict each other, or belong to another object, the magnitude is withheld (marked `?`): 16 objects.
- The sizes given for NGC 6960 and NGC 6611 are left out, because they belong to a larger object.
- Distances (`method`): `h` from Harris; `p` from the parallax in OpenNGC, star clusters only, if at least 0.25 mas;
  `z` estimated from the redshift, galaxies only, from redshift 0.01, corrected for the Sun's motion against the cosmic
  microwave background, with a Hubble constant of 70 km/s/Mpc. All others have none.
