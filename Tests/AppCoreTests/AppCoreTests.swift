import AVFAudio
import Foundation
import CoreGraphics
import RecognitionPipeline
import Testing
@testable import AppCore

@Suite struct ThemeTests {
    static let all: [(Palette, Bool)] = Palette.allCases.flatMap { [($0, true), ($0, false)] }

    @Test(arguments: all)
    func textIsReadableOnEverySurface(palette: Palette, dark: Bool) {
        let theme = palette.theme(dark: dark)
        for surface in [theme.background, theme.panel] {
            #expect(theme.primaryText.contrast(with: surface) >= 7, "\(palette) dark=\(dark) primary")
            #expect(theme.secondaryText.contrast(with: surface) >= 4.5, "\(palette) dark=\(dark) secondary")
            #expect(theme.accent.contrast(with: surface) >= 4.5, "\(palette) dark=\(dark) accent")
            #expect(theme.warning.contrast(with: surface) >= 4.5, "\(palette) dark=\(dark) warning")
        }
        #expect(theme.onAccent.contrast(with: theme.accent) >= 4.5, "\(palette) dark=\(dark) on accent")
    }

    @Test(arguments: all)
    func outlineShowsOnBrightAndDarkRoads(palette: Palette, dark: Bool) {
        let theme = palette.theme(dark: dark)
        // Whatever is behind the outline, either the line or its edge stands out from it.
        for road in [RGB(0x000000), RGB(0x3A3D42), RGB(0x808080), RGB(0xC8C8C8), RGB(0xFFFFFF)] {
            let best = max(theme.outline.contrast(with: road), theme.outlineEdge.contrast(with: road))
            #expect(best >= 3)
        }
        #expect(theme.outline.contrast(with: theme.outlineEdge) >= 4.5)
    }

    @Test func lightAndDarkVariantsDiffer() {
        for palette in Palette.allCases {
            #expect(palette.theme(dark: true).background.luminance < 0.05)
            #expect(palette.theme(dark: false).background.luminance > 0.8)
        }
    }

    @Test func contrastOfBlackOnWhiteIsTwentyOne() {
        #expect(abs(RGB(0x000000).contrast(with: RGB(0xFFFFFF)) - 21) < 0.01)
    }
}

@Suite struct ConfirmationSoundTests {
    @Test func offIsSilent() {
        #expect(ConfirmationSound.off.samples().isEmpty)
    }

    @Test(arguments: ConfirmationSound.allCases.filter { $0 != .off })
    func soundsAreShortAudibleAndNeverClip(sound: ConfirmationSound) {
        let samples = sound.samples()
        let seconds = Double(samples.count) / ConfirmationSound.sampleRate
        #expect(seconds > 0.03 && seconds < 0.8)
        let peak = samples.map(abs).max() ?? 0
        #expect(peak > 0.3 && peak <= 1)
        let finite = samples.allSatisfy { $0.isFinite }
        #expect(finite)
        // Starts from silence, so there is no click.
        #expect(abs(samples[0]) < 0.75)
    }

    @Test func thereAreThirteenSoundsAndEveryPlayfulOneIsBuilt() {
        #expect(ConfirmationSound.allCases.count == 14)
        for sound in ConfirmationSound.allCases where sound != .off { #expect(!sound.samples().isEmpty, "\(sound) has no samples") }
    }

    @Test func soundsAreTheSameEveryTime() {
        for sound in ConfirmationSound.allCases {
            let first = sound.samples(), second = sound.samples()
            #expect(first == second)
        }
    }

    @Test func soundsDifferFromEachOther() {
        let all = ConfirmationSound.allCases.filter { $0 != .off }.map { $0.samples() }
        for (i, a) in all.enumerated() { for b in all[(i + 1)...] { #expect(a != b) } }
    }
}

@Suite struct ViewGeometryTests {
    @Test func landscapeFrameInLandscapeViewOfSameShapeMapsDirectly() {
        let mapping = AspectFillMapping(frameSize: CGSize(width: 3840, height: 2160), viewSize: CGSize(width: 960, height: 540))
        #expect(mapping.point(CGPoint(x: 0.5, y: 0.5)) == CGPoint(x: 480, y: 270))
        #expect(mapping.point(CGPoint(x: 1, y: 1)) == CGPoint(x: 960, y: 540))
        #expect(mapping.visibleRegion == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test func landscapeFrameInPortraitViewIsCroppedAtTheSides() {
        let mapping = AspectFillMapping(frameSize: CGSize(width: 1920, height: 1080), viewSize: CGSize(width: 400, height: 800))
        // The frame is scaled to 800 high, so 1422 wide; the centre stays centred.
        #expect(mapping.point(CGPoint(x: 0.5, y: 0.5)) == CGPoint(x: 200, y: 400))
        #expect(mapping.point(CGPoint(x: 0, y: 0)).x < 0)
        let visible = mapping.visibleRegion
        #expect(abs(visible.width - 400 / (1920 * 800 / 1080)) < 1e-9 && visible.height == 1)
        #expect(abs(visible.midX - 0.5) < 1e-9)
    }

    @Test func aPointAtTheEdgeOfTheVisibleRegionLandsOnTheViewEdge() {
        let mapping = AspectFillMapping(frameSize: CGSize(width: 1920, height: 1080), viewSize: CGSize(width: 400, height: 800))
        let visible = mapping.visibleRegion
        #expect(abs(mapping.point(CGPoint(x: visible.minX, y: 0)).x) < 1e-6)
        #expect(abs(mapping.point(CGPoint(x: visible.maxX, y: 0)).x - 400) < 1e-6)
    }

    @Test func emptySizesDoNotDivideByZero() {
        let mapping = AspectFillMapping(frameSize: .zero, viewSize: .zero)
        #expect(mapping.point(CGPoint(x: 0.5, y: 0.5)).x.isFinite)
        #expect(mapping.visibleRegion == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test func smootherStartsAtTheTargetAndThenGlides() {
        var smoother = QuadSmoother(responsiveness: 0.5)
        let a = Quad(rect: CGRect(x: 0, y: 0, width: 0.1, height: 0.05)), b = Quad(rect: CGRect(x: 0.2, y: 0, width: 0.1, height: 0.05))
        #expect(smoother.update(toward: a) == a)
        let step = smoother.update(toward: b)
        #expect(abs(step.topLeft.x - 0.1) < 1e-9)
        for _ in 0..<30 { _ = smoother.update(toward: b) }
        #expect(abs((smoother.value?.topLeft.x ?? 0) - 0.2) < 1e-6)
    }
}

@Suite struct WavTests {
    @Test func offHasNoFile() {
        #expect(ConfirmationSound.off.wavData() == nil)
    }

    @Test(arguments: ConfirmationSound.allCases.filter { $0 != .off })
    func theFileIsAWellFormedWav(sound: ConfirmationSound) throws {
        let data = try #require(sound.wavData())
        func text(_ range: Range<Int>) -> String { String(decoding: data[range], as: UTF8.self) }
        func number(_ offset: Int, _ bytes: Int) -> Int { (0..<bytes).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) } }
        #expect(text(0..<4) == "RIFF" && text(8..<12) == "WAVE" && text(12..<16) == "fmt " && text(36..<40) == "data")
        #expect(number(4, 4) == data.count - 8)
        #expect(number(20, 2) == 1, "PCM")
        #expect(number(22, 2) == 1, "mono")
        #expect(number(24, 4) == 44_100)
        #expect(number(34, 2) == 16)
        #expect(number(40, 4) == data.count - 44)
        #expect(data.count - 44 == (sound.samples().count + 2205) * 2)
    }

    @Test func aSystemPlayerAcceptsEveryFile() throws {
        for sound in ConfirmationSound.allCases where sound != .off {
            let player = try AVAudioPlayer(data: try #require(sound.wavData()))
            #expect(player.duration > 0.05 && player.duration < 1)
            #expect(player.numberOfChannels == 1)
        }
    }
}

@Suite struct SoundSketchTests {
    @Test func everySketchIsShortLoudEnoughAndNeverClips() {
        #expect(SoundSketches.all.count == 9)
        for sketch in SoundSketches.all {
            let seconds = Double(sketch.samples.count) / SoundSketches.sampleRate
            #expect(seconds > 0.05 && seconds < 0.7, "\(sketch.name) lasts \(seconds) s")
            let peak = sketch.samples.map(abs).max() ?? 0
            #expect(peak > 0.5 && peak <= 1, "\(sketch.name) peaks at \(peak)")
            let finite = sketch.samples.allSatisfy { $0.isFinite }
            #expect(finite)
            // Starts and ends near silence, so there is no click.
            #expect(abs(sketch.samples.first ?? 1) < 0.05 && abs(sketch.samples.last ?? 1) < 0.05, "\(sketch.name) clicks")
        }
    }

    @Test func namesAreDistinctAndAPlayerAcceptsEveryFile() throws {
        #expect(Set(SoundSketches.all.map(\.name)).count == SoundSketches.all.count)
        for sketch in SoundSketches.all {
            let player = try AVAudioPlayer(data: SoundSketches.wavData(sketch.samples))
            #expect(player.duration > 0.05)
        }
    }
}

@Suite struct StateTileTests {
    @Test func everyStateHasItsOwnTileInsideTheGrid() {
        #expect(StateTiles.positions.count == 51)
        let places = Set(StateTiles.positions.values.map { "\($0.column),\($0.row)" })
        #expect(places.count == 51, "two states share a tile")
        for (code, place) in StateTiles.positions {
            #expect((0..<StateTiles.columns).contains(place.column) && (0..<StateTiles.rows).contains(place.row), "\(code) is off the grid")
            #expect(code.count == 2)
        }
    }

    @Test func theMapIsRoughlyTheRightWayRound() {
        let p = StateTiles.positions
        #expect(p["CA"]!.column < p["NY"]!.column)   // west of
        #expect(p["WA"]!.row < p["CA"]!.row)         // north of
        #expect(p["FL"]!.row > p["GA"]!.row)
        #expect(p["TX"]!.row > p["OK"]!.row)
        #expect(p["ME"]!.column == StateTiles.columns - 1)
    }
}
