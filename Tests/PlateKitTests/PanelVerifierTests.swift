import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct PanelVerifierTests {
    let size = CGSize(width: 1920, height: 1080)

    /// Where SyntheticScene draws the number inside a plate quad: x 20...580 of 600, y 90...260 of 300 from the top.
    func numberBox(in plate: CGRect) -> CGRect {
        CGRect(x: plate.minX + plate.width * 0.06, y: plate.minY + plate.height * 0.33, width: plate.width * 0.88, height: plate.height * 0.50)
    }

    @Test func findsThePlateAroundItsNumber() throws {
        let plate = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 240).boundingBox
        let buffer = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: "CALIFORNIA"), quad: Quad(rect: plate))]).render()
        let panel = try #require(PanelVerifier().panel(around: numberBox(in: plate), in: buffer))
        #expect(abs(panel.minX - plate.minX) * size.width < 6)
        #expect(abs(panel.maxX - plate.maxX) * size.width < 6)
        #expect(abs(panel.minY - plate.minY) * size.height < 6)
        #expect(abs(panel.maxY - plate.maxY) * size.height < 6)
    }

    @Test func textOnAnEndlessSurfaceHasNoPanel() {
        let quad = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 400, aspect: 6)
        let buffer = SyntheticScene(items: [.init(kind: .bodyText("AB12345"), quad: quad)]).render()
        let outcome = PanelVerifier().examine(quad.boundingBox.insetBy(dx: 0.01, dy: 0.005), in: buffer)
        if case .panel = outcome { Issue.record("text on a vehicle body was given a panel: \(outcome)") }
    }

    @Test func lowContrastTextIsRejected() {
        let buffer = SyntheticScene(items: []).render()
        let outcome = PanelVerifier().examine(CGRect(x: 0.4, y: 0.7, width: 0.1, height: 0.03), in: buffer)
        if case .lowContrast = outcome {} else { Issue.record("expected low contrast, got \(outcome)") }
    }
}
