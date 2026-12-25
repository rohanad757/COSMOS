#!/usr/bin/python3 -I
"""Makes Resources/Pictures from the original downloads. See Resources/Pictures/SOURCE.md.

Usage: prepare-pictures.py <credits.json> <titles.json> <measured.json> <project folder> <folder with originals>...
credits.json holds what the observatories' pages say; measured.json comes from Scripts/measure-pictures.swift.
"""
import hashlib, json, math, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

credits, titles, measured = (json.load(open(p)) for p in sys.argv[1:4])
project, folders = sys.argv[4], sys.argv[5:]
measured = {m["id"]: m for m in measured}
out = os.path.join(project, "Resources/Pictures")
PAGES = {"h": "https://esahubble.org/images/", "e": "https://www.eso.org/public/images/", "n": "https://noirlab.edu/public/images/"}
SHORT = {"Visible and Infrared Survey Telescope for Astronomy": "VISTA", "MPG/ESO 2.2-metre telescope": "MPG/ESO 2.2-metre telescope"}
# From the text of the page, because it has no table of filters.
NOIRLAB = {"noao-m31": ("0.9-metre telescope, Kitt Peak", "Visible, ultraviolet and near infrared"),
           "noao-m45": ("WIYN 0.9-metre telescope, Kitt Peak", "Visible and near infrared"),
           "noao-ngc6992": ("WIYN 0.9-metre telescope, Kitt Peak", "Visible: light of oxygen, sulphur and hydrogen")}
SIDE = 2048


def cats_eye(x, view=700):
    """Three stars, found by hand in a view 700 pixels wide: too few for the automatic fit, which would use knots in the nebula."""
    stars = [r.split(",") for r in open(os.path.join(os.path.dirname(sys.argv[1]), "../gaia/heic0414a.csv")).read().split("\n")[1:] if r]
    chosen = [next(s for s in stars if abs(float(s[4]) - g) < 0.06) for g in (11.2, 17.6, 20.1)]
    pixels = [(351, 354), (37, 203), (525, 467)]
    plane = []
    for s in chosen:
        ra, dec, d0 = math.radians(float(s[0]) - x["ra"]), math.radians(float(s[1])), math.radians(x["dec"])
        c = math.sin(d0) * math.sin(dec) + math.cos(d0) * math.cos(dec) * math.cos(ra)
        plane.append(complex(math.degrees(math.cos(dec) * math.sin(ra) / c), math.degrees((math.cos(d0) * math.sin(dec) - math.sin(d0) * math.cos(dec) * math.cos(ra)) / c)))
    # West is right when north is up, so the plane is a turned and scaled mirror image of the picture with y up.
    z = [complex(px / view * 2 - 1, -(py / view * 2 - 1)).conjugate() for px, py in pixels]
    zm, pm = sum(z) / 3, sum(plane) / 3
    k = sum((p - pm) * (a - zm).conjugate() for p, a in zip(plane, z)) / sum(abs(a - zm) ** 2 for a in z)
    o = pm - k * zm
    miss = [abs(o + k * a - p) * 3600 for a, p in zip(z, plane)]
    print("Cat's Eye: three stars off by", [round(m, 2) for m in miss], "arcseconds; width", round(2 * abs(k) * 60, 3), "arcminutes")
    # conj(u - iv) = u + iv with v down
    return {"east": [o.real, k.real, -k.imag], "north": [o.imag, k.imag, k.real], "rms": max(miss), "matched": 3}


def light(x):
    if x["id"] in NOIRLAB:
        return NOIRLAB[x["id"]][1]
    kinds = {b[0] for b in x["bands"]}
    if kinds == {"Infrared"}:
        return "Near infrared only, invisible to the eye"
    more = [n for k, n in (("Ultraviolet", "ultraviolet"), ("Infrared", "near infrared")) if k in kinds]
    return "Visible" + (" and " + " and ".join(more) if more else "")


def one(x):
    name = x["id"]
    original = next(p for p in (os.path.join(f, name + ".jpg") for f in folders) if os.path.exists(p))
    target = os.path.join(out, name + ".jpg")
    command = ["/usr/bin/sips", "-s", "format", "jpeg", "-s", "formatOptions", "82", "--matchTo", "/System/Library/ColorSync/Profiles/sRGB Profile.icc"]
    if max(x["px"]) > SIDE:
        command += ["-Z", str(SIDE)]
    subprocess.run(command + [original, "--out", target], check=True, capture_output=True)
    m = cats_eye(x) if name == "heic0414a" else measured[name]
    title, objects = titles[name]
    telescope = NOIRLAB[name][0] if name in NOIRLAB else ", ".join(SHORT.get(t, t) for t in x["telescopes"])
    if name == "heic0602a":
        telescope += ", with ground-based data"  # CFHT and Kitt Peak, as the credit says
    credit = x["creditText"].replace("- ESA/Hubble Collaboration", "-ESA/Hubble Collaboration")
    credit = credit[8:] if credit.startswith("Credit: ") else credit
    entry = {"id": name, "title": title, "objects": objects, "credit": credit, "page": PAGES[x["site"]] + name + "/", "telescope": telescope, "light": light(x),
             "ra": x["ra"] if name == "heic0414a" else m["ra"], "dec": x["dec"] if name == "heic0414a" else m["dec"],
             "east": [round(v, 9) for v in m["east"]], "north": [round(v, 9) for v in m["north"]], "error": round(m["rms"], 2)}
    digest = hashlib.sha256(open(original, "rb").read()).hexdigest()
    return entry, f"| [{name}]({entry['page']}) | {title} | {credit} | {digest} |"


with ThreadPoolExecutor(6) as pool:
    results = list(pool.map(one, credits))
json.dump([r[0] for r in results], open(os.path.join(out, "pictures.json"), "w"), indent=1, ensure_ascii=False)
open(os.path.join(out, "SOURCE.md"), "w").write("""# Telescope pictures

36 pictures by ESA/Hubble, ESO and NOIRLab, downloaded on 2026-12-25 and used under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The credit below must stay with each picture. It does not mean that these
organisations endorse COSMOS.

**Changes:** reduced to at most 2,048 pixels and saved again as JPEG in sRGB by `Scripts/prepare-pictures.py`. Nothing was retouched.

**Placement** was measured by COSMOS from stars in the pictures (`Scripts/measure-pictures.swift`, reference stars: Gaia DR3,
ESA/Gaia/DPAC, and Hipparcos), because the places stated by the observatories were wrong by up to 22 arcminutes. See docs/ACCURACY.md.

| Picture | Shows | Credit | SHA-256 of the original |
|---|---|---|---|
""" + "\n".join(r[1] for r in results) + "\n")
with open(os.path.join(project, "Tests/CosmosAstronomyTests/Fixtures/picture-stars.csv"), "w") as f:
    f.write("# Gaia DR3 (ESA/Gaia/DPAC, CC BY-NC 3.0 IGO) and Hipparcos stars that were kept out of the placement: picture, RA, Dec, u, v\n")
    for name, m in measured.items():
        if name != "heic0414a":
            for c in m["checks"]:
                f.write(f"{name},{c['ra']:.7f},{c['dec']:.7f},{c['u']:.6f},{c['v']:.6f}\n")
