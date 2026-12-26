# PlateTrail

An iPhone app that reads licence plates from the live camera while you drive and keeps them as a per-trip log, entirely on the phone.

[![Release](https://img.shields.io/github/v/release/AndyUneducated/PlateTrail?include_prereleases&label=release)](https://github.com/AndyUneducated/PlateTrail/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Platform](https://img.shields.io/badge/platform-iOS%2027%20%C2%B7%20iPhone-black?logo=apple)
![Third-party code](https://img.shields.io/badge/third--party%20code-0-brightgreen)
![Third-party models](https://img.shields.io/badge/third--party%20models-1%20(MIT)-yellow)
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

> **North star:** of the plates a person could read in real driving footage, how many the app records correctly. Replayed as a phone runs in traffic, on 134 such plates: **51%** in Steady mode (2.4% of its records wrong, red line 2%) and **66%** in "As many as possible" (5.6%, red line 10%). On 48 plates in clips nothing was tuned on: 31% and 56%. The released v0.7.3 gave 24%. The [scoreboard](docs/SCOREBOARD.md) is kept at every release.

> **Status: pre-release.** The app runs on a phone and its pipeline is measured on photographs, but it has not yet been through a full road test. See [Accuracy](#accuracy) for what has and has not been shown.

## What it does

| | |
|---|---|
| **Finds plates** | A detector trained for plates marks them in the camera picture. Road signs and shop fronts are passed over. Plate-shaped things on vehicles (a bumper sticker, a dealer's placard) can still be taken for plates; see [Accuracy](#accuracy). |
| **Reads them carefully** | A plate is recorded only after several frames agree on every character. Missing a plate is preferred over recording a wrong one. |
| **Shows it happening** | Corner marks follow each plate and close into a box as agreement builds; the number then flies into the tray. |
| **Keeps a trip log** | Number, a small picture of the plate, time, place, confidence and, when it can be told, the state. |
| **Stays on the phone** | No account, no server, no third-party code. One of its models, a plate reader, is open source and not trained here ([notices](THIRD-PARTY-NOTICES.md)). Trips export to and import from a `.platetrail` file. |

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
    Outlined --> Picture: known to be a plate (the verifier, and a plate number can be made out), about 1 s
    Picture --> Recorded: frames agree and its pictures show that number, or two of its saved pictures agree after it leaves
    Picture --> Picture: its pictures read as another plate (the outline slid onto a neighbour): split in two
    Picture --> Kept: never read (not counted as a plate)
    Kept --> Recorded: read again later, or the same plate is recorded
    Recorded --> [*]
    Kept --> [*]
```

Every outlined plate is read again a few times a second. When it reads surely as another plate, the outline has slid onto a neighbour (plates side by side, or a cut in a video): it starts over as a new plate, and whatever was kept of the first one is kept apart. A picture in the list is only ever given a number its own pictures agree with. Pictures not read keep every view of the plate, and can be read again from the trip's page once reading has finished.

### Recording modes

| Mode | A frame counts when | Recorded after | A plate that can't be read |
|---|---|---|---|
| **Steady** (default) | the plate reader is sure of every character | 4 agreeing frames, 3 of them also read the same by the system's recogniser; or 8 that all say the same | is kept as a picture |
| **Confirmed only** | the same | the same | is dropped |
| **As many as possible** | the same, from smaller plates too | 3 agreeing frames; a number that is easily misread (all digits, or with an I, O or Q) also needs the system's recogniser once | is kept as a picture |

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

Three sets of photographs, Steady mode unless said. "Wrong among records" is the figure that matters: of the numbers that end up in the list, how many are wrong.

| Set | Plates | Right | Wrong | Missed | Wrong among records |
|---|---|---|---|---|---|
| Close-ups and collector photographs, many of antique plates | 71 | 62 to 64 | 3 | 4 to 6 | 5% |
| Plates on vehicles in street photographs, North America (2026-12-15) | 53 | 43 | 3 | 7 | 7% |
| The same source enlarged, with 37 plate holders that carry no number | 112 | 73 | 2 | 37 | 4% (3 of 76) |
| The same, with a plate too small to read no longer made to wait | 112 | 82 | 2 | 28 | 3.5% (3 of 85) |
| The same, with a second reader that must agree on every frame | 112 | 84 | 0 | 28 | 0% (0 of 84) |
| **The same, Steady now: the plate reader leads, the system's recogniser has to agree on three frames** | 112 | 93 | 0 | 19 | **0%** (0 of 93) |
| The same, "As many as possible" mode before the plate reader (read small plates too) | 112 | 92 | 7 | 13 | 8% (8 of 100) |
| **The same, "As many as possible" mode now: the plate reader leads, the system's recogniser has to agree once** | 112 | 95 | 0 | 17 | **0%** (0 of 95) |

The third set is the one to go by: photographs the detector never saw, each plate read by eye, and blank plates, dealers' name plates and plates cut off by the picture's edge counted as things that must not be recorded.

**And a check against real driving footage**, which says more than any of them. Twenty-five 4K clips, about 89 minutes (Creative Commons, from YouTube; eleven from New York, New Jersey, Los Angeles, Dallas, Des Moines and Omaha, fourteen from Kansas City, Denver, Milwaukee, Dallas, Los Angeles and Georgia), every second frame, every record compared with the picture it came from. The clips run at 24 to 60 frames a second, so "every second frame" is anything from 12 to 30 a second; the last two rows are all 25 clips read at about 15 a second, a little under the phone's 19:

| Clips | Records | Right | Misread | Not a plate | Could not be judged |
|---|---|---|---|---|---|
| The first eleven | 13 | 11 | 0 | 0 | 2 |
| Fourteen more, before the road-words rule | 25 | 17 | 0 | 7 | 1 |
| All 25, with words of the road refused | 35 | 28 | 0 | 4 | 3 |
| **All 25, as the app is now** (verifier retrained on 17 of them) | 32 | 28 | 0 | 1 | 3 |
| Of those, the eight clips the verifier never saw: before | 20 | 16 | 0 | 3 | 1 |
| The same eight: after | 17 | 16 | 0 | 0 | 1 |
| All 25 at about 15 frames a second, before the second reader | 31 | 28 | 0 | 0 | 3 |
| All 25 at about 15 frames a second, both readers agreeing on every frame | 51 | 47 | 1 | 0 | 3 |
| **The same, as the app is now (Steady)** | 76 | 70 | 2 | 0 | 4 |
| **The same, "As many as possible" mode** | 93 | 82 | 3 | 0 | 8 |

**What it misses.** This is now the number the project steers by, and it has its own page: the [scoreboard](docs/SCOREBOARD.md). In the 25 clips a person can read 134 plates in their clearest view (100 pixels wide or more, each read by eye). The released app (v0.7.3) records 57 of them in Steady mode at about 15 frames a second, and 32 replayed the way a phone runs in traffic: ten frames a second, with the detector's full search on every other frame. The code of 2026-12-26, with the app's exact settings and as a phone runs, records 68 in Steady mode and 88 in "As many as possible".

The first eleven clips looked clean. The next fourteen have freeway signs and trucks in view, and seven of their 25 records were an exit sign, a street sign, a word on a trailer or the lettering on a plate frame. Read on every frame instead of every second one, the same fourteen clips give 53 records, of which 35 are right, 4 are misread and 13 are not plates. Readings that are plainly words of the road (`EXIT 12`, `CAUTION`, `22ND`, `U-HAUL`) are now refused. The verifier was then retrained with cut-outs from seventeen of the clips, sorted by eye, and tested on the other eight: the three records there that were not plates are gone and no right record was lost. Read on every frame, those eight clips still record one fleet number painted on a van.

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

- **The 2% target is reached on these tests and not shown to hold.** With two readers that must agree, none of 84 records from photographs is wrong and one of 48 judged records from the clips is (`XHZS43` recorded as `XHZ543`). That is too few records to claim 2%, the clips are web footage, and seventeen of the 25 were used to train the verifier.
- **Small plates misread the same way in every frame**, so agreement between frames does not catch them. Waiting for 100 pixels does, at a price: Steady records fewer plates than it did (73 of 112 on photographs, where it was 78). Starting at 90 pixels was tried: one more right record on the clips and one more wrong one, so 100 stays.
- **Most plates on real footage are still missed: 39 of 62 at about 15 frames a second** (45 before the second reader). Of the 45, twelve were never read by text recognition in any frame; the rest were read right in some frames and not in enough. A plate whose readings disagree in one frame is made to wait before it is looked at again. Looking again at once records a third more plates (37 against 28 on the 25 clips) and six wrong ones where there were none, because the plates that disagree with themselves most are the ones being misread; a rule to tell the two apart worked on photographs (80 right and 1 wrong of 112, against 73 and 3) and failed on the clips. So the wait stays. More frames a second record more plates, and more wrong ones with them: an earlier claim here that frame rate costs nothing in wrong records was not borne out. On photographs, taking each of the 112 plates at its clearest (before two rules were loosened), 57 read correctly at every step; 30 are held back because repeated readings disagree, 10 are not read as a number, 6 sit in frames that make the box nearly square, 5 are refused by the verifier, 3 are not found.
- **The detector marks many things that are not plates** (road signs, telephone numbers on vans, guard rails). On photographs the reader and the verifier keep nearly all of them out of the list: over 2,065 unseen street photographs the verifier trained on photographs alone refused 19 of the 26 that read like a number, and 21 of 471 real plates. On driving footage the first verifier let through one in eleven of the non-plates that read as a number; the one now shipped, trained with road cut-outs too, lets through one in forty (49 of 2,077 from clips it never saw) and keeps 1,355 of 1,359 plates. It refuses more real plates on photographs than before: about one in eight where it was one in eleven.
- **A plate half hidden behind another vehicle** reads as one end of its number. If the plate is also seen whole within twenty seconds the two are joined; if it never is, the short number stays. Tested by unit tests only.
- **Nothing here was filmed with the phone.** The footage is wide-angle and compressed; the app uses the 2x lens. Whether 100 pixels is the right width for the phone's camera is not known.
- On about 18,000 frames of real road video without readable plates, nothing was recorded.

The full account, including the approaches that failed, is in [the measurement report](docs/reports/2026-12-m0-feasibility.md).

## Models

| Model | Job | Trained on | Size | State |
|---|---|---|---|---|
| `PlateDetector` | Finds plates in a frame | Open Images "Vehicle registration plate", 7,363 images | 32 MB | Shipped in the app |
| `PlateCharacters` | Reads a flattened plate character by character, as a second opinion | 16,000 made-up plates drawn by a script, plus 2,192 real plates | 33 MB | Experimental, not in the app: requiring it to agree removes every wrong record but misses 45 of 71 plates |
| `PlateStates` | Tells the state from a plate's look when its name can't be read | Collector reference sheets, cut into single plates | 0.3 MB | Experimental, not in the app: 90% right on clean photographs, 38% on plates found on vehicles |
| `PlateVerifier` | A second look at whatever reads as a plate number: a plate, or a sticker, a badge, a sign? | Cut-outs from Open Images photographs (3,000 plates, 3,375 other things) and from seventeen driving clips (387 plates, 1,060 signs, shop fronts and lettering on trucks that read as a number), sorted by eye | 0.9 MB | Shipped in the app: of non-plates that read as a number it lets through 1 in 40 from unseen driving clips and 1 in 38 from unseen photographs; it refuses 4 of 1,359 plates on the clips and about one in eight on photographs |
| `PlateReader` | Reads the number on a flattened plate, as a second reader that must agree with the system's | Not trained here: [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr) `cct-s-v2-global`, converted to Core ML | 5 MB | Shipped in the app: right on 82% of single views of a plate where the system's recogniser is right on 43%; alone it gets about one record in twenty wrong, so it is only used in agreement |

The first four are trained with Create ML; all run with Core ML. Training scripts are in [`Training/`](Training); training pictures are not in this repository.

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

- The plate reader is the `cct-s-v2-global` model of [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr) by ankandrew (MIT), converted to Core ML. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
- The plate detector is trained on [Open Images](https://storage.googleapis.com/openimages/web/index.html): annotations © Google LLC, CC BY 4.0; images CC BY 2.0.
- The Chinese-plate measurement uses a subset of [CCPD](https://github.com/detectRecog/CCPD) (MIT).
- State reference pictures come from [License Plates of the World](http://www.worldlicenseplates.com/) by Michael Kustermann and from Wikimedia Commons. They are used locally for training and testing and are not redistributed here.

## License

MIT
