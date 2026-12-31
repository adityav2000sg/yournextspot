#!/usr/bin/env python3
"""Makes Resources/map-towns.json: the towns the map can name by itself, from Natural Earth's populated places (public domain).
  curl -LO https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_populated_places.geojson
  python3 scripts/map-towns.py ne_10m_populated_places.geojson
Each is [English, es, pt, pl, country, latitude, longitude, people in thousands, outline key]. A name that's the same in a language is "".
Places people know by an island or a region (Bali, Phuket) come from the outlines we have, with the size given here."""
import json, pathlib, sys, unicodedata

HERE = pathlib.Path(__file__).resolve().parent.parent
plain = lambda s: "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c)).lower().replace("ł", "l")
ENGLISH = {"New York City": "New York", "Washington, D.C.": "Washington, DC", "Washington D.C.": "Washington, DC", "Greater Sudbury": "Sudbury", "Kraków": "Krakow", "The Hague": "The Hague"}
# Counted apart from the city they're in: the bigger name is the one to say. (Westminster is London, New Delhi is Delhi.)
INSIDE = {("New Delhi", "IN"), ("Newark", "US"), ("Santo Amaro", "BR")}
# Known by the island or the coast, not by a town. People in thousands: how much of a place it is on a map, not a census.
REGIONS = {"bali|ID": ("Bali", 4300), "phuket|TH": ("Phuket", 1200), "goa|IN": ("Goa", 1500), "jeju|KR": ("Jeju", 700), "okinawa|JP": ("Okinawa", 1200), "tenerife|ES": ("Tenerife", 900),
           "lanzarote|ES": ("Lanzarote", 300), "menorca|ES": ("Menorca", 200), "ibiza|ES": ("Ibiza", 300), "santorini|GR": ("Santorini", 100), "mykonos|GR": ("Mykonos", 100), "corfu|GR": ("Corfu", 200),
           "rhodes|GR": ("Rhodes", 200), "koh samui|TH": ("Koh Samui", 200), "langkawi|MY": ("Langkawi", 200), "zanzibar|TZ": ("Zanzibar", 700), "penang|MY": ("Penang", 1500)}
# Towns we have an outline for and Natural Earth hasn't: people in thousands.
MORE = {"avignon|FR": 90, "bodrum|TR": 180, "cannes|FR": 75, "girona|ES": 100, "hakone|JP": 12, "hoi an|VN": 120, "lucca|IT": 90, "matera|IT": 60, "nara|JP": 360, "noida|IN": 640,
        "padua|IT": 210, "positano|IT": 4, "sintra|PT": 40, "sorrento|IT": 17, "tivat|ME": 15, "ubud|ID": 100}

raw = json.load(open(sys.argv[1]))["features"]
keys = json.loads((HERE / "Resources/city-outlines.json").read_text())
centre = {}
for k, rings in keys.items():
    r, x, y, xs, ys = rings[0], 0, 0, [], []
    for i in range(0, len(r), 2): x += r[i]; y += r[i + 1]; xs.append(x / 1e4); ys.append(y / 1e4)
    centre[k] = (min(ys), max(ys), min(xs), max(xs))
out, used = [], set()
for f in raw:
    p = f["properties"]; cc = p["ISO_A2"] if p["ISO_A2"] not in ("-99", None) else {"Kosovo": "XK", "France": "FR", "Norway": "NO"}.get(p["ADM0NAME"], "")
    en = (p["NAME_EN"] or p["NAME"]).strip(); en = ENGLISH.get(en, en)
    if (en, cc) in INSIDE: continue
    la, lo = p["LATITUDE"], p["LONGITUDE"]
    pop = max(p["POP_MAX"], 1)
    key = next((k for n in (en, p["NAME"], p["NAMEASCII"], (p["NAMEALT"] or "-").split("|")[0]) for k in [f"{plain(n)}|{cc}".replace(", dc", " dc")] if k in keys and centre[k][0] - .3 < la < centre[k][1] + .3 and centre[k][2] - .3 < lo < centre[k][3] + .3), "")
    if key in REGIONS: key = ""
    if key: used.add(key)
    n = lambda k: "" if (p[k] or en) in (en, p["NAME_EN"]) else p[k].strip()
    out.append([en, n("NAME_ES"), n("NAME_PT"), n("NAME_PL"), cc, round(la, 3), round(lo, 3), max(1, round(pop / 1000)), key])
for k, (name, pop) in REGIONS.items():
    a, b, c, d = centre[k]
    # The town of the same name on it gives way to it.
    out = [t for t in out if not (t[4] == k[-2:] and plain(t[0]) == plain(name) and a - .3 < t[5] < b + .3 and c - .3 < t[6] < d + .3)]
    out.append([name, "", "", "", k[-2:], round((a + b) / 2, 3), round((c + d) / 2, 3), pop, k])
# In neither.
out.append(["Ajman", "", "", "Adżman", "AE", 25.405, 55.47, 490, ""])
for k, pop in MORE.items():
    a, b, c, d = centre[k]; name = " ".join(w[:1].upper() + w[1:] for w in k[:-3].split())
    if not any(plain(t[0]) == k[:-3] and t[4] == k[-2:] for t in out): out.append([name, "", "", "", k[-2:], round((a + b) / 2, 3), round((c + d) / 2, 3), pop, k])
    else: print("already there:", k)
out.sort(key=lambda t: -t[7])
(HERE / "Resources/map-towns.json").write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n")
print(len(out), "towns,", sum(1 for t in out if t[8]), "with an outline"); print("outlines not used:", sorted(set(keys) - used - set(REGIONS)))
