# PlateTrail

An iPhone app that reads licence plates from the live camera while you drive and keeps them as a per-trip log, entirely on the phone.

**Status: in development.** The app builds and runs; the trained plate detector is still being tuned. See [the M0 report](docs/reports/2026-12-m0-feasibility.md) for what has been measured so far.

- iOS 27, iPhone only. No third-party dependencies, no accounts, no servers.
- A plate is recorded only when a detector finds a plate, its text passes the plate rules, and at least five frames agree on every character. Missing a plate is preferred over recording a wrong one.
- Each record keeps the text, a small picture of the plate, the time, where the phone was, and a confidence.
- Trips can be exported to and imported from a `.platetrail` file.

## What leaves the phone

Nothing, with one exception: looking at a map asks Apple for map tiles of the area shown. Camera frames are analysed in memory and never saved; only the small plate crop is stored. The trip database is excluded from backups.

## Layout

| Target | Role |
|---|---|
| `RecognitionPipeline` | Generic real-time pipeline: frame sources, tiling, tracking, aggregation. Knows nothing about plates. |
| `PlateKit` | The plate profile: detectors, text reading, US plate rules, character voting. |
| `PlateStore` | Trips and sightings in SwiftData; the `.platetrail` archive. |
| `AppCore` | Themes, synthesized sounds, screen geometry. No UI framework. |
| `BenchCore`, `plate-bench` | macOS tool that scores detectors and the whole pipeline on photographs and video. |
| `App/` | The iOS app and its UI tests. |

## Development

```bash
swift test
```

UI tests drive the app with a generated road video in place of the camera:

```bash
swift run -c release plate-bench demo-video --out /tmp/platetrail-demo.mov
```

```bash
xcodebuild -project App/PlateTrail.xcodeproj -scheme PlateTrail -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Real footage and annotations of real plates are never committed. `TestData/manifest.json` lists the sources and `Scripts/fetch-test-data.sh` downloads them into `TestData/private/`.

## Training the detector

```bash
python3 Training/prepare-openimages.py
```

```bash
xcrun swift Training/train-detector.swift
```

## Attribution

The plate detector is trained with Create ML on the "Vehicle registration plate" boxes of [Open Images](https://storage.googleapis.com/openimages/web/index.html). The annotations are licensed by Google LLC under CC BY 4.0; the images are listed as CC BY 2.0. No training images are distributed with this project.

Test photographs come from Wikimedia Commons and test footage from the Internet Archive under the licences recorded in `TestData/manifest.json`.

## Using it on the road

Mount the phone where your local law allows and start the trip before you set off. The app is built to need no interaction while driving. Laws on phone mounts and on recording in public differ from place to place; following them is up to you.

## License

MIT
