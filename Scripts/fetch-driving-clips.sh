#!/bin/zsh
# Fetches a stretch of each listed YouTube driving video for local testing, and only if the video carries a
# Creative Commons Attribution licence and has a 4K stream. Nothing fetched goes into the repository; the ids are
# recorded in the measurement report so the clips can be found again.
#
# usage: Scripts/fetch-driving-clips.sh <folder> <from-seconds> <to-seconds> <video id>...
# Needs yt-dlp and ffmpeg.
set -u
out="$1"; from="$2"; to="$3"; shift 3
mkdir -p "$out"
for id in "$@"; do
  [[ -f "$out/yt_$id.mp4" ]] && continue
  meta=$(yt-dlp --no-warnings --print "%(license)s|%(height)s|%(fps)s|%(channel)s|%(title)s" -- "$id" 2>/dev/null)
  if [[ "$meta" != *"Creative Commons"* ]]; then echo "skip $id: licence is not Creative Commons"; continue; fi
  yt-dlp --no-warnings -q --download-sections "*$from-$to" -f "bv*[height=2160]" -o "$out/raw_$id.%(ext)s" -- "$id" 2>/dev/null
  raw=("$out"/raw_$id.*(N))
  if (( ${#raw} == 0 )); then echo "skip $id: no 4K stream"; continue; fi
  # Re-encoded to HEVC so that AVFoundation can read it.
  ffmpeg -v error -y -i "${raw[1]}" -c:v hevc_videotoolbox -b:v 30M -tag:v hvc1 -an "$out/yt_$id.mp4" && rm -f "${raw[@]}"
  echo "$id|$meta" >> "$out/meta.txt"
  echo "done $id"
done
