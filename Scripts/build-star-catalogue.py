#!/usr/bin/env python3
"""Combines two Hipparcos files into Resources/Stars/hipparcos.stars.

Usage: python3 -I Scripts/build-star-catalogue.py heasarc_hipparcos.tdat.gz heasarc_hipnewcat.tdat.gz OUTPUT

Positions, motions and parallaxes come from the 2007 reduction; magnitude, colour and spectral type from the original
catalogue. HIP 120412 is left out because it has no brightness. Stars without an astrometric solution keep the original's approximate position and are flagged.

Format, little-endian: "COSMSTAR", version (u32), count (u32), then 64-byte records, brightest first. See StarCatalogue.swift.
"""
import gzip, math, struct, sys

APPROXIMATE_POSITION = 1


def load(path):
    columns, rows, in_data = None, {}, False
    with gzip.open(path, "rt", encoding="ascii") as file:
        for line in file:
            line = line.rstrip("\n")
            if line.startswith("line[1]"):
                columns = line.split("=", 1)[1].split()
            elif line == "<DATA>":
                in_data = True
            elif line == "<END>":
                in_data = False
            elif in_data:
                row = dict(zip(columns, line.split("|")))
                rows[int(row["hip_number"])] = row
    return rows


def number(row, key, default=math.nan):
    text = row[key].strip()
    return float(text) if text else default


original, reduction = load(sys.argv[1]), load(sys.argv[2])
assert len(original) == 118218 and len(reduction) == 117955 and reduction.keys() <= original.keys()

records = []
for hip, star in original.items():
    flags = 0
    solved = reduction.get(hip)
    if solved:
        astrometry = [number(solved, key) for key in ("ra", "dec", "pm_ra", "pm_dec", "parallax", "parallax_error")]
        assert all(map(math.isfinite, astrometry)), hip
    else:
        flags |= APPROXIMATE_POSITION
        astrometry = [number(star, "ra"), number(star, "dec"), 0, 0, math.nan, math.nan]
    magnitude = number(star, "vmag")
    if math.isnan(magnitude):
        # HIP 120412 only: neither source gives a brightness, colour, spectral type or solution, so there is nothing to show.
        assert hip == 120412 and not solved
        continue
    assert 0 <= astrometry[0] < 360 and -90 <= astrometry[1] <= 90 and -2 < magnitude < 16, hip
    spectral = star["spect_type"].strip().encode("ascii")
    assert len(spectral) <= 12
    records.append((magnitude, hip, struct.pack("<2d6f2I12s4x", *astrometry, magnitude, number(star, "bv_color"), hip, flags, spectral)))

records.sort(key=lambda record: record[:2])
with open(sys.argv[3], "wb") as file:
    file.write(b"COSMSTAR" + struct.pack("<2I", 1, len(records)))
    file.writelines(record[2] for record in records)
print("wrote", len(records), "stars")
