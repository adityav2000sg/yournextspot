#!/usr/bin/env python3
"""Draws the edges of Dubai's neighbourhoods into Sources/Precincts.swift's table (Sources/DubaiEdges.swift).
Edges: OpenStreetMap, through Overture Maps (credited in Profile). Needs pyarrow and shapely.
  python3 scripts/dubai-areas.py          writes the file
Smallest places first: City Walk sits inside Al Wasl, JBR inside Dubai Marina."""
import os, json, sys
import shapely.wkb as W, shapely.wkt as K
from shapely.ops import unary_union

RELEASE = "2026-12-16.0"
BOX = (55.0, 24.95, 55.5, 25.33)
CACHE = "/tmp/dubai-shapes.json"

# What people call it: what OpenStreetMap calls the pieces. "u:" is a land-use shape, the rest are districts.
NAMES = [
    ("JBR", ["u:Jumeirah Beach Residence"]),
    ("Bluewaters", ["Bluewaters"]),
    ("City Walk", ["u:City Walk"]),
    ("DIFC", ["Dubai International Financial Centre", "u:Dubai International Financial Centre"]),
    ("Dubai Design District", ["Dubai Design District"]),
    ("The Greens", ["u:The Greens"]),
    ("Dubai Media City", ["u:Dubai Media City"]),
    ("Dubai Internet City", ["u:Dubai Internet City"]),
    ("Dubai Marina", ["u:Dubai Marina", "Emaar Beachfront"]),
    ("JLT", ["Jumeirah Lakes Towers"]),
    ("Barsha Heights", ["Al Thanyah 1"]),
    ("Palm Jumeirah", ["Palm Jumeirah", "u:Palm Jumeirah"]),
    ("Dubai Healthcare City", ["Dubai Healthcare City"]),
    ("Al Jaddaf", ["Culture Village", "Al Jaddaf"]),
    ("Dubai Creek Harbour", ["u:Dubai Creek Harbour"]),
    ("Dubai Festival City", ["Dubai Festival City"]),
    ("Downtown Dubai", ["Downtown Dubai"]),
    ("Business Bay", ["Business Bay"]),
    ("Dubai Hills", ["u:Dubai Hills"]),
    ("Meydan", ["Meydan"]),
    ("Al Safa", ["Al Safa", "Al Safa 2"]),
    ("Umm Suqeim", ["Umm Suqeim", "Umm Suqeim 3", "Al Manara", "Umm Al Sheif"]),
    ("Al Bada'a", ["Al Bada'a"]),
    ("Al Wasl", ["Al Wasl"]),
    ("Al Satwa", ["Al Satwa", "Al Hudaiba"]),
    ("Jumeirah", ["Jumeirah", "Jumeirah 3"]),
    ("Al Jafiliya", ["Al Jafiliya"]),
    ("Trade Centre", ["Trade Centre"]),
    ("Al Karama", ["Al Karama"]),
    ("Oud Metha", ["Oud Metha"]),
    ("Umm Hurair", ["Umm Hurair", "Umm Hurair 1"]),
    ("Bur Dubai", ["Al Hamriya", "Al Raffa", "Al Mankhool", "Al Shindagha", "Al Souk Al Kabeer"]),
    ("Deira", ["Al Ras", "Al Dhagaya", "Al Bateen", "Al Sabkha", "Ayal Nasir", "Naif", "Al Rigga", "Al Muraqqabat", "Al Muteena",
               "Al Murar", "Al Baraha", "Al Khabisi", "Port Saeed", "Riggat Al Buteen", "Corniche Deira", "Abu Hail", "Hor Al Anz", "Al Waheda"]),
    ("Al Garhoud", ["Al Garhoud"]),
    ("Al Mamzar", ["Al Mamzar"]),
    ("Al Nahda", ["Al Nahda", "Al Nahda 1"]),
    ("Al Qusais", ["Al Qusais"]),
    ("Al Twar", ["Al Twar"]),
    ("Umm Ramool", ["Umm Ramool"]),
    ("Al Rashidiya", ["Al Rashidiya"]),
    ("Mirdif", ["Mirdif"]),
    ("Al Warqa", ["Al Warqa"]),
    ("Dubai Silicon Oasis", ["Dubai Silicon Oasis"]),
    ("International City", ["International City", "Warsan 1"]),
    ("Al Quoz", ["Al Quoz Community", "Al Quoz Industrial Area 1", "Al Quoz Industrial Area 2", "Al Quoz Industrial Area 3", "Al Quoz Industrial Area 4"]),
    ("Al Sufouh", ["Al Sufouh", "Al Sufouh 1", "Al Sufouh 2"]),
    ("Emirates Hills", ["Emirates Hills"]),
    ("Jumeirah Village Circle", ["Jumeirah Village Circle", "Al Barsha South 4"]),
    ("Motor City", ["Motor City", "Up Town Motor City"]),
    ("Arabian Ranches", ["Arabian Ranches", "Arabian Ranches 2"]),
    ("Discovery Gardens", ["Discovery Gardens"]),
    ("Jumeirah Village Triangle", ["Al Barsha South 5"]),
    ("The Springs", ["The Springs"]),
    ("Global Village", ["Global Village"]),
    ("Jebel Ali", ["Jabal Ali 1"]),
    ("Al Mina", ["Al Mina", "Port Rashid"]),
    ("Dubai Airport", ["Dubai International Airport"]),
]

# The official line runs down the middle of Al Wasl Road, but both sides of it are Al Wasl to everyone.
WIDER = {"Al Wasl": 0.001}

def shapes():
    if os.path.exists(CACHE): return json.load(open(CACHE))
    import pyarrow.dataset as ds, pyarrow.fs as fs, pyarrow.compute as pc
    s3 = fs.S3FileSystem(anonymous=True, region="us-west-2")
    f = lambda k: pc.field("bbox", k)
    out = {}
    for path, mark in (("divisions/type=division_area", ""), ("base/type=land_use", "u:")):
        d = ds.dataset(f"overturemaps-us-west-2/release/{RELEASE}/theme={path}", filesystem=s3, format="parquet")
        t = d.to_table(columns=["names", "geometry"], filter=(f("xmin") > BOX[0]) & (f("xmax") < BOX[2]) & (f("ymin") > BOX[1]) & (f("ymax") < BOX[3]) & pc.field("names", "primary").is_valid())
        for x in t.to_pylist():
            n = dict(x["names"].get("common") or []).get("en") or x["names"]["primary"]
            out.setdefault(mark + n, []).append(W.loads(x["geometry"]).wkt)
    json.dump(out, open(CACHE, "w"))
    return out

def drawn():
    all_, out = shapes(), []
    for name, parts in NAMES:
        found = []
        for p in parts:
            got = [g for g in (K.loads(w) for w in all_.get(p, [])) if g.geom_type in ("Polygon", "MultiPolygon")]
            if not got: print(f"no shape for {p} ({name})", file=sys.stderr)
            found += [g.buffer(0) for g in got]
        # 30 m of slack closes the roads between pieces; edges kept to about 25 m.
        g = unary_union(found).buffer(0.0003).buffer(-0.0002).simplify(0.00025)
        g = g.buffer(WIDER.get(name, 0)).simplify(0.00025)
        for piece in (g.geoms if g.geom_type == "MultiPolygon" else [g]):
            if piece.area * 11000 > 0.03: out.append((name, piece))
    return out

if __name__ == "__main__":
    rows = []
    for name, g in drawn():
        rows.append(f'        ("{name}", "' + " ".join(f"{round((y - 24.9) * 1e4)},{round((x - 55) * 1e4)}" for x, y in list(g.exterior.coords)[:-1]) + '"),')
    here = os.path.dirname(os.path.abspath(__file__))
    open(os.path.join(here, "../Sources/DubaiEdges.swift"), "w").write(
        "// Made by scripts/dubai-areas.py: change that, not this. Edges © OpenStreetMap contributors (credited in Profile).\n"
        "// This table is a simplified copy of their data, so the table itself is under the same licence: Open Database License 1.0,\n"
        "// https://opendatacommons.org/licenses/odbl/1-0/. That covers this table only, not the rest of the app.\n"
        "// Each corner is latitude and longitude in ten-thousandths of a degree north of 24.9 and east of 55.\n"
        "enum DubaiEdges {\n    static let all: [(name: String, edge: String)] = [\n" + "\n".join(rows) + "\n    ]\n}\n")
    print(len(rows), "shapes")
