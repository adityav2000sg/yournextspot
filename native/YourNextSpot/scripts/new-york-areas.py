#!/usr/bin/env python3
"""Draws New York's neighbourhoods into Sources/NewYorkEdges.swift. Nobody publishes one line for them, so each is drawn here
from the streets people name as its borders; where two streets cross comes from OpenStreetMap, through Overture Maps
(credited in Profile). Needs pyarrow and shapely.   python3 scripts/new-york-areas.py
"A x B" is a crossing, (lat, lng) a point on the water. Smallest and surest first. Anywhere not drawn keeps Apple's borough."""
import os, json, sys
import shapely.wkb as W, shapely.wkt as K
from shapely.geometry import Point, Polygon
from shapely.ops import unary_union

RELEASE = "2026-12-16.0"
CACHE = "/tmp/new-york-roads.json"
w = lambda n: f"West {n} Street"
e = lambda n: f"East {n} Street"
AREAS = [
    # Manhattan
    ("Koreatown", (40.7476, -73.987), [f"{w('31st')} x 6th Avenue", f"{w('31st')} x 5th Avenue", f"{w('33rd')} x 5th Avenue", f"{w('33rd')} x 6th Avenue"]),
    ("Meatpacking District", (40.740, -74.007), [(40.7424, -74.0108), (40.7412, -74.0052), (40.7393, -74.0043), (40.7384, -74.0060), (40.7393, -74.0110)]),
    ("Battery Park City", (40.711, -74.016), ["Chambers Street x West Street", (40.7075, -74.0148), (40.7045, -74.0165), (40.7045, -74.0205), (40.7185, -74.0175)]),
    ("Tribeca", (40.718, -74.008), ["Canal Street x West Street", "Canal Street x Broadway", "Chambers Street x Broadway", "Chambers Street x West Street", (40.7180, -74.0170), (40.7262, -74.0145)]),
    ("NoHo", (40.728, -73.993), ["East Houston Street x Broadway", "East Houston Street x Bowery", (40.7291, -73.9900), "Astor Place x Broadway"]),
    ("Nolita", (40.722, -73.995), ["East Houston Street x Lafayette Street", "East Houston Street x Bowery", "Kenmare Street x Bowery", "Kenmare Street x Lafayette Street"]),
    ("Little Italy", (40.719, -73.997), ["Kenmare Street x Lafayette Street", "Kenmare Street x Bowery", "Canal Street x Bowery", "Canal Street x Lafayette Street"]),
    ("SoHo", (40.723, -74.000), ["West Houston Street x 6th Avenue", "East Houston Street x Lafayette Street", "Canal Street x Lafayette Street", "Canal Street x 6th Avenue"]),
    ("Hudson Square", (40.727, -74.007), [(40.7290, -74.0135), "West Houston Street x 6th Avenue", "Canal Street x 6th Avenue", "Canal Street x West Street", (40.7262, -74.0145)]),
    ("Chinatown", (40.715, -73.997), ["Canal Street x Lafayette Street", "Canal Street x Bowery", "Grand Street x Bowery", "Grand Street x Allen Street", "Division Street x Allen Street", "Madison Street x Catherine Street", "Worth Street x Lafayette Street"]),
    ("Financial District", (40.708, -74.010), ["Chambers Street x West Street", "Chambers Street x Broadway", (40.7125, -74.0040), (40.7085, -73.9985), (40.6995, -74.0100), (40.6995, -74.0185), (40.7045, -74.0165), (40.7075, -74.0148)]),
    ("Lower East Side", (40.716, -73.986), ["East Houston Street x Bowery", (40.7192, -73.9735), (40.7085, -73.9760), (40.7075, -73.9930), "Madison Street x Catherine Street", "Division Street x Allen Street", "Canal Street x Bowery"]),
    ("East Village", (40.727, -73.984), [f"{e('14th')} x 3rd Avenue", (40.7265, -73.9700), (40.7192, -73.9735), "East Houston Street x Bowery", (40.7291, -73.9900)]),
    ("Greenwich Village", (40.732, -73.997), [f"{w('14th')} x 6th Avenue", f"{e('14th')} x 3rd Avenue", (40.7291, -73.9900), "East Houston Street x Broadway", "West Houston Street x 6th Avenue"]),
    ("West Village", (40.735, -74.004), [(40.7420, -74.0120), f"{w('14th')} x 8th Avenue", f"{w('14th')} x 6th Avenue", "West Houston Street x 6th Avenue", (40.7290, -74.0135)]),
    ("Flatiron", (40.740, -73.990), [f"{w('14th')} x 6th Avenue", f"{w('25th')} x 6th Avenue", f"{e('25th')} x Park Avenue South", f"{e('14th')} x 4th Avenue"]),
    ("NoMad", (40.745, -73.987), [f"{w('25th')} x 6th Avenue", f"{w('31st')} x 6th Avenue", f"{e('31st')} x Lexington Avenue", f"{e('25th')} x Lexington Avenue"]),
    ("Gramercy", (40.737, -73.984), [f"{e('14th')} x 4th Avenue", f"{e('25th')} x Park Avenue South", f"{e('25th')} x Lexington Avenue", f"{e('23rd')} x 1st Avenue", f"{e('14th')} x 1st Avenue"]),
    ("Kips Bay", (40.742, -73.978), [f"{e('23rd')} x Lexington Avenue", f"{e('34th')} x Lexington Avenue", (40.7425, -73.9690), (40.7345, -73.9725), f"{e('23rd')} x 1st Avenue"]),
    ("Chelsea", (40.746, -74.001), [f"{w('14th')} x 6th Avenue", f"{w('30th')} x 6th Avenue", (40.7560, -74.0110), (40.7420, -74.0120)]),
    ("Murray Hill", (40.748, -73.977), [f"{e('31st')} x 5th Avenue", f"{e('42nd')} x 5th Avenue", f"{e('42nd')} x 3rd Avenue", (40.7480, -73.9660), (40.7425, -73.9690), f"{e('34th')} x Lexington Avenue", f"{e('31st')} x Lexington Avenue"]),
    ("Hudson Yards", (40.754, -74.002), [f"{w('30th')} x 10th Avenue", f"{w('36th')} x 10th Avenue", (40.7600, -74.0080), (40.7560, -74.0110)]),
    ("Hell's Kitchen", (40.763, -73.992), [f"{w('36th')} x 10th Avenue", f"{w('36th')} x 8th Avenue", f"{w('58th')} x 8th Avenue", f"{w('59th')} x 9th Avenue", (40.7740, -73.9970), (40.7600, -74.0080)]),
    ("Theater District", (40.759, -73.985), [f"{w('42nd')} x 8th Avenue", f"{w('42nd')} x 6th Avenue", f"{w('54th')} x 6th Avenue", f"{w('54th')} x 8th Avenue"]),
    ("Midtown East", (40.755, -73.971), [f"{e('42nd')} x 5th Avenue", f"{e('59th')} x 5th Avenue", (40.7565, -73.9560), (40.7480, -73.9660), f"{e('42nd')} x 3rd Avenue"]),
    ("Midtown", (40.755, -73.985), [f"{w('30th')} x 10th Avenue", f"{w('36th')} x 10th Avenue", f"{w('36th')} x 8th Avenue", f"{w('58th')} x 8th Avenue", (40.7644, -73.9730), f"{w('31st')} x 5th Avenue", f"{w('30th')} x 6th Avenue"]),
    ("Upper East Side", (40.774, -73.958), [f"{e('59th')} x 5th Avenue", f"{e('96th')} x 5th Avenue", (40.7820, -73.9400), (40.7760, -73.9400), (40.7565, -73.9560)]),
    ("Central Park", (40.782, -73.966), [f"{e('59th')} x 5th Avenue", (40.7681, -73.9817), (40.8003, -73.9582), (40.7969, -73.9495)]),
    ("Morningside Heights", (40.809, -73.962), [(40.8042, -73.9725), (40.8006, -73.9586), (40.8110, -73.9530), (40.8200, -73.9615)]),
    ("Upper West Side", (40.787, -73.975), [f"{w('59th')} x 9th Avenue", (40.7681, -73.9817), (40.8006, -73.9586), (40.8042, -73.9725), (40.7740, -73.9970)]),
    ("East Harlem", (40.795, -73.940), [f"{e('96th')} x 5th Avenue", f"{e('125th')} x 5th Avenue", (40.8130, -73.9340), (40.8035, -73.9280), (40.7900, -73.9360), (40.7820, -73.9400)]),
    ("Hamilton Heights", (40.825, -73.948), [f"{w('135th')} x Convent Avenue", f"{w('145th')} x Edgecombe Avenue", f"{w('155th')} x Edgecombe Avenue", (40.8345, -73.9530), (40.8200, -73.9615)]),
    ("Harlem", (40.812, -73.946), [(40.8006, -73.9586), (40.7969, -73.9495), f"{e('125th')} x 5th Avenue", (40.8130, -73.9340), (40.8300, -73.9345), f"{w('155th')} x Edgecombe Avenue", f"{w('135th')} x Convent Avenue", (40.8200, -73.9615), (40.8110, -73.9530)]),
    ("Washington Heights", (40.845, -73.938), [f"{w('155th')} x Edgecombe Avenue", (40.8300, -73.9345), (40.8630, -73.9210), (40.8685, -73.9335), (40.8345, -73.9530)]),
    # Brooklyn
    ("DUMBO", (40.703, -73.989), [(40.7062, -73.9945), (40.7062, -73.9820), (40.7008, -73.9815), (40.7008, -73.9905), (40.7025, -73.9960)]),
    ("Brooklyn Heights", (40.696, -73.994), [(40.7025, -73.9960), (40.7008, -73.9905), "Atlantic Avenue x Court Street", (40.6935, -74.0030)]),
    ("Fort Greene", (40.691, -73.975), ["Myrtle Avenue x Flatbush Avenue Extension", "Myrtle Avenue x Vanderbilt Avenue", "Atlantic Avenue x Vanderbilt Avenue", "Atlantic Avenue x Flatbush Avenue"]),
    ("Clinton Hill", (40.689, -73.966), ["Flushing Avenue x Vanderbilt Avenue", "Flushing Avenue x Classon Avenue", "Atlantic Avenue x Classon Avenue", "Atlantic Avenue x Vanderbilt Avenue"]),
    ("Downtown Brooklyn", (40.692, -73.986), [(40.7008, -73.9905), (40.6985, -73.9820), "Atlantic Avenue x Flatbush Avenue", "Schermerhorn Street x Smith Street", "Atlantic Avenue x Court Street"]),
    ("Boerum Hill", (40.686, -73.985), ["Schermerhorn Street x Smith Street", "Atlantic Avenue x 4th Avenue", "Warren Street x 4th Avenue", "Warren Street x Court Street", "Atlantic Avenue x Court Street"]),
    ("Cobble Hill", (40.687, -73.996), ["Atlantic Avenue x Court Street", "Degraw Street x Court Street", "Degraw Street x Hicks Street", "Atlantic Avenue x Hicks Street"]),
    ("Carroll Gardens", (40.679, -73.996), ["Degraw Street x Hicks Street", "Degraw Street x Bond Street", "4th Street x Bond Street", (40.6735, -73.9985), "Hamilton Avenue x Hicks Street"]),
    ("Gowanus", (40.674, -73.989), ["Warren Street x Bond Street", "Warren Street x 4th Avenue", "15th Street x 4th Avenue", (40.6700, -73.9985), (40.6735, -73.9985), "4th Street x Bond Street"]),
    ("Park Slope", (40.671, -73.979), ["Flatbush Avenue x 4th Avenue", (40.6735, -73.9705), "15th Street x Prospect Park West", "15th Street x 4th Avenue"]),
    ("Prospect Heights", (40.677, -73.968), ["Flatbush Avenue x 4th Avenue", "Atlantic Avenue x Washington Avenue", "Eastern Parkway x Washington Avenue", (40.6735, -73.9705)]),
    ("Red Hook", (40.676, -74.010), [(40.6865, -74.0085), "Hamilton Avenue x Hicks Street", (40.6735, -73.9985), (40.6680, -74.0030), (40.6690, -74.0200), (40.6815, -74.0190)]),
    ("Crown Heights", (40.670, -73.945), ["Atlantic Avenue x Washington Avenue", "Atlantic Avenue x Ralph Avenue", "East New York Avenue x Ralph Avenue", "Empire Boulevard x Utica Avenue", "Empire Boulevard x Washington Avenue"]),
    ("Bedford-Stuyvesant", (40.687, -73.942), ["Flushing Avenue x Classon Avenue", "Flushing Avenue x Broadway", (40.6793, -73.9040), "Atlantic Avenue x Ralph Avenue", "Atlantic Avenue x Classon Avenue"]),
    ("Greenpoint", (40.730, -73.951), [(40.7400, -73.9625), (40.7385, -73.9430), (40.7285, -73.9265), (40.7205, -73.9395), (40.7215, -73.9500), (40.7250, -73.9580), (40.7265, -73.9640)]),
    ("Williamsburg", (40.713, -73.955), [(40.7265, -73.9640), (40.7250, -73.9580), (40.7215, -73.9500), (40.7205, -73.9395), (40.7165, -73.9300), (40.7075, -73.9300), "Flushing Avenue x Broadway", "Flushing Avenue x Classon Avenue", (40.7055, -73.9720), (40.7160, -73.9700)]),
    ("Bushwick", (40.695, -73.918), ["Flushing Avenue x Broadway", (40.7075, -73.9300), (40.7075, -73.9215), (40.6995, -73.9115), (40.6900, -73.9010), (40.6793, -73.9040)]),
    # Queens
    ("Long Island City", (40.746, -73.948), [(40.7400, -73.9625), (40.7385, -73.9430), (40.7410, -73.9365), (40.7525, -73.9290), (40.7580, -73.9355), (40.7600, -73.9455), (40.7510, -73.9620)]),
    ("Astoria", (40.768, -73.920), [(40.7600, -73.9455), (40.7580, -73.9355), (40.7525, -73.9290), (40.7555, -73.9120), (40.7700, -73.9020), (40.7880, -73.9080), (40.7805, -73.9260), (40.7720, -73.9385)]),
]

def roads():
    if os.path.exists(CACHE): return json.load(open(CACHE))
    import pyarrow.dataset as ds, pyarrow.fs as fs, pyarrow.compute as pc
    f = lambda k: pc.field("bbox", k)
    d = ds.dataset(f"overturemaps-us-west-2/release/{RELEASE}/theme=transportation/type=segment", filesystem=fs.S3FileSystem(anonymous=True, region="us-west-2"), format="parquet")
    keep = (f("xmin") > -74.03) & (f("xmax") < -73.90) & (f("ymin") > 40.64) & (f("ymax") < 40.88) & (pc.field("subtype") == "road") & pc.field("names", "primary").is_valid() \
        & ~pc.field("class").isin(["footway", "steps", "path", "cycleway", "service"])
    out = {}
    for x in d.to_table(columns=["names", "geometry"], filter=keep).to_pylist(): out.setdefault(x["names"]["primary"], []).append(W.loads(x["geometry"]).wkt)
    json.dump(out, open(CACHE, "w"))
    return out

ROADS = roads(); LINES = {}
def line(n):
    if n not in LINES:
        if n not in ROADS: raise SystemExit(f"no street called {n}")
        LINES[n] = unary_union([K.loads(g) for g in ROADS[n]])
    return LINES[n]

def corner(c, near):
    if not isinstance(c, str): return (c[1], c[0])
    a, b = (line(n) for n in c.split(" x "))
    here = Point(near[1], near[0])
    # Within 60 m counts as a crossing: a street can stop short of the avenue or change its name there.
    spots = a.intersection(b)
    if spots.is_empty: spots = a.intersection(b.buffer(0.0006))
    if spots.is_empty: raise SystemExit(f"{c} don't cross")
    pts = [g.centroid for g in getattr(spots, "geoms", [spots])]
    p = min(pts, key=here.distance)
    if p.distance(here) > 0.035: raise SystemExit(f"{c} cross {p.distance(here) * 90:.1f} km away")
    return (p.x, p.y)

def drawn():
    out = []
    for name, near, corners in AREAS:
        g = Polygon([corner(c, near) for c in corners])
        if not g.is_valid: raise SystemExit(f"{name} crosses itself")
        if not g.contains(Point(near[1], near[0])): print("middle outside:", name, file=sys.stderr)
        out.append((name, g))
    return out

if __name__ == "__main__":
    rows = [f'        ("{n}", "' + " ".join(f"{round((y - 40.5) * 1e4)},{round((x + 74.1) * 1e4)}" for x, y in list(g.exterior.coords)[:-1]) + '"),' for n, g in drawn()]
    here = os.path.dirname(os.path.abspath(__file__))
    open(os.path.join(here, "../Sources/NewYorkEdges.swift"), "w").write(
        "// Made by scripts/new-york-areas.py: change that, not this. Street corners © OpenStreetMap contributors (credited in Profile),\n"
        "// so this table, and only the table, is under the Open Database License 1.0: https://opendatacommons.org/licenses/odbl/1-0/.\n"
        "// Each corner is latitude and longitude in ten-thousandths of a degree north of 40.5 and east of -74.1.\n"
        "enum NewYorkEdges {\n    static let all: [(name: String, edge: String)] = [\n" + "\n".join(rows) + "\n    ]\n}\n")
    print(len(rows), "shapes")
