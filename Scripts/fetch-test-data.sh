#!/bin/sh
# Downloads the footage and photographs listed in TestData/manifest.json into TestData/private/.
# Needs python3, curl and, for the two WebM sources, ffmpeg. Wikimedia rate-limits: photos are fetched slowly.
set -eu
cd "$(dirname "$0")/.."
mkdir -p TestData/private/videos TestData/private/photos
python3 - <<'PY'
import json, os, subprocess, time, urllib.parse, urllib.request
agent = {"User-Agent": "PlateTrailBench/0.1 (test data fetch)"}
manifest = json.load(open("TestData/manifest.json"))
for video in manifest["videos"]:
    target = "TestData/private/videos/" + video["file"]
    if os.path.exists(target):
        continue
    source = video["source"]
    if source.endswith(".webm"):
        raw = target[:-4] + ".webm"
        subprocess.run(["curl", "-sL", "-o", raw, source], check=True)
        limit = ["-t", "420"] if video["file"] == "night-test.mp4" else []
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw, *limit, "-c:v", "h264_videotoolbox", "-b:v", "20M", "-an", target], check=True)
    else:
        subprocess.run(["curl", "-sL", "-o", target, source], check=True)
    print("fetched", video["file"])
for photo in manifest["photos"]:
    target = "TestData/private/photos/" + photo["file"]
    if os.path.exists(target):
        continue
    title = urllib.parse.unquote(photo["page"].rsplit("/", 1)[1])
    query = urllib.parse.urlencode({"action": "query", "titles": title, "prop": "imageinfo", "iiprop": "url", "iiurlwidth": "2560", "format": "json"})
    request = urllib.request.Request("https://commons.wikimedia.org/w/api.php?" + query, headers=agent)
    page = next(iter(json.load(urllib.request.urlopen(request, timeout=60))["query"]["pages"].values()))
    info = page["imageinfo"][0]
    request = urllib.request.Request(info.get("thumburl") or info["url"], headers=agent)
    open(target, "wb").write(urllib.request.urlopen(request, timeout=120).read())
    print("fetched", photo["file"])
    time.sleep(5)
PY
