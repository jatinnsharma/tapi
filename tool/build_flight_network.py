"""Builds assets/data/flight_network.json: which Indian airports have direct
passenger flights to each other, and by whom.

Input: a folder with `edges.json` ([[page, page, {airline: [season, note]}]])
and `airports.json` ({page: {iata, lat, lng}}), read from the "Airlines and
destinations" tables of the airports' Wikipedia pages (CC BY-SA 4.0).

A route is kept as sure only when BOTH airports' pages list it; one listed on
one page alone is kept with "one": 1 so the app can say so. HAND_CHECKED holds
what was looked up elsewhere, with the source.

    python tool/build_flight_network.py <folder> <as-of date>
"""

import collections
import json
import re
import sys

folder, as_of = sys.argv[1], sys.argv[2]
edges = {
    (a, b): airlines
    for a, b, airlines in json.load(open(f"{folder}/edges.json", encoding="utf-8"))
}
airports = json.load(open(f"{folder}/airports_clean.json", encoding="utf-8"))

FLIGHTMAPPER = "https://info.flightmapper.net/route/YY_IXC_IXL"
FLIGHTSFROM = "https://www.flightsfrom.com/IXL-DEL"

# Looked up by hand. "days": weekdays each airline flies (1 = Monday).
HAND_CHECKED = {
    ("IXC", "IXL"): {
        "airlines": ["Air India", "IndiGo"],
        "days": {"IndiGo": [2, 4, 6], "Air India": [2, 6]},
        "times": {"IndiGo": "11:45", "Air India": "10:20"},
        "minutes": 65,
        "checked": "2026-12-25",
        "source": FLIGHTMAPPER,
    },
    ("DEL", "IXL"): {
        "airlines": ["Air India", "IndiGo"],
        "daily": True,
        "checked": "2026-12-25",
        "source": FLIGHTSFROM,
    },
    ("BOM", "IXL"): {"airlines": ["IndiGo"], "months": [7, 8, 9]},
}


# Names people know better than the label most pages use.
CITY = {
    "AIP": "Jalandhar (Adampur)",
    "DHM": "Dharamshala (Kangra)",
    "DXN": "Noida (Jewar)",
    "GOI": "Goa (Dabolim)",
    "GOX": "Goa (Mopa)",
    "HDO": "Ghaziabad (Hindon)",
    "HWR": "Ludhiana (Halwara)",
    "KUU": "Kullu (Bhuntar)",
    "PYB": "Jeypore (Odisha)",
    "ZER": "Ziro",
}


def runs(note):
    """Whether a "(begins …)" or "(ends …)" note leaves the route running."""
    if not note:
        return True
    m = re.search(r"(\d{1,2}) (\w+) (\d{4})", note)
    if not m:
        return True
    months = "January February March April May June July August September October November December".split()
    day = f"{m[3]}-{months.index(m[2]) + 1:02d}-{int(m[1]):02d}"
    if re.search(r"begin|resume|restart", note, re.I):
        return day <= as_of
    if re.search(r"until|end", note, re.I):
        return day >= as_of
    return True


pairs = collections.defaultdict(dict)
for (a, b), airlines in edges.items():
    if a not in airports or b not in airports:
        continue
    x, y = airports[a]["iata"], airports[b]["iata"]
    if x == y:
        continue
    kept = {n: s for n, (s, note) in airlines.items() if runs(note)}
    if kept:
        pairs[tuple(sorted((x, y)))][x] = kept

links = []
for pair in sorted(pairs):
    sides = list(pairs[pair].values())
    both = len(sides) == 2
    names = set(sides[0]) & set(sides[1]) if both else set()
    if not names:
        names, both = set().union(*sides), False
    seasonal = all(any(s.get(n) for s in sides) for n in names)
    row = {"a": pair[0], "b": pair[1], "airlines": sorted(names)}
    if seasonal:
        row["seasonal"] = 1
    if not both:
        row["one"] = 1
    if hand := HAND_CHECKED.get(pair):
        row.pop("one", None)
        row.pop("seasonal", None)
        row.update(hand)
    links.append(row)

used = {i for l in links for i in (l["a"], l["b"])}
out = {
    "source": "Airport pages on Wikipedia (CC BY-SA 4.0); times and days hand-checked where given",
    "asOf": as_of,
    "airports": sorted(
        (
            {
                "id": v["iata"],
                "city": CITY.get(v["iata"], v["city"]),
                "name": page,
                "lat": round(v["lat"], 4),
                "lng": round(v["lng"], 4),
            }
            for page, v in airports.items()
            if v["iata"] in used
        ),
        key=lambda x: x["id"],
    ),
    "links": links,
}
with open("assets/data/flight_network.json", "w", encoding="utf-8", newline="\n") as f:
    f.write('{\n "source": %s,\n "asOf": "%s",\n' % (json.dumps(out["source"]), as_of))
    for key in ("airports", "links"):
        rows = ",\n  ".join(json.dumps(r, ensure_ascii=False) for r in out[key])
        f.write(' "%s": [\n  %s\n ]%s\n' % (key, rows, "," if key == "airports" else ""))
    f.write("}\n")
print(len(out["airports"]), "airports,", len(links), "routes,", sum("one" in l for l in links), "on one page only,", sum("seasonal" in l for l in links), "seasonal")
