#!/bin/sh
# Makes the README's recording and pictures (docs/media/) by playing a drawn drive through the app in the iOS simulator.
# Needs Xcode, ffmpeg and python3.
#
#   Scripts/make-readme-media.sh "<simulator name or id>"
#
# Xcode keeps a UI test's screen recording only when the test fails, so the run that plays the clip is told to
# fail at its end (PLATETRAIL_KEEP_RECORDING); "TEST FAILED" from this script's xcodebuild is expected.
# The simulator reads the clip several times slower than it plays, so the recording is sped up to about its real length.
set -eu
cd "$(dirname "$0")/.."
device="${1:?give a simulator name or id, as in: xcrun simctl list devices available}"
case "$device" in *-*-*-*-*) destination="platform=iOS Simulator,id=$device" ;; *) destination="platform=iOS Simulator,name=$device" ;; esac
work="$(mktemp -d)"
swift run -c release plate-bench demo-video --showcase --seconds 24 --out /tmp/platetrail-showcase.mov
TEST_RUNNER_PLATETRAIL_KEEP_RECORDING=1 xcodebuild -project App/PlateTrail.xcodeproj -scheme PlateTrail -destination "$destination" \
    -resultBundlePath "$work/result.xcresult" -only-testing:PlateTrailUITests/PlateTrailUITests/testShowcaseForTheReadme \
    test CODE_SIGNING_ALLOWED=NO > "$work/xcodebuild.log" 2>&1 || true
grep -q "failing on purpose" "$work/xcodebuild.log" || { echo "the run did not reach its end; see $work/xcodebuild.log" >&2; exit 1; }
xcrun xcresulttool export attachments --path "$work/result.xcresult" --output-path "$work/out" > /dev/null
mkdir -p docs/media
python3 - "$work/out" <<'PY'
import json, shutil, subprocess, sys
out = sys.argv[1]
for test in json.load(open(out + "/manifest.json")):
    for attachment in test.get("attachments", []):
        name, file = attachment.get("suggestedHumanReadableName", ""), out + "/" + attachment["exportedFileName"]
        if name.startswith("Screen Recording"):
            shutil.copy(file, out + "/recording.mp4")
        for still in ("home", "trip", "plate", "states", "settings"):
            if name.startswith("showcase-" + still):
                subprocess.run(["sips", "-Z", "1300", file, "--out", f"docs/media/{still}.png"], check=True, stdout=subprocess.DEVNULL)
PY
# From just after the trip starts to just before it ends; the recording is upright, the app was on its side.
length=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$work/out/recording.mp4")
live=$(python3 -c "print(max(20, float('$length') - 25))")
ffmpeg -v error -y -ss 9 -t "$live" -i "$work/out/recording.mp4" -vf "setpts=PTS/9,fps=10,transpose=2,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" -loop 0 docs/media/live.gif
ls -l docs/media
