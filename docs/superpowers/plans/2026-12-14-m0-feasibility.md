# M0 · Approach B Feasibility Verification Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Use real driving video to measure the read rate, wrong-record rate and per-frame time of "system rectangle detection → text reading" (approach B), produce a report, and decide whether to continue with B or move C forward.

**Architecture:** The repository root is one Swift Package containing three library targets (`RecognitionPipeline`, `PlateKit`, `PlateStore`) and one macOS command-line target (`plate-bench`). M0 implements only the minimal subset of the pipeline: a video frame source, rectangle detection, text reading after perspective correction, and format validation; there is no tracking and no voting. The app project is not created until M2.

**Tech Stack:** Swift 6.4 / Xcode 27.2, Vision (Swift API), AVFoundation, Core Image, Swift Testing. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-14-platetrail-design.md` (One deviation from the design document: the three "local packages" are implemented as three targets in the same package; the boundaries are the same and the configuration is simpler.)

## Global Constraints

- Platforms: `.iOS("27.0")`, `.macOS("27.0")`; `RecognitionPipeline` and `PlateKit` must not import UIKit/SwiftUI.
- Zero third-party Swift dependencies. The command-line tools used to download videos (yt-dlp, ffmpeg) are only development tools on the local machine and do not go into the repository.
- The concept of a "plate" must not appear in `RecognitionPipeline`.
- Video files, annotations of real plates, and any image containing a real plate **do not go into the repository**: they are all kept in `TestData/private/`, which is already in `.gitignore`.
- Repository: `AndyUneducated/PlateTrail`, public, MIT. Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- Initial values of the decision rules (design document 5.3): aspect ratio 1.6–2.4; main text character height ≥ 30% of the plate height; 2–8 uppercase letters and digits, with one space or hyphen allowed in the middle, removed when recording.
- M0 decision line: read rate for daytime "clearly readable" plates ≥ 60%; the wrong-record rate is only reported.

## Review Focus

1. The video carries rotation metadata (shot in portrait, upside down) → frames should be sent for detection in the correct orientation, otherwise the read rate is falsely low. Tested in Task 3.
2. The quadrilateral touches the edge of the picture or is partly outside it → cropping does not crash and returns nil. Tested in Task 2.
3. The plate has both the small state-name text and the main number → only the main number is taken. Tested in Task 2.
4. Small text in a rectangular road sign, a long string of text on a vehicle body → no reading is produced. Tested in Task 2.
5. The annotation file is missing or wrongly formatted → `plate-bench` gives a clear error and exits with a non-zero code, and does not produce a misleading report. Tested in Task 4.

---

### Task 1: Repository and package skeleton

**Files:**
- Create: `Package.swift`, `.gitignore`, `LICENSE`, `README.md`
- Create: `Sources/RecognitionPipeline/Geometry.swift`, `Sources/RecognitionPipeline/Frame.swift`, `Sources/RecognitionPipeline/Stages.swift`
- Create: `Sources/PlateKit/PlateConfig.swift`, `Sources/PlateStore/PlateStore.swift` (placeholder)
- Create: `Sources/plate-bench/main.swift` (placeholder)
- Test: `Tests/RecognitionPipelineTests/GeometryTests.swift`

**Interfaces (Produces):**
```swift
// RecognitionPipeline — normalized coordinates, origin at top left, y pointing down
public struct Quad: Sendable, Equatable, Codable {
    public var topLeft, topRight, bottomRight, bottomLeft: CGPoint
    public var boundingBox: CGRect { get }
    public var aspectRatio: CGFloat { get }          // average width / average height (before correction for the pixel aspect ratio)
    public func aspectRatio(imageSize: CGSize) -> CGFloat
    public func area(imageSize: CGSize) -> CGFloat   // area in pixels
    public func contains(_ other: Quad, tolerance: CGFloat) -> Bool
}
public struct Frame: @unchecked Sendable {
    public let pixelBuffer: CVPixelBuffer
    public let time: TimeInterval
    public var size: CGSize { get }
}
public struct Region: Sendable { public let quad: Quad; public let confidence: Float }
public protocol FrameSource: Sendable { func frames() -> AsyncThrowingStream<Frame, Error> }
public protocol RegionDetector: Sendable { func detect(in frame: Frame) async throws -> [Region] }
public protocol ContentRecognizer<Content>: Sendable {
    associatedtype Content: Sendable
    func recognize(_ region: Region, in frame: Frame) async throws -> Content?
}
// PlateKit
public struct PlateConfig: Sendable, Codable, Equatable {
    public var aspectRatioRange: ClosedRange<Double>   // 1.6...2.4
    public var minimumRegionPixelArea: Double          // 1200
    public var minimumTextHeightRatio: Double          // 0.30
    public var lengthRange: ClosedRange<Int>           // 2...8
    public static let initial: PlateConfig
}
```

- [ ] Step 1: Write `GeometryTests`: for the unit square, `aspectRatio(imageSize: 200x100)==2.0`; `area(imageSize: 100x100)` is 2500 for a 0.5×0.5 quad; `contains` is true when contained and false when out of bounds.
- [ ] Step 2: `swift test` fails (types not defined).
- [ ] Step 3: Implement the types above.
- [ ] Step 4: `swift test` passes.
- [ ] Step 5: `git init`, commit; `gh repo create AndyUneducated/PlateTrail --public --source . --push`.

### Task 2: Synthetic plate images + detection, text reading and validation prototype

**Files:**
- Create: `Sources/PlateKit/USPlateValidator.swift`, `Sources/PlateKit/RectangleRegionDetector.swift`, `Sources/PlateKit/PlateTextRecognizer.swift`, `Sources/PlateKit/PerspectiveCropper.swift`
- Create: `Tests/PlateKitTests/Support/SyntheticScene.swift`
- Test: `Tests/PlateKitTests/USPlateValidatorTests.swift`, `Tests/PlateKitTests/PrototypeTests.swift`

**Interfaces:**
- Consumes: all types from Task 1.
- Produces:
```swift
public enum USPlateValidator {
    /// Returns the uppercase text with separators removed if valid, otherwise nil
    public static func normalize(_ raw: String, config: PlateConfig) -> String?
}
public struct PlateRead: Sendable, Equatable { public let text: String; public let confidence: Float; public let quad: Quad }
public struct RectangleRegionDetector: RegionDetector { public init(config: PlateConfig) }
public struct PlateTextRecognizer: ContentRecognizer { public typealias Content = PlateRead; public init(config: PlateConfig) }
enum PerspectiveCropper { static func crop(_ quad: Quad, from buffer: CVPixelBuffer, outputHeight: Int) -> CGImage? }
// Test support
struct SyntheticScene {
    struct Item { enum Kind { case plate(text: String, stateName: String?), sign(text: String), bodyText(String) }; var kind: Kind; var quad: Quad }
    var size: CGSize; var items: [Item]; var blur: Double; var brightness: Double
    func render() -> CVPixelBuffer
}
```

- [ ] Step 1: `USPlateValidatorTests`: `"7ABC123"→"7ABC123"`, `"abc 1234"→"ABC1234"`, `"ABC-123"→"ABC123"`, `"A"→nil`, `"ABCDEFGHI"→nil`, `"AB C 12"→nil` (two separators), `"7ABC!23"→nil`, `"EXIT 25"`→`"EXIT25"` (the format is valid; it is stopped by the shape gate and the main text gate, and is not the validator's responsibility).
- [ ] Step 2: `PrototypeTests` (parameterized):
  - Front-facing plate `7ABC123` (1920×1080, plate 240 pixels wide) → exactly one `PlateRead`, `text=="7ABC123"`.
  - Plate with the small state-name text `CALIFORNIA` → the reading is the main number.
  - Plate tilted in perspective (25° horizontally) → read.
  - 4:1 rectangular road sign `EXIT 25` → zero readings (shape gate).
  - 2:1 road sign containing three lines of small text → zero readings (main text gate).
  - Borderless vehicle body lettering `SWIFT TRANSPORT 80012` → zero readings.
  - Plate quad half outside the picture → no crash, zero readings.
- [ ] Step 3: `swift test` fails.
- [ ] Step 4: Implement. `RectangleRegionDetector` uses `DetectRectanglesRequest` (aspect ratio, minimum size, at most 16); `PerspectiveCropper` uses `CIPerspectiveCorrection`; `PlateTextRecognizer` runs `RecognizeTextRequest` on the corrected image (accurate, language correction off), takes the line with the largest character height, checks the character height ratio, then passes it through `USPlateValidator`.
- [ ] Step 5: `swift test` passes; commit.

### Task 3: Video frame source

**Files:**
- Create: `Sources/RecognitionPipeline/VideoFileSource.swift`
- Test: `Tests/RecognitionPipelineTests/VideoFileSourceTests.swift`

**Interfaces (Produces):**
```swift
public struct VideoFileSource: FrameSource {
    public init(url: URL, stride: Int = 1)   // take one frame out of every stride frames
    public var nominalFrameRate: Double { get async throws }
}
```
Frames are delivered after being turned upright according to the video's preferredTransform.

- [ ] Step 1: The test uses `AVAssetWriter` to write a 2-second, 30fps, 320×240 video on the spot (a different solid colour for each frame): `stride: 1` gives 60 frames with increasing times; `stride: 10` gives 6 frames; a video written with a 90° rotation transform → the frame size is 240×320; a path that does not exist → throws an error.
- [ ] Step 2: Fails → implement (`AVAssetReader` + `AVAssetReaderTrackOutput`, BGRA) → passes → commit.

### Task 4: plate-bench

**Files:**
- Create: `Sources/BenchCore/GroundTruth.swift`, `Sources/BenchCore/Scoring.swift`, `Sources/BenchCore/Runner.swift` (a new library target `BenchCore`, to make testing easier)
- Modify: `Sources/plate-bench/main.swift`, `Package.swift`
- Test: `Tests/BenchCoreTests/ScoringTests.swift`, `Tests/BenchCoreTests/GroundTruthTests.swift`

**Interfaces (Produces):**
```swift
public struct GroundTruth: Codable {
    public struct Plate: Codable { public var text: String; public var start: Double; public var end: Double; public var readability: Readability }
    public enum Readability: String, Codable { case clear, doubtful, unreadable }
    public var video: String; public var condition: String   // day-highway / day-city / dusk / night / rain
    public var plates: [Plate]
    public static func load(_ url: URL) throws -> GroundTruth
}
public struct FrameRead: Codable, Sendable { public var time: Double; public var text: String; public var confidence: Float }
public struct Score: Codable, Equatable {
    public var clearTotal: Int; public var clearRead: Int          // read rate = clearRead / clearTotal
    public var candidates: Int; public var wrongCandidates: Int    // wrong-record rate = wrong / candidates
    public var readRate: Double { get }; public var misrecordRate: Double { get }
}
public enum Scoring {
    /// candidate = the same text appears ≥ minFrames times within any 1-second window
    public static func score(reads: [FrameRead], truth: GroundTruth, minFrames: Int) -> Score
}
public struct RunResult: Codable { public var reads: [FrameRead]; public var framesProcessed: Int; public var regionsPerFrame: Double; public var msPerFrame: Double }
public enum Runner { public static func run(video: URL, stride: Int, config: PlateConfig) async throws -> RunResult }
```
CLI: `plate-bench run <video> [--truth <json>] [--stride N] [--out <json>]`; `plate-bench summarize <dir-of-out-json>` prints a table grouped by condition.

- [ ] Step 1: `ScoringTests`: a clear plate has one exact match within [10,15] → counted in clearRead; the match happens outside the interval, beyond the ±1 second tolerance → not counted; `doubtful`/`unreadable` do not go into clearTotal, but when their text is read it does not count as wrong; a text not in the annotations that appears 3 times → wrongCandidates+1; one that appears only once → not a candidate.
- [ ] Step 2: `GroundTruthTests`: valid JSON parses; a missing field → throws an error that includes the file name.
- [ ] Step 3: Fails → implement → passes.
- [ ] Step 4: End-to-end test: the synthetic scene from Task 2 is written as a 3-second video, and the reads from `Runner.run` contain `7ABC123`; `plate-bench run` exits with a non-zero code for a truth file that does not exist.
- [ ] Step 5: Commit.

### Task 5: Test videos, annotation, report, decision

**Files:**
- Create: `TestData/manifest.json` (source links, licences, time spans, checksums), `Scripts/fetch-test-videos.sh`
- Create (not in the repository): `TestData/private/videos/*.mp4`, `TestData/private/truth/*.json`, `TestData/private/out/*.json`
- Create: `docs/reports/2026-12-m0-feasibility.md` (contains only summary numbers, no plate text at all)

- [ ] Step 1: Find candidate videos (the sources in design document 8.3) and pick about 10 clips of 1–3 minutes each, ≥1080p, plates not blurred out, covering day-highway / day-city / dusk / night / rain. Record them in the manifest.
- [ ] Step 2: Extract a frame every 0.5 seconds from each clip, manually annotate the clearly readable plates (by the standard in 8.2), and write the truth JSON.
- [ ] Step 3: Run `plate-bench run --stride 3` on each clip, then `summarize`.
- [ ] Step 4: Analyse the causes of failure (rectangle not found / found but not readable / read wrongly), adjust the initial values of `PlateConfig` without overfitting, and rerun.
- [ ] Step 5: Write the report: read rate for each condition, wrong-record rate (reported only), per-frame time, distribution of failure causes, decision (continue with B / stop and report). Commit the report and the manifest.

**Completion criteria:** `swift test` all green; the report is committed; the conclusion comparing the daytime read rate with the 60% decision line is clear.
