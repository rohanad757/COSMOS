#!/usr/bin/env python3
"""Makes Resources/DeepSky/deep-sky.json from OpenNGC and the Harris catalogue of globular clusters.

Usage: python3 -I Scripts/build-deep-sky.py NGC.csv addendum.csv heasarc_globclust.tdat.gz Resources/DeepSky/deep-sky.json
Sources, licences and the reason for each rule: Resources/DeepSky/SOURCE.md
"""
import collections, csv, gzip, json, math, re, sys

LIGHT_YEARS = 3.261563777  # per parsec
KINDS = {"G", "GPair", "GTrpl", "GGroup", "OCl", "GCl", "Cl+N", "*Ass", "PN", "HII", "EmN", "RfN", "Neb", "SNR", "DrkN"}
CLUSTERS = {"OCl", "Cl+N", "*Ass"}
PREFIXES = {"B": "Barnard", "C": "Caldwell", "Cl": "Collinder", "Mel": "Melotte"}
# The size belongs to something larger than the object at this position.
WRONG_SIZE = {"NGC6960": "the whole Veil Nebula", "NGC6611": "120' for a cluster of 7' in a nebula of about 35'"}
# Same two magnitudes as NGC 5139 (Omega Centauri), its neighbour in the list.
WRONG_MAGNITUDE = {"NGC5138"}
# These are names of a star or a radio source, not of the object.
NOT_NAMES = {"Alnilam", "gam Cyg", "Gem A"}
SPELLED_OUT = {
    "omi Per Cloud": "Omicron Persei Cloud", "omi Vel Cluster": "Omicron Velorum Cluster", "tet Car Cluster": "Theta Carinae Cluster",
    "lam Cen Nebula": "Lambda Centauri Nebula", "rho Oph Nebula": "Rho Ophiuchi Nebula", "47 Tuc Cluster": "47 Tucanae",
    "h Persei Cluster": "h Persei Cluster", "chi Persei Cluster": "Chi Persei Cluster", "eta Car Nebula": "Eta Carinae Nebula",
    "30 Dor Cluster": "30 Doradus Cluster", "S Nor Cluster": "S Normae Cluster", "kappa Crucis Cluster": "Kappa Crucis Cluster",
    "omega Nebula": "Omega Nebula", "Small Sgr Star Cloud": "Small Sagittarius Star Cloud", "Bow-Tie nebula": "Bow-Tie Nebula",
    "Beehive": "Beehive Cluster", "h & chi Persei": "h and Chi Persei",
}
# Shown first when an object has several names.
PREFERRED = {"Orion Nebula", "Omega Nebula", "Wild Duck Cluster", "Little Dumbbell Nebula", "Tarantula Nebula", "Rosette Nebula",
             "Silver Coin", "Jewel Box", "Butterfly Nebula"}


def number(text):
    return float(text) if text else None


def degrees(ra, dec):
    h, m, s = map(float, ra.split(":"))
    d, am, a = (abs(float(part)) for part in dec.split(":"))
    return (h + m / 60 + s / 3600) * 15, (d + am / 60 + a / 3600) * (-1 if dec[0] == "-" else 1)


def vector(ra, dec):
    a, d = math.radians(ra), math.radians(dec)
    return math.cos(d) * math.cos(a), math.cos(d) * math.sin(a), math.sin(d)


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def spaced(name):
    """NGC0224 -> NGC 224, ESO056-115 -> ESO 56-115, C041 -> Caldwell 41."""
    prefix, digits, rest = re.fullmatch(r"([A-Za-z]+)0*(\d+)(.*)", name).groups()
    return f"{PREFIXES.get(prefix, prefix)} {digits}{rest}"


def names(row):
    found = []
    for name in filter(None, (part.strip() for part in row["Common names"].split(","))):
        if name in NOT_NAMES:
            continue
        name = SPELLED_OUT.get(name, name)
        name = name[4:] if name.startswith("the ") else name
        if name not in found:
            found.append(name)
    return sorted(found, key=lambda name: name not in PREFERRED)


def magnitude(row, harris):
    """(value, band) or (None, "?") when the two bands contradict each other, or (None, None) when there is none."""
    v, b, kind = number(row["V-Mag"]), number(row["B-Mag"]), row["Type"]
    if harris and harris["vmag"]:
        return float(harris["vmag"]), "V"
    if row["Name"] in WRONG_MAGNITUDE:
        return None, "?"
    if v is not None and b is not None:
        colour = b - v
        if kind == "G" and not 0 <= colour <= 2:
            return b, "B"  # For galaxies V is the wrong one: in the bright cases B agrees with other lists.
        # Planetary nebulae shine in a few green lines, so their colours really are unusual.
        low, high = (-1, 3.5) if kind == "PN" else (-0.5, 2)
        if kind != "G" and not low <= colour <= high:
            return None, "?"
    if v is not None:
        return v, "V"
    return (b, "B") if b is not None else (None, None)


# The Sun's motion against the cosmic microwave background: 369.82 km/s towards l 264.021, b 48.253 (Planck 2018),
# which is right ascension 167.942, declination -6.944.
SUN_APEX, SUN_SPEED = vector(167.942, -6.944), 369.82
LIGHT_SPEED, HUBBLE, DECELERATION = 299792.458, 70.0, -0.55


def distance(row, harris, place):
    """(light-years, method). h: Harris, p: parallax, z: redshift."""
    if harris and harris["helio_distance"]:
        return float(harris["helio_distance"]) * 1000 * LIGHT_YEARS, "h"
    parallax = number(row["Pax"])
    # Below 0.25 mas the systematic error of Gaia parallaxes (some 0.03 mas) and field stars matter too much.
    if row["Type"] in CLUSTERS and parallax and parallax >= 0.25:
        return 1000 / parallax * LIGHT_YEARS, "p"
    redshift = number(row["Redshift"])
    if row["Type"] == "G" and redshift is not None:
        z = (1 + redshift) * (1 + SUN_SPEED / LIGHT_SPEED * dot(vector(*place), SUN_APEX)) - 1
        # Nearer galaxies move too much on their own for this to mean anything.
        if z >= 0.01:
            return LIGHT_SPEED * z / HUBBLE * (1 - (1 + DECELERATION) * z / 2) * 1e6 * LIGHT_YEARS, "z"
    return None, None


def significant(value, digits):
    return int(round(value, digits - 1 - math.floor(math.log10(value))))


def read_csv(path):
    with open(path, encoding="utf-8", newline="") as file:
        return list(csv.DictReader(file, delimiter=";"))


def read_tdat(path):
    columns, rows, reading = [], [], False
    with gzip.open(path, "rt", encoding="latin-1") as file:
        for line in file.read().split("\n"):
            if line.startswith("line[1] = "):
                columns = line[10:].split()
            elif line in ("<DATA>", "<END>"):
                reading = line == "<DATA>"
            elif reading and line.strip():
                rows.append(dict(zip(columns, line.split("|"))))
    return rows


def main(ngc, addendum, globulars, output):
    rows = read_csv(ngc) + read_csv(addendum)
    objects, places, count = {}, {}, collections.Counter()
    for row in rows:
        if row["Type"] in KINDS or row["M"] == "073" and row["Type"] == "Other":
            assert row["RA"] and row["Dec"], row["Name"]
            places[row["Name"]] = degrees(row["RA"], row["Dec"])
    harris = {}
    for cluster in read_tdat(globulars):
        place = vector(float(cluster["ra"]), float(cluster["dec"]))
        nearest = max(places, key=lambda name: dot(vector(*places[name]), place))
        if math.degrees(math.acos(min(1, dot(vector(*places[nearest]), place)))) * 60 < 1:
            harris[nearest] = cluster
    for row in rows:
        name = row["Name"]
        if name not in places:
            continue
        place, globular = places[name], harris.get(name) if row["Type"] == "GCl" else None
        entry = {"id": spaced(name), "kind": row["Type"], "ra": round(place[0], 5), "dec": round(place[1], 5)}
        value, band = magnitude(row, globular)
        count[f"magnitude {band}"] += 1
        if value is not None:
            entry["mag"] = value
        if band and band != "V":
            entry["band"] = band
        if row["MajAx"] and name not in WRONG_SIZE:
            entry["size"] = [float(row[key]) for key in ("MajAx", "MinAx") if row[key]]
            if row["MinAx"] and row["PosAng"]:
                entry["angle"] = int(row["PosAng"])
        light_years, method = distance(row, globular, place)
        count[f"distance {method}"] += 1
        if light_years:
            entry["distance"], entry["method"] = significant(light_years, 3 if method == "p" and float(row["Pax"]) >= 2 else 2), method
        if row["M"]:
            entry["messier"] = int(row["M"])
        if row["Type"] == "G" and row["Hubble"]:
            entry["class"] = row["Hubble"]
        if names(row):
            entry["names"] = names(row)
        objects[name] = entry

    # Other catalogue numbers of the same object, for the search.
    by_messier = {entry["messier"]: entry for entry in objects.values() if "messier" in entry}
    lost = []
    for row in rows:
        links = [f"NGC{part.strip()}" for part in row["NGC"].split(",") if part.strip()] + [f"IC{part.strip()}" for part in row["IC"].split(",") if part.strip()]
        if row["Name"] in objects:
            entry, others = objects[row["Name"]], links
        elif row["Type"] == "Dup":
            entry = next((objects[link] for link in links if link in objects), None) or (by_messier.get(int(row["M"])) if row["M"] else None)
            others = [row["Name"]]
        else:
            continue
        if entry is None:
            lost.append(row["Name"])
            continue
        for other in others:
            label = spaced(other)
            if label != entry["id"] and label not in entry.setdefault("also", []):
                entry["also"].append(label)
    for entry in objects.values():
        if not entry.get("also", True):
            del entry["also"]

    # Brightest first; those without a usable magnitude last.
    ordered = sorted(objects.values(), key=lambda entry: (entry.get("mag", 99), entry["id"]))
    with open(output, "w", encoding="utf-8") as file:
        file.write("[\n" + ",\n".join(json.dumps(entry, ensure_ascii=False, separators=(",", ":")) for entry in ordered) + "\n]\n")
    print(len(ordered), "objects,", len(harris), "Harris clusters,", dict(count))
    print("duplicates without a master:", len(lost), lost[:8])


if __name__ == "__main__":
    main(*sys.argv[1:])
