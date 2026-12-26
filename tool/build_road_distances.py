"""Fills "roads" in assets/data/route_modes.json: the road kilometres between
every two places in it, for the taxi (or own car) all the way.

Distances come from OpenStreetMap's roads through routing.openstreetmap.de
(one request for the whole table). Its driving times are not used: it takes
hill roads at the speed of the plains (see drive_time.dart).

    python tool/build_road_distances.py <as-of date>
"""

import json
import re
import sys
import urllib.request

PATH = "assets/data/route_modes.json"
as_of = sys.argv[1]
text = open(PATH, encoding="utf-8", newline="").read()
places = json.loads(text)["places"]
ids = [p["id"] for p in places]

points = ";".join(f"{p['longitude']},{p['latitude']}" for p in places)
request = urllib.request.Request(
    "https://routing.openstreetmap.de/routed-car/table/v1/driving/"
    f"{points}?annotations=distance",
    headers={"User-Agent": "TravelDataCheck/1.0"},
)
answer = json.load(urllib.request.urlopen(request, timeout=60))
assert answer["code"] == "Ok", answer
table = answer["distances"]


# The server takes a footpath-like short cut; the bus road is longer.
HAND_CHECKED = {("kalpa", "reckong-peo"): 7}


def km(a, b):
    if (a, b) in HAND_CHECKED:
        return HAND_CHECKED[a, b]
    i, j = ids.index(a), ids.index(b)
    return round(min(table[i][j], table[j][i]) / 1000)


# The shortest road crosses Kunzum Pass, or Jalori Pass on the way round it:
# under snow from November to May, so the way is through Shimla and Kinnaur.
WINTER_MONTHS = [11, 12, 1, 2, 3, 4, 5]
WINTER_VIA = {
    ("bhuntar", "kaza"): "shimla",
    ("kaza", "manali"): "shimla",
    ("kaza", "mandi"): "shimla",
}


def line(a, others):
    inside = ", ".join(f'"{b}": {n}' for b, n in others)
    return f'      "{a}": {{{inside}}}'


rows = [
    line(a, [(b, km(a, b)) for b in ids[i + 1 :]])
    for i, a in enumerate(ids[:-1])
]
winter = {}
for (a, b), via in WINTER_VIA.items():
    a, b = sorted((a, b), key=ids.index)
    winter.setdefault(a, []).append((b, km(a, via) + km(via, b)))
block = "\n".join(
    [
        '  "roads": {',
        f'    "checkedOn": "{as_of}",',
        '    "source": "OpenStreetMap roads (routing.openstreetmap.de)",',
        '    "km": {',
        ",\n".join(rows),
        "    },",
        f'    "winterMonths": {json.dumps(WINTER_MONTHS)},',
        '    "winterKm": {',
        ",\n".join(line(a, others) for a, others in winter.items()),
        "    }",
        "  },",
    ]
)
text = re.sub(r'  "roads": \{.*?\n  \},\r?\n', "", text, flags=re.S)
end = "\r\n" if "\r\n" in text else "\n"
taxi = re.search(r'  "taxi": \{[^\n]*\n', text)
text = text[: taxi.end()] + block.replace("\n", end) + end + text[taxi.end() :]
json.loads(text)
open(PATH, "w", encoding="utf-8", newline="").write(text)
print(len(rows), "rows;", winter)
