#!/usr/bin/env python3
"""Turns the Tycho-2 catalogue into Resources/Stars/tycho2.deep, the faint stars of close views.

Usage: python3 -I Scripts/build-deep-stars.py heasarc_tycho2.tdat.gz Resources/Stars/hipparcos.stars OUTPUT

Stars that Hipparcos has are left out, because the app already draws them; of several with one Hipparcos number only the brightest is.
Johnson V and B-V follow from Tycho's own bands: V = VT - 0.090 (BT - VT), B-V = 0.850 (BT - VT) (Hoeg et al. 2000).
Stars without a mean position keep the observed one of about 1991.5 and get no motion.

Format, little-endian: "COSMDEEP", version (u32), stars (u32), cells (u32), zero (u32), the first star of each cell and the end (u32 each),
then 20 bytes a star, brightest first within a cell: right ascension (u32, 2^32 is a full turn), declination (i32, 2^31 is 90 degrees),
motion in right ascension times cos(dec) and in declination (i16, mas/yr), V (u16, thousandths), B-V (i16, thousandths; -32768 unknown),
Tycho number (u32: region << 16 | number << 2 | component - 1). Cells: 24 bands of 7.5 degrees from the south, each divided into
max(1, round(48 cos(middle declination))) equal parts from right ascension 0. See DeepStarCatalogue.swift.
"""
import array, gzip, math, struct, sys

with open(sys.argv[2], "rb") as file:
    data = file.read()
hipparcos = {}
for start in range(16, len(data), 64):
    ra, dec = struct.unpack_from("<2d", data, start)
    hipparcos[struct.unpack_from("<I", data, start + 40)[0]] = (ra, dec)

parts = [max(1, round(48 * math.cos(math.radians(-90 + 7.5 * (band + 0.5))))) for band in range(24)]
first = [sum(parts[:band]) for band in range(25)]
cells = [[] for _ in range(first[24])]
known, away, total, without_mean, clipped = {}, [], 0, 0, 0
pack = struct.Struct("<IihhHhI").pack


def add(row):
    cells[row[0]].append(row[1:])


with gzip.open(sys.argv[1], "rt", encoding="ascii") as file:
    columns = None
    for line in file:
        if line.startswith("line[1]"):
            columns = line.split("=", 1)[1].split()
            at = {name: index for index, name in enumerate(columns)}
        elif line == "<DATA>\n":
            break
    mean_ra, mean_dec, pm_ra, pm_dec, bt, vt, hip, ra0, dec0 = (at[n] for n in ("mean_ra", "mean_dec", "pm_ra", "pm_dec", "bt_mag", "vt_mag", "hip_number", "observed_ra", "observed_dec"))
    for line in file:
        if line == "<END>\n":
            break
        row = line.split("|")
        total += 1
        if row[mean_ra]:
            ra, dec, x, y = float(row[mean_ra]), float(row[mean_dec]), float(row[pm_ra] or 0), float(row[pm_dec] or 0)
        else:
            ra, dec, x, y = float(row[ra0]), float(row[dec0]), 0.0, 0.0
            without_mean += 1
        b, v = row[bt], row[vt]
        if b and v:
            colour = float(b) - float(v)
            magnitude, index = float(v) - 0.090 * colour, round(850 * colour)
        else:
            magnitude, index = float(v or b), -32768
        if abs(x) > 32767 or abs(y) > 32767:
            clipped += 1
        band = min(23, int((dec + 90) / 7.5))
        cell = first[band] + min(parts[band] - 1, int(ra / 360 * parts[band]))
        numbers = [int(n) for n in row[0][4:].split("-")]
        assert row[0].startswith("TYC ") and numbers[0] < 1 << 14 and numbers[1] < 1 << 14 and 1 <= numbers[2] <= 4
        star = (cell, magnitude, pack(round(ra / 360 * 2**32) % 2**32, round(dec / 90 * (2**31 - 1)), max(-32767, min(32767, round(x))), max(-32767, min(32767, round(y))),
                                      max(0, round(magnitude * 1000)), max(-32767, index), numbers[0] << 16 | numbers[1] << 2 | numbers[2] - 1))
        number = int(row[hip]) if row[hip] else None
        if number in hipparcos:
            place = hipparcos[number]
            away.append(math.hypot((ra - place[0]) * math.cos(math.radians(dec)), dec - place[1]) * 3600)
            if number in known:
                add(max(known[number], star, key=lambda s: s[1])) # the fainter one stays
                known[number] = min(known[number], star, key=lambda s: s[1])
            else:
                known[number] = star
        else:
            add(star)

index, body = array.array("I"), bytearray()
for cell in cells:
    index.append(len(body) // 20)
    cell.sort()
    for _, record in cell:
        body += record
index.append(len(body) // 20)
with open(sys.argv[3], "wb") as file:
    file.write(b"COSMDEEP" + struct.pack("<4I", 1, len(body) // 20, len(cells), 0) + index.tobytes() + body)
away.sort()
print(f"{total} in the file, {len(body) // 20} written in {len(cells)} cells of at most {max(map(len, cells))}, {len(known)} known from Hipparcos,"
      f" {without_mean} without mean position, {clipped} clipped; Hipparcos stars differ by {away[len(away) // 2]:.2f} arcseconds in the middle, {away[len(away) * 99 // 100]:.1f} at 99 %")
