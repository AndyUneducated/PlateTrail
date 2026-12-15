#!/usr/bin/env python3
"""Fetches a few recent plate photographs per state from Wikimedia Commons, to test state recognition on pictures
the model was not trained on. Files are freely licensed; their titles and licences are written to sources.json.
They stay under TestData/private. One request every few seconds.

usage: fetch-state-test-photos.py <output directory> [per state]
"""
import json, pathlib, re, sys, time, urllib.parse, urllib.request

API = "https://commons.wikimedia.org/w/api.php"
AGENT = {"User-Agent": "PlateTrailBench/0.1 (research tool; generic client)"}
STATES = {"AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado", "CT": "Connecticut",
          "DE": "Delaware", "FL": "Florida", "GA": "Georgia (U.S. state)", "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana",
          "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts",
          "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada",
          "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York (state)", "NC": "North Carolina",
          "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island",
          "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia",
          "WA": "Washington (state)", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming", "DC": "Washington, D.C."}

def call(**query):
    for attempt in range(4):
        time.sleep(4 + attempt * 20)
        try:
            with urllib.request.urlopen(urllib.request.Request(API + "?" + urllib.parse.urlencode({**query, "format": "json"}), headers=AGENT), timeout=60) as r:
                return json.load(r)
        except Exception as e:
            print("retry", e, flush=True)
    return {}

def main(out, per_state):
    out = pathlib.Path(out); out.mkdir(parents=True, exist_ok=True)
    sources = {}
    for code, name in STATES.items():
        folder = out / code
        if folder.exists() and len(list(folder.glob("*.jpg"))) >= per_state: continue
        folder.mkdir(exist_ok=True)
        titles = []
        for prefix in ("License plates of ", "Vehicle registration plates of "):
            members = call(action="query", list="categorymembers", cmtitle="Category:" + prefix + name, cmnamespace=6, cmlimit=500)
            titles += [m["title"] for m in members.get("query", {}).get("categorymembers", [])]
        recent = [t for t in titles if re.search(r"\.(jpe?g|png)$", t, re.I) and any(2000 <= int(y) <= 2026 for y in re.findall(r"(?<!\d)(20[0-2]\d)(?!\d)", t))]
        recent = [t for t in recent if not re.search(r"(?i)sticker|decal|temporary|motorcycle|trailer|truck|dealer|map|chart", t)][:per_state]
        got = 0
        for title in recent:
            info = call(action="query", titles=title, prop="imageinfo", iiprop="url|extmetadata", iiurlwidth=640)
            for page in info.get("query", {}).get("pages", {}).values():
                for image in page.get("imageinfo", []):
                    url = image.get("thumburl")
                    if not url: continue
                    time.sleep(4)
                    try:
                        with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60) as r: data = r.read()
                    except Exception as e:
                        print("failed", title, e, flush=True); continue
                    file = folder / f"{got:02d}.jpg"; file.write_bytes(data); got += 1
                    meta = image.get("extmetadata", {})
                    sources[f"{code}/{file.name}"] = {"title": title, "licence": meta.get("LicenseShortName", {}).get("value"),
                                                      "artist": re.sub(r"<[^>]+>", "", meta.get("Artist", {}).get("value", ""))[:80]}
        print(code, len(titles), "in category,", len(recent), "recent,", got, "fetched", flush=True)
        (out / "sources.json").write_text(json.dumps(sources, indent=1, ensure_ascii=False))

if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 6)
