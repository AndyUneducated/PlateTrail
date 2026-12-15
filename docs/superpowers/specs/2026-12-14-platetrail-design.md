# PlateTrail Design Document

Date: 2026-12-14 · Status: awaiting approval

Marking convention: **[Your decision]** is something you said explicitly in our conversation; **[My decision]** is a decision I made for you, and you can reject it.

---

## 1. Intent

An iPhone app: while you drive, the phone sits in a mount, the camera reads the plates of the vehicles ahead in real time, and the app records the plate text with the time and location as one "trip", for you to look back at later.

What is wanted most is to **read what the plate says**. Recognizing which state a plate belongs to comes later.

## 2. Goals, non-goals, anti-goals

### Goals (first version)
- Read the text on plates in the picture in real time and record it. [Your decision]
- The recorded text must really be on a plate. It must not come from a road sign, an advertisement or lettering on a vehicle body. [Your decision]
- The picture shows an AR-style tracking frame around each plate. On first confirmation there is an animation in which the text is highlighted and collected into the record; after that only the frame stays. [Your decision]
- Each record stores: the plate text, a small cropped image of the plate, the time of first recognition, the GPS location where it first appeared, and the recognition confidence. [Your decision]
- Each drive is one trip (session), stored on the device; the built-in map shows where each plate first appeared. [Your decision]
- Trip data can be imported and exported. [Your decision]
- Several colour themes, each with a light and a dark version, able to follow the system appearance; the default is "Amber Gauge". [Your decision]
- Landscape is the main orientation; portrait is also supported. [Your decision]
- The confirmation sound can be set, with several options. [Your decision]
- The recognition pipeline is built as a general real-time recognition pipeline. The "find the plate" step can be replaced, which leaves room for a self-trained model later. [Your decision]
- Zero third-party dependencies, zero third-party tokens, no network access; only iOS 27 system capabilities are used. [Your decision]
- Public on GitHub, under the account AndyUneducated. [Your decision]

### Non-goals (not in the first version)
- Recognizing the state a plate belongs to (late in the roadmap).
- A self-trained plate detection model (approach C, late in the roadmap; the structure leaves room for it).
- Plate formats from outside the United States.
- iPad, Mac, CarPlay, Apple Watch.
- Cloud sync, accounts, sharing to social platforms.
- Recording the route line, speed, vehicle model or vehicle colour.
- Running in the background (the system does not allow camera use in the background).

### Anti-goals (any of these counts as failure)
- **Wrong records**: recording text that is not a plate as a plate, or misreading a plate number and still recording it as a certain result. Better to miss the plate.
- Any data leaving the phone (except export files that you start by hand).
- Needing to touch or watch the screen while driving for the app to work normally.
- Real plate data or road test videos appearing in the public repository.

## 3. Constraints

| Constraint | Notes |
|---|---|
| System version | iOS 27 only, iPhone only. [My decision, you agreed] The development environment is Xcode 27.2 and Swift 6.4. |
| Dependencies | System frameworks only: SwiftUI, AVFoundation, Vision, Core Image, CoreLocation, MapKit, SwiftData, AVFAudio, CoreHaptics. No third-party packages. |
| Foreground operation | During recognition the app must be in the foreground with the screen kept on, and you cannot switch to navigation on the same phone at the same time. On interruptions such as an incoming call it pauses automatically, and resumes automatically when you return. |
| Heat | When the phone overheats, the pipeline lowers its processing frame rate and resolution automatically. It does not crash and does not lose existing records. |
| No system plate detector | Vision in iOS 27 has no plate or vehicle detection capability (verified), so "finding the plate" can only rely on rectangle detection or a self-trained model. |
| Privacy | Camera frames are processed in memory only. No video is recorded and no full frames are stored. Only the small cropped plate images are saved. |
| The only network activity | The built-in map uses Apple MapKit. When you view the map, the system requests map tiles from Apple, so Apple can tell which area you are looking at (plate data is not included). [My decision] Because you explicitly asked for a built-in map, this item stays; apart from it the app sends no network requests. Recognition and recording are fully offline. |

## 4. Comparison of approaches

Three ways of making sure "the text is on a plate" were considered:

| | Method | Advantages | Disadvantages |
|---|---|---|---|
| A | Read text across the whole picture and filter by "does it look like a plate number" | Simplest | It judges "looks like a plate number", not "is on a plate"; road sign numbers and truck numbers will get in |
| **B** | First use the system rectangle detector to find plate-shaped quadrilaterals, read only the text inside each quadrilateral, then apply rule validation and multi-frame voting | System capabilities only, no training needed; the text is confined to a plate-shaped region | At long distance, at steep angles, or with night-time glare the rectangle may not be found, and plates will be missed |
| C | Train a dedicated plate detection model with Create ML and run it on the device | Most accurate; state recognition can be attached to it directly later | Needs a dataset and training; high up-front cost |

**Initial choice: B, with room left in the structure for C.** [Your decision] Your reason for rejecting A was that it is "too unstable, a bit fake, and does not meet the requirement".

**Revised 2026-12-14: switch to C.** M0 measured the single-frame read rate of B at only 32%–45%, below the 60% decision line; "text-first", tried afterwards, had a similar read rate and repeatedly read road sign words as plates. You have agreed to train approach C with the plate annotations from Open Images. See `docs/reports/2026-12-m0-feasibility.md` for details. The implementations of B and text-first stay in the code for comparison.

**Known risk of B** [My judgement]: the system rectangle detector was designed for documents and cards, and its performance on small, distant plates is unverified. So the first milestone of the roadmap (M0) is to measure how B actually performs on real driving video, with an explicit pass line. If B does not reach the pass line, C is moved forward and the rest of the design stays the same.

## 5. Architecture

### 5.1 Modules

One Xcode project plus three local Swift Packages. The first two packages do not depend on UIKit and can be run with `swift test` directly on a Mac, which is the precondition for automated video testing.

| Module | Responsibility | What it does not know |
|---|---|---|
| `RecognitionPipeline` | General real-time recognition pipeline: the protocols for each stage, scheduling, the frame-dropping policy, tracking, the multi-frame voting framework | Knows nothing at all about the concept of a "plate" |
| `PlateKit` | The plate-specific configuration: rectangle detection parameters, text reading, US plate rule validation, voting rules, deduplication | Does not know about the interface or storage |
| `PlateStore` | Storage of trips and plate records (SwiftData), import and export | Does not know how recognition is done |
| App | Interface, camera, location, themes, sound, animation | — |

### 5.2 Pipeline

```
frame source → find regions → track across frames → read content → rule validation → multi-frame voting → output events
```

Each stage is a protocol and can be replaced and tested independently:

| Stage | Protocol | First-version implementation | Later |
|---|---|---|---|
| Frame source | `FrameSource` | `CameraSource` (live camera), `VideoFileSource` (video file, for testing and debugging) | — |
| Find regions | `RegionDetector` | `RectangleRegionDetector` (approach B, `DetectRectanglesRequest`) | `ModelRegionDetector` (approach C, `CoreMLRequest`) |
| Track across frames | `RegionTracker` | Based on `TrackRectangleRequest`; gives each plate a stable track ID | — |
| Read content | `ContentRecognizer` | `PlateTextRecognizer` (perspective-corrects the quadrilateral into a small front-facing image, then reads it with `RecognizeTextRequest`) | Add a state classifier as a side path |
| Rule validation | `Validator` | `USPlateValidator` | Other regions |
| Multi-frame voting | `Aggregator` | `VotingAggregator` | — |

The pipeline emits only three kinds of event, and the interface drives the AR effects from them:
- `tracking(track ID, quadrilateral, progress)`: locking on; updated every frame.
- `confirmed(track ID, quadrilateral, text, confidence, cropped image)`: confirmed; sent only once per track.
- `lost(track ID)`: left the picture.

**Frame-dropping policy**: only the latest frame is processed. If processing cannot keep up, old frames are dropped; frames are never queued. The plate outlines drawn on the picture follow the tracking results at the screen refresh rate; text reading may be slower than tracking.

**Lens** (revised 2026-12-14): M0 measured that a plate must be at least 90 pixels wide to be read. The 1× main camera at 4K can only read out to about 9 metres, so the default is the main camera's 2× (about 18 metres), and Settings can switch to 1× and telephoto. Awaiting your confirmation.

**Image quality** [My decision]: capture at 4K, 30 frames per second. Region finding is done on a downscaled picture (fast); text reading is done on a crop at the original resolution (clear). When the phone is hot, drop to 1080p and lower the processing frame rate.

### 5.3 The rules for deciding "it must be a plate" (the specifics of approach B)

A record must pass all five gates; if any gate fails, it is not recorded:

1. **Shape**: the detected quadrilateral, after correction, has an aspect ratio close to the 2:1 of US plates (perspective error is allowed; the range will be set after the M0 measurements, initial value 1.6–2.4); its area is not below a lower limit (too small cannot be read accurately).
2. **Position**: the text must lie completely inside the quadrilateral.
3. **Main text**: take the largest line of text inside the quadrilateral; its character height must be a substantial share of the plate height (initial value ≥ 30%). This rule excludes the state name and small slogan text on the plate, and also excludes small text in "a road sign that happens to be rectangular".
4. **Format** (revised in M0): 4–8 characters, uppercase letters and digits only; at most two separators between character groups, where a space, a hyphen, or any single symbol that a state emblem was read as all count; separators are removed when recording. Vanity plates of 2–3 characters will be missed.
5. **Multi-frame agreement**: at least N frames on the same track produce a reading (initial value N=5), voting character by character, and the majority share at every position must reach a threshold (initial value 80%). If it does not, keep waiting until the plate leaves the picture; if it still does not, discard it.

**Confidence**: a combination of the degree of voting agreement and the system text recognition confidence, 0–100%.
**What is not done**: no automatic correction such as O/0 or I/1. What is read is what is recorded, and the vote decides.

All the initial values above are gathered in one configuration structure and will be tuned from the M0 measurements.

**Changes after M0**: gate 1, "shape", is now handled by the trained plate detection model (approach C) and no longer depends on the system rectangle detector. The character height ratio in gate 3 is 50%–100% on real plates, and the upper-limit rule has been removed.

### 5.4 Deduplication

Within one trip, plates with exactly the same text have only one record. When one appears again, only the "times seen" and "last seen time" are updated; the first time, first location and small image are not changed, and the confirmation animation is not played again.

## 6. Data

### 6.1 Record contents

**Trip (Session)**: ID, start time, end time, number of plates, recognition method identifier (such as `rectangle-v1`).

**Plate record (PlateSighting)**:
| Field | Notes |
|---|---|
| Text | The plate number with separators removed |
| Small cropped image | The front-facing image of the plate after perspective correction, JPEG, long side about 320 pixels |
| Time of first recognition | |
| First location | Latitude, longitude, horizontal accuracy. This is the location of **your phone** at that moment. It is empty when location is not authorized or there is no signal, and the record is saved as usual |
| Confidence | 0–100% |
| Times seen, last seen time | [My decision] So that after deduplication you can still tell how long this vehicle was followed |

The "recognition method identifier" [My decision] is recorded only on the trip and is not shown prominently in the interface. Its purpose is to allow the results of the two methods to be compared later when switching to approach C.

### 6.2 Saving and deleting
- Data is stored in the app's own sandbox. It does not go into the photo library or anywhere else. [My decision] The database is also marked as excluded from iCloud backup, to guarantee that it "does not leave the phone".
- Trips do not expire automatically; you delete them by hand (one at a time or all). [My decision, you did not object]
- During a trip each record is written to disk as soon as it is confirmed, so confirmed records are not lost if the app is killed or crashes; on the next launch, trips that did not end normally are marked as ended.

### 6.3 Import and export
- Format: a single JSON file with the extension `.platetrail`, containing a format version number, one or more trips and every plate record, with the small images embedded as Base64. [My decision] A single file was chosen because the system has no public zip API, and the small images are very small (a dozen or so KB each).
- Export: a single trip or all trips, through the system share sheet and the Files app.
- Import: choose from the Files app, or in another app tap "Open with PlateTrail" on a `.platetrail` file. Merging is by trip ID; trips that already exist are skipped, not overwritten.
- Import files are treated as untrusted input: the version, fields and size limits are validated; a wrong format gives a clear message and does not crash.

## 7. Interface and interaction

### 7.1 Screens

| Screen | Contents |
|---|---|
| Home (trip list) | A prominent "Start trip" button; below it the past trips (date, duration, number of plates); the import entry; the settings entry |
| Recognition screen | Full-screen camera picture plus the AR overlay; status bar (timer, number of plates, GPS status); recent records strip; "End trip" |
| Trip detail | Map (one point per plate) plus the plate list; tap a list item and the map jumps to where that plate first appeared; export, delete |
| Plate detail | Plate number in large type, small cropped image, first time, first location on the map, confidence, times seen |
| Settings | Theme, appearance, sound, vibration, about |

On first use the app requests camera permission and location permission (while in use) in turn, each with one sentence of explanation. If the camera is refused, recognition is not possible and a link to Settings is given; if location is refused, recognition works as usual but without locations.

### 7.2 Recognition screen layout
- **Landscape (main)**: the camera picture fills the whole screen; a narrow sidebar on the right holds the timer, number of plates, recent records (arranged vertically) and the end button.
- **Portrait**: the camera picture is on top, and a bottom panel holds the same contents (that is, the layout in the earlier mock-up).
- Both landscape directions (left and right) are supported. On rotation the camera picture does not rotate; only the interface elements are rearranged, to avoid the picture jumping.
- The screen stays on. Apart from "End trip" there is nothing that needs to be operated while driving.

### 7.3 AR interaction (three phases)

1. **Locking on**: thin corner marks appear at the four corners, move with the four corners of the plate, and tighten gradually as the vote progresses. No text is shown.
2. **Moment of confirmation** (only once per plate per trip): the corner marks close into a quadrilateral that fits the plate's perspective and flash; the plate number rises from the plate face in large highlighted type, flies along an arc into the recent records strip, and the count goes up by one; at the same time there is one vibration and the sound plays. The whole thing takes about 0.8 seconds.
3. **Recorded**: only a quiet thin frame is left following the plate, with no text and no animation. A plate that appears again within the same trip goes straight into this phase.

The frame is always a quadrilateral drawn through the four corners, and tilts as the plate tilts. When the system "Reduce Motion" setting is on, phase 2 changes to a fade in and out in place, with no flying.

### 7.4 Status messages (on the recognition screen, not interrupting)
- GPS: normal, weak, not authorized.
- Dirty lens (`DetectLensSmudgeRequest`): shows "The lens may be dirty".
- Slowed by heat: shows "The phone is warm; recognition has slowed down".
- Too dark: shows "Low light; plates may be missed".

### 7.5 Themes

Theme = colour scheme × appearance.

- **Appearance**: follow system (default) / always light / always dark. [Your decision]
- **Colour scheme**: each one has a light version and a dark version. [Your decision]

| Colour scheme | Character | Accent colour (dark / light) |
|---|---|---|
| Amber Gauge (default) | Night-time instrument panel, warm | Amber `#FFB000` / dark amber `#9A6200` |
| Signal Cyan | Technical feel, cool | Cyan `#3DF5C6` / dark cyan `#00735C` |
| White Plate | Like a real plate, clean | Bright blue `#6F9BFF` / plate blue `#1F4FD8` |
| Night Red [added by me] | Least glaring at night, protects night vision | Red `#FF5A4D` / dark red `#A3241A` |
| Graphite [added by me] | No colour, most restrained | White `#F2F2F2` / black `#1A1A1A` |

Each colour scheme defines the same set of semantic colours (background, panel, primary text, secondary text, accent, text on accent, AR frame, warning), and the interface refers only to semantic colours. The AR frame must be clearly visible on the camera picture against every kind of road background, so the frame has a thin dark outline. The contrast between all text and its background is no lower than 4.5:1, checked by automated tests. Plate numbers always use a monospaced font. Panels use the iOS 27 system materials.

### 7.6 Sound and vibration
- Sound options: Off / Tick / Ding / Radar / Shutter, default "Tick". [Your decision: settable, several options; the specific four are my decision] The settings screen can preview them.
- The sounds are synthesized by the app at run time. No external audio assets are bundled, which avoids copyright problems. [My decision]
- They play mixed with the sound of other apps (music, navigation on another device) and do not interrupt them.
- They follow the silent switch, with no separate switch: when the phone is silenced there is no sound, and there is sound only when silent mode is off. [Your decision, 2026-12-14] During testing on the device this was briefly changed to sound even when silenced, and was changed back after you confirmed. The explanatory text on the settings screen states this, so that the cause can be found when "sound is on but nothing plays".
- In Settings, tapping any sound previews it immediately, and tapping the one already selected replays it.
- Vibration has its own switch, on by default.

## 8. Testing

### 8.1 Test levels

| Level | What is tested | How it runs |
|---|---|---|
| Unit tests | Rule validation (valid, invalid and boundary formats); character-by-character voting; deduplication; confidence calculation; configuration parsing; import/export round-trip consistency; handling of bad files, oversized files and old-version files; theme contrast | `swift test` on a Mac, takes seconds |
| Synthetic image tests | Draw plates in code (dark characters on a white background, various lengths), paste them onto random backgrounds, add perspective, blur, noise and brightness changes, then mix in distractors: rectangular road signs, billboard text, vehicle body lettering. Verify that the plates are read and that not a single distractor enters the records | `swift test` on a Mac; the assets are generated by code, can be committed to the repository, and are fully reproducible |
| Video regression tests | Real driving video runs through the full pipeline via `VideoFileSource`; the results are compared with manual annotations and an accuracy report is produced | The command-line tool `plate-bench` on a Mac; videos do not go into the repository |
| Storage tests | Data is intact after the app is killed mid-trip; recovery of unfinished trips; list and map performance with a large number of records (10,000) | Simulator |
| Interface tests | Drive the recognition screen with a built-in test video and go through "start → confirm several plates → end → view detail → export → delete → import"; screenshot comparison for five colour schemes × light and dark × landscape and portrait; every path where a permission is refused; Dynamic Type, Reduce Motion | XCUITest, simulator |
| Performance tests | Per-frame processing time, memory, heat and power curves over a continuous 30 minutes, whether the slowdown takes effect | Real device |
| Road test | Verify on real roads according to the checklist: daytime, dusk, night, rain, highway, city, landscape, portrait | Real device, carried out by you (I provide the checklist and the record sheet) |

### 8.2 Metrics and pass lines

The unit is a "plate appearance" (the same plate in one video counts once):
- **Wrong-record rate** = among the records made, the share that are not a plate or whose text was misread.
- **Read rate** = among the plates manually annotated as "clearly readable", the share that were recorded correctly.

| Metric | Pass line | Notes |
|---|---|---|
| Wrong-record rate | ≤ 2% | This is a hard target and corresponds to the anti-goal |
| Distractors entering the records in the synthetic tests | 0 | Hard target |
| Read rate (daytime, clearly readable) | ≥ 60% | The M0 decision line: if it is not reached, approach C is moved forward |
| Read rate (night) | Reported only, no line set | The first version states honestly that it is weaker at night |
| Per-frame end-to-end time | The plate outline following the plate ≤ 33 milliseconds; text reading has no limit but must not block tracking | |

The annotation standard for "clearly readable": a person can read all the characters after pausing the video, without zooming in.

### 8.3 Test videos [Your decision: find them online]

**Sources**: I did one round of searching online and did not find a ready-made dataset confirmed to have "US roads, clear plates, and a permissive licence". The known candidates and their problems:

| Candidate | Situation |
|---|---|
| BDD100K (Berkeley) | 40-second clips from several US cities, large volume; the licence is limited to personal and research use; plate clarity to be confirmed |
| comma.ai dataset | About 7 hours of highway; CC BY-NC-SA licence; fairly low resolution, plates may not be readable |
| CROWD | City driving clips from YouTube, CC BY 4.0; worldwide, the US part has to be filtered out |
| 4K US driving videos on YouTube marked Creative Commons | Best image quality and closest to real use; the licence has to be confirmed one by one |

**Method** [My decision]:
- The first thing in M0 is selection: download candidate clips and pick about 10 clips of 1–3 minutes each, covering daytime highway, daytime city, dusk, night and rain, requiring an original resolution of at least 1080p and plates that have not been blurred out.
- Manually annotate every clearly readable plate in each clip (the time span in which it appears and its text), stored as JSON.
- **Neither the video files nor the annotations of real plates go into the public repository** (they are kept in an ignored local directory). The repository holds only a manifest: the source link, licence and checksum of each video, plus a download script. Other people can download the videos themselves, but they have to do the annotation themselves. The synthetic image tests, in contrast, are fully public and reproducible.
- Videos you record yourself during road tests likewise stay only on your machine, and can be added to the local regression set.

## 9. Roadmap

Every milestone ends with a verifiable output, and the next milestone depends on it.

### M0 · Verify whether approach B is feasible (decision gate)
- Create the repository `AndyUneducated/PlateTrail` (public, MIT), the project skeleton, and empty shells of the three packages.
- Select and annotate the test videos (see 8.3).
- Write a minimal "rectangle detection → text reading" prototype and the `plate-bench` tool, and produce the first report on the videos.
- **Output**: a measurement report (read rate, wrong-record rate, per-frame time), and a decision: continue with B, or move C forward.
- **Test**: `plate-bench` runs through and outputs a report.
- **Decision rule** [My decision]: the M0 prototype has no tracking and no voting, so only "daytime read rate ≥ 60%" is used as the decision line; the wrong-record rate is only reported in M0 and is not a gate. Its hard line (≤ 2%) is assessed only after the pipeline is complete in M1.
- **Annotation** [My decision]: I do the annotation, by the "clearly readable" standard in 8.2; clips I am unsure about are marked "doubtful" and are not counted in the numerator or denominator.
- **Effect of video quality**: online videos are mostly compressed 1080p, while capture on the device is 4K, so online videos may underestimate how B performs. If you can provide a few 4K driving videos recorded from your own mount, the decision will be based on them (awaiting your confirmation, see the end of the document).
- **If B is judged not feasible** [My decision]: stop and report to you, and do not start on C on my own. C needs training data (the source, licence and workload all need your approval), which will be discussed separately at that point.

### M1 · Pipeline and plate recognition (no interface)
- `RecognitionPipeline`: all protocols and scheduling, frame dropping, tracking, voting.
- `PlateKit`: the five-gate decision rules, deduplication, confidence; parameters tuned from the M0 results.
- **Output**: given a video, output the sequence of confirmation events.
- **Test**: unit tests and synthetic image tests all green; video regression reaches the pass lines in 8.2.

### M2 · Live camera and AR effects
- `CameraSource`, the recognition screen (landscape and portrait), the three-phase AR interaction, the confirmation animation, keeping the screen on, recovery from interruptions.
- The debug menu can switch to video file input, to make it easy to see the effect in the simulator.
- **Output**: on a real device, pointing at a plate shows the tracking frame and the confirmation animation (not saved yet).
- **Test**: interface tests driven by a test video check that the three phases appear in order; per-frame time on a real device meets the target.
- Needs your cooperation: debugging on a real device requires signing with your Apple developer account.

### M3 · Trips, location, storage, map
- `PlateStore`, location, the trip life cycle, home, trip detail (map plus list), plate detail, deletion.
- **Output**: go through a complete trip and look back at it.
- **Test**: storage tests (killed midway, recovery, performance with 10,000 records); interface tests go through the main flow; the path where location is refused.

### M4 · Import and export
- The `.platetrail` format, the share sheet, the Files app, "Open with PlateTrail", the merge rules.
- **Test**: round-trip consistency; bad files, oversized files, repeated import, old-version formats.

### M5 · Themes, sound, settings, polish
- Five colour schemes × light and dark, follow system, four sounds plus off, the vibration switch, status messages (dirty lens, heat, light), Reduce Motion, Dynamic Type.
- **Test**: screenshot comparison and contrast checks for all theme combinations; sound behaviour with the silent switch and when mixed with music.

### M6 · Hardening and release 1.0
- **App icon and name** (added 2026-12-14): offer several options for you to choose from; once final, produce the icon at all sizes (including the dark and tinted versions), update the display name, and check how it looks on the Home Screen, in Settings and in the share sheet.
- Heat adaptation, 30 minutes of continuous running, the road test checklist, README (Chinese and English), privacy notes, automated tests on GitHub (if GitHub provides an Xcode 27 runtime environment; otherwise replaced by local scripts).
- **Output**: version 1.0 on GitHub.
- **Test**: performance tests on a real device; you complete the road test checklist; all automated tests pass.

### After that (outside the scope of the first version)
- **M7 · Approach C**: collect data, train a plate detection model with Create ML, implement `ModelRegionDetector`, compare it with B using the same `plate-bench`, then decide whether to replace B. If M0 judges B not feasible, this item moves forward to before M1.
- **M8 · State recognition**: add state recognition as a side path at the read-content stage (read the small state-name text, or a pattern classification model).

## 10. Left to the implementer to decide

- The specific signatures of each stage's protocol, and the details of the concurrency model.
- The final values of all thresholds in 5.3 (decided by the M0 and M1 measurements).
- The specific SwiftData model definitions and indexes.
- Fine tuning of the specific animation curves and durations.
- The specific synthesis parameters of the four sounds.
- How the screenshot comparison tests are implemented (built-in system capabilities, no third-party library).
- Bundle ID (suggested `com.andyuneducated.platetrail`).

## 11. Confirmed (2026-12-14)

1. **Reference device**: iPhone 17 Pro Max. [Your decision]
2. **Real-device steps are carried out by you**: running on a real device from M2 onward, and the M6 performance tests and road test, use your phone and signing with your Apple developer account; I prepare the builds and the checklists. [Your decision]
3. **M0 test videos**: use only online videos for now. [Your decision] The report will note that the image quality of online videos is lower than 4K on the device, so the results may be on the conservative side.

**Status: design approved.**

## 12. Things to be reminded of

- States have different rules on where a phone mount may be placed and on operating a phone while driving. Please install and use it according to local law. The app is designed for zero operation while driving.
- In the first version, recognition at night and in rain will be clearly weaker than in daytime, and this will be shown honestly in the test report.
