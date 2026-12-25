# hipparcos.stars

118,217 stars, made from two Hipparcos files by `Scripts/build-star-catalogue.py`. This is a modified version of the originals.

**Credit: ESA.** Licence: CC BY-NC 3.0 IGO (non-commercial), https://www.cosmos.esa.int/web/hipparcos/catalogues

| Input, from https://heasarc.gsfc.nasa.gov/FTP/heasarc/dbase/tdat_files/ | Used for | SHA-256 |
|---|---|---|
| heasarc_hipparcos.tdat.gz | V magnitude, B-V, spectral type | e0e1e94344ada0010a1843c03cd4fc0e5276d28c5e2770bd86b7361ecc0fe10d |
| heasarc_hipnewcat.tdat.gz | Position, proper motion, parallax | fe436ea0462fab4095097e8643a85c20dee4e5272420364fee5d92a3b6b7c45f |

- Epoch J1991.25, ICRS axes.
- 262 stars have no solution in the 2007 reduction. They keep the original's approximate position, with no motion or distance.
- HIP 120412 is left out: neither file gives it a brightness.

References: ESA (1997), The Hipparcos and Tycho Catalogues, SP-1200. van Leeuwen (2007), Astronomy & Astrophysics 474, 653.
