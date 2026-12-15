#!/usr/bin/env python3
"""Fetches each US state's page and plate pictures from worldlicenseplates.com (by Michael Kustermann).

The site carries no licence, so what this fetches is for local training only: it goes under
TestData/private, which git ignores, and must not be redistributed. One request every few seconds.

usage: fetch-state-plates.py <output directory>
"""
import re, sys, time, pathlib, urllib.request

BASE = "http://www.worldlicenseplates.com/"
AGENT = {"User-Agent": "Mozilla/5.0 (research client)"}
PAUSE = 3.0

def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=60) as r:
        return r.read()

def main(out):
    out = pathlib.Path(out); (out / "pages").mkdir(parents=True, exist_ok=True); (out / "img").mkdir(exist_ok=True)
    index = get(BASE + "usa/US_USAX.html").decode("utf-8", "replace")
    (out / "pages" / "US_USAX.html").write_text(index)
    pages = sorted(set(re.findall(r'(?i)href\s*=\s*["\']?(US_[A-Z]{2}XX\.html)', index)))
    print(len(pages), "state pages", flush=True)
    for page in pages:
        name = page.split("/")[-1]
        target = out / "pages" / name
        if not target.exists():
            time.sleep(PAUSE)
            try: target.write_bytes(get(BASE + "usa/" + page))
            except Exception as e: print("page failed", name, e, flush=True); continue
        text = target.read_text(errors="replace")
        pictures = sorted(set(re.findall(r'(?i)(?:src|href)\s*=\s*["\']?\.\./jpglps/([A-Za-z0-9_]+\.jpg)', text)))
        for picture in pictures:
            file = out / "img" / picture
            if file.exists(): continue
            time.sleep(PAUSE)
            try: file.write_bytes(get(BASE + "jpglps/" + picture))
            except Exception as e: print("picture failed", picture, e, flush=True)
        print(name, len(pictures), "pictures", flush=True)

if __name__ == "__main__":
    main(sys.argv[1])
