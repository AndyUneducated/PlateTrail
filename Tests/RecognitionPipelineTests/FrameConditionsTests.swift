import Testing
import TestSupport
@testable import RecognitionPipeline

@Suite struct FrameConditionsTests {
    @Test func aBlackFrameIsDark() async {
        let conditions = await FrameConditions.measure(Frame(pixelBuffer: VideoWriter.solid(width: 320, height: 180, gray: 8), time: 0))
        #expect(conditions.brightness < 0.06)
        #expect(conditions.isDark)
    }

    @Test func aDaylightFrameIsNotDark() async {
        let conditions = await FrameConditions.measure(Frame(pixelBuffer: SyntheticScene(items: []).render(), time: 0))
        #expect(conditions.brightness > 0.2 && conditions.brightness < 0.8)
        #expect(!conditions.isDark)
    }

    @Test func brightnessFollowsThePicture() async {
        let dim = await FrameConditions.measure(Frame(pixelBuffer: VideoWriter.solid(width: 64, height: 64, gray: 60), time: 0))
        let bright = await FrameConditions.measure(Frame(pixelBuffer: VideoWriter.solid(width: 64, height: 64, gray: 200), time: 0))
        #expect(abs(dim.brightness - 60.0 / 255) < 0.03)
        #expect(abs(bright.brightness - 200.0 / 255) < 0.03)
    }

    @Test func thresholdsDecideTheWarnings() {
        #expect(FrameConditions(brightness: 0.5, smudge: 0.9).isSmudged)
        #expect(!FrameConditions(brightness: 0.5, smudge: 0.2).isSmudged)
        #expect(FrameConditions(brightness: 0.05, smudge: 0).isDark)
    }
}
