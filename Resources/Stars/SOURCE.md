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

# tycho2.deep

2,423,092 fainter stars for close views, made by `Scripts/build-deep-stars.py`. This is a modified version of the original.

**Credit: ESA.** Høg et al. (2000), The Tycho-2 Catalogue of the 2.5 million brightest stars, Astronomy & Astrophysics 355, L27.
ESA states CC BY-NC 3.0 IGO (non-commercial) for "the Hipparcos and Tycho Catalogues". Its Tycho-2 page repeats no terms, so COSMOS applies the same ones.

| Input, from https://heasarc.gsfc.nasa.gov/FTP/heasarc/dbase/tdat_files/ | Bytes | SHA-256 |
|---|---|---|
| heasarc_tycho2.tdat.gz | 200,744,161 | f6635a44fb3e1095339b713a6ab34384e52efb308b64b81afa7d85de594cf9ad |

- 116,821 of the 2,539,913 stars are left out, because they are in hipparcos.stars.
- V and B-V are calculated from Tycho's own two bands with the formulas of the catalogue's introduction.
- 109,445 stars have no mean position. They keep the observed one of about 1991.5 and no motion.
- Positions are on the ICRS axes for J2000. The catalogue gives no distances and no star types.
