# M0 · 方案 B 可行性验证 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用真实行车视频测出"系统矩形检测 → 读字"（方案 B）的读出率、错记率和单帧耗时，产出报告并决定继续 B 还是把 C 提前。

**Architecture:** 仓库根目录是一个 Swift Package，含三个库 target（`RecognitionPipeline`、`PlateKit`、`PlateStore`）和一个 macOS 命令行 target（`plate-bench`）。M0 只实现管线的最小子集：视频帧来源、矩形检测、透视校正后读字、格式校验；没有跟踪和投票。App 工程在 M2 才创建。

**Tech Stack:** Swift 6.4 / Xcode 27.2，Vision（Swift API）、AVFoundation、Core Image、Swift Testing。无第三方依赖。

**Spec:** `docs/superpowers/specs/2026-12-14-platetrail-design.md`（与设计文档的一处偏差：三个"本地包"实现为同一个包里的三个 target，边界相同，配置更简单。）

## Global Constraints

- 平台：`.iOS("27.0")`、`.macOS("27.0")`；`RecognitionPipeline` 与 `PlateKit` 不得 import UIKit/SwiftUI。
- 零第三方 Swift 依赖。下载视频用的命令行工具（yt-dlp、ffmpeg）只是本机开发工具，不进仓库。
- `RecognitionPipeline` 中不得出现 "plate" 概念。
- 视频文件、真实车牌标注、含真实车牌的任何图片**不进仓库**：统一放 `TestData/private/`，已在 `.gitignore`。
- 仓库：`AndyUneducated/PlateTrail`，公开，MIT。提交信息结尾带 `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`。
- 判定规则初值（设计文档 5.3）：长宽比 1.6–2.4；主文字字高 ≥ 牌高 30%；2–8 位大写字母数字，允许中间一个空格或连字符，记录时去掉。
- M0 决策线：白天"清晰可读"车牌读出率 ≥ 60%；错记率只报告。

## Review Focus

1. 视频带旋转元数据（竖拍、倒置）→ 帧应按正确方向送检，否则读出率虚低。Task 3 测试。
2. 四边形贴着画面边缘或部分出界 → 裁剪不崩溃，返回 nil。Task 2 测试。
3. 牌上同时有州名小字和主号码 → 只取主号码。Task 2 测试。
4. 长方形路牌里的小字、车身上的长串文字 → 不产生读数。Task 2 测试。
5. 标注文件缺失或格式错 → `plate-bench` 给出明确错误并以非零码退出，不产生误导性报告。Task 4 测试。

---

### Task 1: 仓库与包骨架

**Files:**
- Create: `Package.swift`, `.gitignore`, `LICENSE`, `README.md`
- Create: `Sources/RecognitionPipeline/Geometry.swift`, `Sources/RecognitionPipeline/Frame.swift`, `Sources/RecognitionPipeline/Stages.swift`
- Create: `Sources/PlateKit/PlateConfig.swift`, `Sources/PlateStore/PlateStore.swift`（占位）
- Create: `Sources/plate-bench/main.swift`（占位）
- Test: `Tests/RecognitionPipelineTests/GeometryTests.swift`

**Interfaces (Produces):**
```swift
// RecognitionPipeline —— 归一化坐标，原点左上，y 向下
public struct Quad: Sendable, Equatable, Codable {
    public var topLeft, topRight, bottomRight, bottomLeft: CGPoint
    public var boundingBox: CGRect { get }
    public var aspectRatio: CGFloat { get }          // 平均宽 / 平均高（按像素宽高比修正前）
    public func aspectRatio(imageSize: CGSize) -> CGFloat
    public func area(imageSize: CGSize) -> CGFloat   // 像素面积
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

- [ ] Step 1: 写 `GeometryTests`：单位正方形 `aspectRatio(imageSize: 200x100)==2.0`；`area(imageSize: 100x100)` 对 0.5×0.5 的 quad 为 2500；`contains` 内含为真、越界为假。
- [ ] Step 2: `swift test` 失败（类型未定义）。
- [ ] Step 3: 实现上述类型。
- [ ] Step 4: `swift test` 通过。
- [ ] Step 5: `git init`，提交；`gh repo create AndyUneducated/PlateTrail --public --source . --push`。

### Task 2: 合成车牌图像 + 检测、读字、校验原型

**Files:**
- Create: `Sources/PlateKit/USPlateValidator.swift`, `Sources/PlateKit/RectangleRegionDetector.swift`, `Sources/PlateKit/PlateTextRecognizer.swift`, `Sources/PlateKit/PerspectiveCropper.swift`
- Create: `Tests/PlateKitTests/Support/SyntheticScene.swift`
- Test: `Tests/PlateKitTests/USPlateValidatorTests.swift`, `Tests/PlateKitTests/PrototypeTests.swift`

**Interfaces:**
- Consumes: Task 1 全部类型。
- Produces:
```swift
public enum USPlateValidator {
    /// 合法则返回去掉分隔符的大写文本，否则 nil
    public static func normalize(_ raw: String, config: PlateConfig) -> String?
}
public struct PlateRead: Sendable, Equatable { public let text: String; public let confidence: Float; public let quad: Quad }
public struct RectangleRegionDetector: RegionDetector { public init(config: PlateConfig) }
public struct PlateTextRecognizer: ContentRecognizer { public typealias Content = PlateRead; public init(config: PlateConfig) }
enum PerspectiveCropper { static func crop(_ quad: Quad, from buffer: CVPixelBuffer, outputHeight: Int) -> CGImage? }
// 测试支撑
struct SyntheticScene {
    struct Item { enum Kind { case plate(text: String, stateName: String?), sign(text: String), bodyText(String) }; var kind: Kind; var quad: Quad }
    var size: CGSize; var items: [Item]; var blur: Double; var brightness: Double
    func render() -> CVPixelBuffer
}
```

- [ ] Step 1: `USPlateValidatorTests`：`"7ABC123"→"7ABC123"`，`"abc 1234"→"ABC1234"`，`"ABC-123"→"ABC123"`，`"A"→nil`，`"ABCDEFGHI"→nil`，`"AB C 12"→nil`（两个分隔符），`"7ABC!23"→nil`，`"EXIT 25"`→`"EXIT25"`（格式合法，由形状关和主文字关拦截，校验器不负责）。
- [ ] Step 2: `PrototypeTests`（参数化）：
  - 正面车牌 `7ABC123`（1920×1080，牌宽 240 像素）→ 恰好一个 `PlateRead`，`text=="7ABC123"`。
  - 带州名 `CALIFORNIA` 小字的牌 → 读数为主号码。
  - 透视倾斜（水平 25°）的牌 → 读出。
  - 4:1 的长方形路牌 `EXIT 25` → 零读数（形状关）。
  - 2:1 的路牌，内含三行小字 → 零读数（主文字关）。
  - 无边框车身文字 `SWIFT TRANSPORT 80012` → 零读数。
  - 牌的 quad 一半在画面外 → 不崩溃，零读数。
- [ ] Step 3: `swift test` 失败。
- [ ] Step 4: 实现。`RectangleRegionDetector` 用 `DetectRectanglesRequest`（长宽比、最小尺寸、最多 16 个）；`PerspectiveCropper` 用 `CIPerspectiveCorrection`；`PlateTextRecognizer` 对校正图跑 `RecognizeTextRequest`（accurate，关闭语言纠正），取字高最大的一行，检查字高比，再过 `USPlateValidator`。
- [ ] Step 5: `swift test` 通过；提交。

### Task 3: 视频帧来源

**Files:**
- Create: `Sources/RecognitionPipeline/VideoFileSource.swift`
- Test: `Tests/RecognitionPipelineTests/VideoFileSourceTests.swift`

**Interfaces (Produces):**
```swift
public struct VideoFileSource: FrameSource {
    public init(url: URL, stride: Int = 1)   // 每 stride 帧取一帧
    public var nominalFrameRate: Double { get async throws }
}
```
帧按视频的 preferredTransform 转正后给出。

- [ ] Step 1: 测试用 `AVAssetWriter` 现场写一段 2 秒 30fps 的 320×240 视频（每帧纯色不同）：`stride: 1` 得 60 帧且时间递增；`stride: 10` 得 6 帧；写入时带 90° 旋转变换的视频 → 帧尺寸为 240×320；不存在的路径 → 抛错。
- [ ] Step 2: 失败 → 实现（`AVAssetReader` + `AVAssetReaderTrackOutput`，BGRA）→ 通过 → 提交。

### Task 4: plate-bench

**Files:**
- Create: `Sources/BenchCore/GroundTruth.swift`, `Sources/BenchCore/Scoring.swift`, `Sources/BenchCore/Runner.swift`（新库 target `BenchCore`，便于测试）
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
    public var clearTotal: Int; public var clearRead: Int          // 读出率 = clearRead / clearTotal
    public var candidates: Int; public var wrongCandidates: Int    // 错记率 = wrong / candidates
    public var readRate: Double { get }; public var misrecordRate: Double { get }
}
public enum Scoring {
    /// candidate = 同一文本在任意 1 秒窗口内出现 ≥ minFrames 次
    public static func score(reads: [FrameRead], truth: GroundTruth, minFrames: Int) -> Score
}
public struct RunResult: Codable { public var reads: [FrameRead]; public var framesProcessed: Int; public var regionsPerFrame: Double; public var msPerFrame: Double }
public enum Runner { public static func run(video: URL, stride: Int, config: PlateConfig) async throws -> RunResult }
```
CLI：`plate-bench run <video> [--truth <json>] [--stride N] [--out <json>]`；`plate-bench summarize <dir-of-out-json>` 打印按 condition 分组的表。

- [ ] Step 1: `ScoringTests`：clear 牌在 [10,15] 内有一次完全匹配 → 计入 clearRead；匹配发生在区间外 ±1 秒容差之外 → 不计；`doubtful`/`unreadable` 不进 clearTotal，但其文本被读到时不算 wrong；出现 3 次的不在标注中的文本 → wrongCandidates+1；只出现 1 次 → 不是 candidate。
- [ ] Step 2: `GroundTruthTests`：合法 JSON 解析；缺字段 → 抛出带文件名的错误。
- [ ] Step 3: 失败 → 实现 → 通过。
- [ ] Step 4: 端到端测试：Task 2 的合成场景写成 3 秒视频，`Runner.run` 的 reads 中含 `7ABC123`；`plate-bench run` 对不存在的 truth 文件以非零码退出。
- [ ] Step 5: 提交。

### Task 5: 测试视频、标注、报告、决策

**Files:**
- Create: `TestData/manifest.json`（来源链接、许可、时间段、校验和）、`Scripts/fetch-test-videos.sh`
- Create（不进仓库）: `TestData/private/videos/*.mp4`, `TestData/private/truth/*.json`, `TestData/private/out/*.json`
- Create: `docs/reports/2026-12-m0-feasibility.md`（只含汇总数字，不含任何车牌文本）

- [ ] Step 1: 找候选视频（设计文档 8.3 的来源），筛出约 10 段、每段 1–3 分钟，≥1080p、车牌未打码，覆盖 day-highway / day-city / dusk / night / rain。记入 manifest。
- [ ] Step 2: 每段每 0.5 秒抽帧，人工标注清晰可读的车牌（按 8.2 标准），写 truth JSON。
- [ ] Step 3: 对每段跑 `plate-bench run --stride 3`，再 `summarize`。
- [ ] Step 4: 分析失败原因（矩形没找到 / 找到但读不出 / 读错），在不过拟合的前提下调 `PlateConfig` 初值，重跑。
- [ ] Step 5: 写报告：各条件读出率、错记率（仅报告）、单帧耗时、失败原因分布、决定（继续 B / 停下汇报）。提交报告与 manifest。

**完成标准：** `swift test` 全绿；报告提交；白天读出率与 60% 决策线的比较结论明确。
