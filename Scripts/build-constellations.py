#!/usr/bin/env python3 -I
"""Makes Resources/Constellations/constellations.json from Stellarium's "Modern (IAU)" sky culture.

Usage: build-constellations.py index.json output.json
Input and licence: Resources/Constellations/SOURCE.md
"""
import json, re, sys

source, output = sys.argv[1:3]
data = json.load(open(source, encoding="utf-8"))

# The official list, https://exopla.net/star-names/modern-iau-star-names/ (read 2026-12-25), spells these differently.
CORRECTIONS = {93244: ("Arin-Majleb", "Arin-majlep"), 91919: ("Pongponga", "Pongaponga")}


def constellation(entry):
    name = entry["common_name"]
    meaning = name.get("byname") or name["english"]
    result = {"id": entry["id"].split()[-1], "name": name["native"], "lines": entry["lines"]}
    if meaning != name["native"]:
        result["meaning"] = meaning
    return result


constellations = [constellation(entry) for entry in data["constellations"]]
ids = {c["id"].upper(): c["id"] for c in constellations} | {"SER1": "Ser", "SER2": "Ser"}
assert len(constellations) == 88 and data["edges_epoch"] == "B1875"


def whole(text, per_unit):
    """Sexagesimal text in the given number of smallest units, for example seconds of time or minutes of arc."""
    sign = -1 if text.startswith("-") else 1
    first, minutes, seconds = map(int, text.lstrip("+-").split(":"))
    value = (first * 3600 + minutes * 60 + seconds) * per_unit / 3600
    assert value == int(value)
    return sign * int(value)


def border(text):
    _, kind, ra1, dec1, ra2, dec2, a, b = text.split()
    start, end = [whole(ra1, 3600), whole(dec1, 60)], [whole(ra2, 3600), whole(dec2, 60)]
    assert (start[0] == end[0]) if kind[0] == "M" else (start[1] == end[1])
    return {"between": [ids[a], ids[b]], "from": start, "to": end}


names = {}
for key, entries in data["common_names"].items():
    # "HIP 88267 A" is the main star of a pair that Hipparcos lists as one. Its other members have no entry of their own.
    match = re.fullmatch(r"HIP (\d+) ?(A?)", key)
    if match and not (match[2] and f"HIP {match[1]}" in data["common_names"]):
        names[int(match[1])] = entries[0]["native"]
for number, (old, new) in CORRECTIONS.items():
    assert names[number] == old
    names[number] = new

result = {"constellations": constellations, "borders": [border(edge) for edge in data["edges"]],
          "starNames": {str(number): names[number] for number in sorted(names)}}
with open(output, "w", encoding="utf-8") as file:
    json.dump(result, file, ensure_ascii=False, separators=(",", ":"))
    file.write("\n")
print(len(constellations), "constellations,", len(result["borders"]), "borders,", len(names), "star names")
