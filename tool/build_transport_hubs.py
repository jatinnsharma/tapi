#!/usr/bin/env python3
"""Builds assets/data/transport_hubs.json: every bus stand, taxi stand,
railway and metro station, airport, ferry and ropeway in India on
OpenStreetMap, so the app finds them without internet.

    python tool/build_transport_hubs.py <empty folder for the raw answers>

Asks Overpass once a kind (about a minute in all); answers already in the
folder are used again. Run it every few months. Which entries are any use is
decided in the app (hubTypeOf in nearby_hubs.dart), not here.
"""

import csv
import datetime
import io
import json
import pathlib
import subprocess
import sys

ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
]
HEAD = (
    '[out:csv(::type,::id,::lat,::lon,name,"name:en",station,iata,aerialway;'
    'false;"\\t")][timeout:90];'
    'area["ISO3166-1"="IN"]["admin_level"="2"]->.in;'
)
QUERIES = {
    "air": 'nwr(area.in)["aeroway"="aerodrome"]["iata"];out center;',
    "ferry": 'nwr(area.in)["amenity"="ferry_terminal"];out center;',
    "ropeway": 'nwr(area.in)["aerialway"~"^(station|cable_car|gondola)$"];'
    "out center;",
    "taxi": 'nwr(area.in)["amenity"="taxi"];out center;',
    "rail": 'node(area.in)["railway"="station"];out;',
    "bus": 'nwr(area.in)["amenity"="bus_station"];out center;',
}
CITY_RAIL = {"subway", "light_rail", "monorail"}
OUT = pathlib.Path(__file__).parent.parent / "assets/data/transport_hubs.json"


def fetch(kind: str, query: str, file: pathlib.Path) -> None:
    for endpoint in ENDPOINTS:
        part = file.with_suffix(".part")
        done = subprocess.run(
            ["curl", "-sS", "--fail", "-m", "100", "-A", "tabi-data-build",
             "--data-urlencode", "data=" + HEAD + query, "-o", str(part),
             endpoint]
        )
        if done.returncode == 0 and part.read_text("utf-8")[:4] in (
            "node", "way\t", "rela",
        ):
            part.replace(file)
            return
    sys.exit(f"No server answered for {kind}. Try again later.")


def main() -> None:
    raw = pathlib.Path(sys.argv[1])
    hubs: dict[str, list] = {}
    for kind, query in QUERIES.items():
        file = raw / f"{kind}.tsv"
        if not file.exists():
            fetch(kind, query, file)
        text = io.StringIO(file.read_text("utf-8"))
        for cells in csv.reader(text, delimiter="\t"):
            _, _, lat, lon, name, english, station, *_ = cells
            if not lat or not lon:
                continue
            into = "metro" if kind == "rail" and station in CITY_RAIL else kind
            row = [round(float(lat), 4), round(float(lon), 4)]
            label = " ".join((english or name).split())
            hubs.setdefault(into, []).append(row + [label] if label else row)
    for rows in hubs.values():
        rows.sort(key=lambda r: (r[0], r[1], r[2:]))
    data = {
        "source": "OpenStreetMap contributors, ODbL",
        "asOf": datetime.date.fromtimestamp(
            max(f.stat().st_mtime for f in raw.glob("*.tsv"))
        ).isoformat(),
        "hubs": hubs,
    }
    OUT.write_text(
        json.dumps(data, ensure_ascii=False, separators=(",", ":")), "utf-8"
    )
    print({k: len(v) for k, v in hubs.items()}, OUT.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
