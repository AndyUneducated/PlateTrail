# PlateTrail

An iPhone app that reads licence plates from the live camera while you drive and keeps them as a per-trip log, entirely on the phone.

[![Release](https://img.shields.io/github/v/release/AndyUneducated/PlateTrail?include_prereleases&label=release)](https://github.com/AndyUneducated/PlateTrail/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Platform](https://img.shields.io/badge/platform-iOS%2027%20%C2%B7%20iPhone-black?logo=apple)
![Third-party dependencies](https://img.shields.io/badge/third--party%20dependencies-0-brightgreen)
![On device](https://img.shields.io/badge/recognition-100%25%20on%20device-brightgreen)

<p align="center">
  <img src="docs/media/live.gif" width="820" alt="The live screen: plates on the cars ahead are outlined, read, and added to the trip one by one">
</p>
<p align="center">
  <img src="docs/media/trip.png" width="200" alt="A trip: the plates recorded, with their states and times">
  <img src="docs/media/plate.png" width="200" alt="One plate: its number, its picture, when it was first seen, its state">
  <img src="docs/media/states.png" width="200" alt="The states seen so far, as a tile map">
  <img src="docs/media/settings.png" width="200" alt="Settings: how carefully to record, which lens">
</p>
<p align="center"><sub>The app itself, running in the iOS simulator on a drawn road with made-up plates, sped up about nine times: the simulator has no camera, and nobody's real plate belongs in a README. To make these again: <a href="Scripts/make-readme-media.sh"><code>Scripts/make-readme-media.sh</code></a>.</sub></p>

**Tech stack**

![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Xcode](https://img.shields.io/badge/Xcode-27-147EFB?logo=xcode&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-27-000000?logo=apple&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-interface-0A84FF?logo=swift&logoColor=white)
![SwiftData](https://img.shields.io/badge/SwiftData-storage-0A84FF)
![Swift Concurrency](https://img.shields.io/badge/Swift%20Concurrency-actors%20%C2%B7%20task%20groups-F05138)
![Vision](https://img.shields.io/badge/Vision-text%20%C2%B7%20rectangles%20%C2%B7%20Core%20ML%20requests-5E5CE6)
![Core ML](https://img.shields.io/badge/Core%20ML-on--device%20inference-5E5CE6)
![Create ML](https://img.shields.io/badge/Create%20ML-training-5E5CE6)
![AVFoundation](https://img.shields.io/badge/AVFoundation-camera%20%C2%B7%20video%20%C2%B7%20audio-FF9F0A)
![Core Image](https://img.shields.io/badge/Core%20Image-perspective%20correction-FF9F0A)
![MapKit](https://img.shields.io/badge/MapKit-trip%20map-30D158)
![Core Location](https://img.shields.io/badge/Core%20Location-where%20a%20plate%20was%20seen-30D158)
![Swift Testing](https://img.shields.io/badge/Swift%20Testing-unit%20tests-8E8E93)
![XCUITest](https://img.shields.io/badge/XCUITest-UI%20tests-8E8E93)
![Swift Package Manager](https://img.shields.io/badge/SwiftPM-package-F05138?logo=swift&logoColor=white)
![Mermaid](https://img.shields.io/badge/Mermaid-diagrams-FF3670?logo=mermaid&logoColor=white)

> **Status: pre-release.** The app runs on a phone and its pipeline is measured on photographs, but it has not yet been through a full road test. See [Accuracy](#accuracy) for what has and has not been shown.

## What it does

| | |
|---|---|
| **Finds plates** | A detector trained for plates marks them in the camera picture. Road signs and shop fronts are passed over. Plate-shaped things on vehicles (a bumper sticker, a dealer's placard) can still be taken for plates; see [Accuracy](#accuracy). |
| **Reads them carefully** | A plate is recorded only after several frames agree on every character. Missing a plate is preferred over recording a wrong one. |
| **Shows it happening** | Corner marks follow each plate and close into a box as agreement builds; the number then flies into the tray. |
| **Keeps a trip log** | Number, a small picture of the plate, time, place, confidence and, when it can be told, the state. |
| **Stays on the phone** | No account, no server, no third-party code. Trips export to and import from a `.platetrail` file. |

## How a plate gets recorded

```mermaid
flowchart LR
    A[Camera frame<br/>4K] --> B[Find plates<br/>Core ML detector]
    B --> C[Follow each plate<br/>across frames]
    C --> D[Flatten<br/>find corners, undo tilt]
    D --> E[Read 3 ways<br/>as is · wider · narrower]
    E --> F{All three<br/>agree?}
    F -- no --> X[Frame ignored]
    F -- yes --> G[Plate rules<br/>4–8 characters, shape, margins]
    G --> V{Really a plate?<br/>second model looks at<br/>the plate and around it}
    V -- no --> X
    V -- yes --> H[Vote per character<br/>over frames]
    H --> I{5 frames<br/>agree?}
    I -- not yet --> C
    I -- yes --> J[(Recorded<br/>once per trip)]
```

Every step can only remove a reading, never invent one. That is where "better to miss than to be wrong" comes from.

### The life of one plate

```mermaid
stateDiagram-v2
    [*] --> Outlined: detector finds it
    Outlined --> Locking: a frame reads cleanly
    Locking --> Locking: more frames agree (corners close)
    Locking --> Outlined: frames disagree (progress falls back)
    Locking --> Recorded: enough frames agree
    Outlined --> Picture: 2 s without a number, or it leaves the view
    Picture --> Recorded: read later from the saved pictures
    Picture --> Kept: never read (not counted as a plate)
    Recorded --> [*]
    Kept --> [*]
```

### Recording modes

| Mode | A frame counts when | Recorded after | A plate that can't be read |
|---|---|---|---|
| **Steady** (default) | three readings of it agree | 5 agreeing frames | is kept as a picture |
| **Confirmed only** | three readings of it agree | 5 agreeing frames | is dropped |
| **As many as possible** | it is read once | 3 agreeing frames | is kept as a picture |

## Architecture

```mermaid
flowchart TB
    subgraph App["App/ — SwiftUI app"]
        UI[Screens<br/>Home · Live · Trip · States · Settings]
        RS[RecognitionSession]
        CAM[CameraSource<br/>AVFoundation]
    end
    subgraph Core["Swift package"]
        RP[RecognitionPipeline<br/>frames · tiling · tracking · voting<br/><i>knows nothing about plates</i>]
        PK[PlateKit<br/>detector · flattening · reading · US rules · states]
        PS[PlateStore<br/>SwiftData · .platetrail archive]
        AC[AppCore<br/>themes · sounds · geometry]
    end
    subgraph Tools["macOS tools"]
        PB[plate-bench<br/>experiments and scoring]
        TR[Training/<br/>Create ML scripts]
    end
    CAM --> RS --> RP
    RS --> PK
    PK --> RP
    RS --> PS
    UI --> RS
    UI --> PS
    UI --> AC
    PB --> PK
    PB --> RP
    TR -. models .-> PK
```

| Target | Role |
|---|---|
| `RecognitionPipeline` | Generic real-time pipeline: frame sources, tiling, attention, tracking, aggregation. Knows nothing about plates. |
| `PlateKit` | The plate profile: detector, corner finding, text reading, US plate rules, character voting, state names. |
| `PlateStore` | Trips and sightings in SwiftData; the `.platetrail` archive and its validation. |
| `AppCore` | Themes, synthesized sounds, screen geometry. No UI framework. |
| `BenchCore`, `plate-bench` | macOS tool that scores detectors, readers and the whole pipeline on photographs and video. |
| `App/` | The iOS app and its UI tests. |

### Keeping up with the camera

Searching a 4K frame exhaustively took 198 ms on a Mac. The app instead looks where it matters:

```mermaid
flowchart LR
    F[Frame] --> K[Known plates<br/>re-found in a small window each]
    F --> G[Whole frame, shrunk<br/>every few frames]
    F --> S[Two full-size tiles<br/>a different pair each frame]
    K --> M[Merge]
    G --> M
    S --> M
    M --> R[Regions to read]
```

The detector also runs on every other frame; in between, each plate's corners are found again inside its last box.

## Accuracy

Measured by playing labelled photographs of real plates as approaching vehicles (with shake and blur) through the whole pipeline. These are **not** road-test figures.

Two sets of photographs, Steady mode unless said:

| Set | Plates | Recorded correctly | Recorded wrongly | Missed | Recorded numbers that are wrong |
|---|---|---|---|---|---|
| Close-ups and collector photographs, many of antique plates | 71 | 62 to 64 | 3 | 4 to 6 | 5% |
| **Plates on vehicles in street photographs, North America** | 53 | 43 | 4 | 6 | **9%** |
| The same, "As many as possible" mode | 53 | 47 | 5 | 1 | 10% |
| **The same, with the plate verifier (what the app does now)** | 53 | 43 | 3 | 7 | **7%** |
| "As many as possible" mode, with the verifier | 53 | 47 | 4 | 2 | 8% |

The second set was added on 2026-12-15 and is the one to go by: photographs the detector never saw, each plate read by eye. It shows what the first set hid.

```mermaid
pie showData title What the wrong records on vehicles are (11 across 150 plates, before the year rule)
    "Not a plate: sticker, placard, plate frame" : 3
    "A picture on the plate read as a character" : 3
    "O for 0, I for 1" : 4
    "Misread while still small" : 1
```

How the first set moved during development (the 71 photographs, Steady mode):

```mermaid
xychart-beta
    title "Plates recorded correctly, of 71 (Steady mode)"
    x-axis ["Detector v0", "Detector v1", "+ flattening", "+ staggered reads"]
    y-axis "Recorded correctly" 0 --> 71
    bar [57, 59, 61, 64]
```

Tilted plates, Steady mode, before and after flattening:

| View | Before | After |
|---|---|---|
| Head-on | 59 | 61 |
| Turned 8° | 53 | 60 |
| Turned 15° | 50 | 56 |
| From the side | 54 | 56 |

What these figures do not show, and what they do:

- **The 2% target is not met, and is further off than the first set suggested.** On plates on vehicles, about 7% of recorded numbers are wrong with the verifier, 9% without. Every wrong record left is a misreading of a real plate: a picture on the plate read as a character, O for 0, I for 1.
- **The detector marks some things that are not plates, and a second model now refuses most of them.** Over 2,065 unseen street photographs, 26 of the 497 marks that read as a plate number were not plates (sponsor stickers, a police car's lettering, a dealer's placard): about 5%. The verifier refuses 19 of those 26 and 21 of the 471 plates, about half of which are dealers' show plates by their text. In 3,264 photographs with no vehicle it refuses 59 of the 73 marks that read as a number.
- **On real driving footage it records little.** In 33 minutes of 4K driving videos (Creative Commons, from YouTube) it recorded 17 numbers, one of them a word off a sign, while the detector marked thousands of plates too small to read. That footage is wide-angle and compressed, which the phone's camera is not; no footage from the phone exists yet.
- **A plate half hidden behind another vehicle can be recorded as a shorter, wrong number.** Not yet fixed.
- On about 18,000 frames of real road video without readable plates, nothing was recorded.

The full account, including the approaches that failed, is in [the measurement report](docs/reports/2026-12-m0-feasibility.md).

## Models

| Model | Job | Trained on | Size | State |
|---|---|---|---|---|
| `PlateDetector` | Finds plates in a frame | Open Images "Vehicle registration plate", 7,363 images | 32 MB | Shipped in the app |
| `PlateCharacters` | Reads a flattened plate character by character, as a second opinion | 16,000 made-up plates drawn by a script, plus 2,192 real plates | 33 MB | Experimental, not in the app: requiring it to agree removes every wrong record but misses 45 of 71 plates |
| `PlateStates` | Tells the state from a plate's look when its name can't be read | Collector reference sheets, cut into single plates | 0.3 MB | Experimental, not in the app: 90% right on clean photographs, 38% on plates found on vehicles |
| `PlateVerifier` | A second look at whatever reads as a plate number: a plate, or a sticker, a badge, a sign? | Cut-outs from Open Images photographs: 4,478 plates, and 3,375 other things (the detector's false marks, and lettering on vehicles, signs and shop fronts that reads as a number) | 7 KB | Shipped in the app: on unseen photographs it refuses about four in five non-plates that read as a number and about one plate in twenty-two |

All are trained with Create ML and run with Core ML through Vision. Training scripts are in [`Training/`](Training); training pictures are not in this repository.

## What leaves the phone

Nothing, with one exception: looking at a map asks Apple for map tiles of the area shown. Camera frames are analysed in memory and never saved; only the small plate crop is stored. The trip database is excluded from backups.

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

Test photographs and video are not in this repository; `Scripts/fetch-test-data.sh` fetches them and `TestData/manifest.json` lists the sources.

| Document | What it covers |
|---|---|
| [Design](docs/superpowers/specs/2026-12-14-platetrail-design.md) | Requirements, architecture, screens, roadmap, test plan |
| [Measurement report](docs/reports/2026-12-m0-feasibility.md) | Every experiment and its numbers |
| [Road-test checklist](docs/testing/road-test-checklist.md) | What to check on a real drive |

## Acknowledgements

- The plate detector is trained on [Open Images](https://storage.googleapis.com/openimages/web/index.html): annotations © Google LLC, CC BY 4.0; images CC BY 2.0.
- The Chinese-plate measurement uses a subset of [CCPD](https://github.com/detectRecog/CCPD) (MIT).
- State reference pictures come from [License Plates of the World](http://www.worldlicenseplates.com/) by Michael Kustermann and from Wikimedia Commons. They are used locally for training and testing and are not redistributed here.

## License

MIT
