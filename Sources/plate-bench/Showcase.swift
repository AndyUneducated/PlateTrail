import CoreGraphics
import CoreVideo
import Foundation
import RecognitionPipeline
import TestSupport

/// A made-up drive at dusk for the README's recording: five lanes of traffic, some forty cars with plates from
/// twenty states, a lorry with lettering on it and an overhead sign. Everything is drawn here, so nothing in it is anyone's plate.
enum Showcase {
    static let size = CGSize(width: 1920, height: 1080)
    /// Where the lanes meet, as fractions of the picture from the top left.
    static let horizon = CGPoint(x: 0.43, y: 0.44)

    struct Vehicle {
        var plate: String, state: String
        var lane: Double                 // -1 left, 0 ours, 1 right
        var paint: (Double, Double, Double)
        var lettering: String? = nil     // a lorry: a tall box with this painted on it
        /// How near it is at time t (0...1 over the clip): 0 at the horizon, 1 about to leave the picture. nil when out of sight.
        var nearness: @Sendable (Double) -> Double?
    }

    /// How far apart the lanes are at the bottom of the picture, as a fraction of its width.
    static let laneSpacing = 0.3

    /// Five lanes of traffic: the car ahead stays, the lanes to the left pull away and the lanes to the right are
    /// overtaken, so new plates keep coming into reading distance from both ends of the road.
    static let vehicles: [Vehicle] = {
        let states = ["CALIFORNIA", "OREGON", "TEXAS", "NEW YORK", "WASHINGTON", "NEVADA", "ARIZONA", "COLORADO", "FLORIDA", "OHIO",
                      "GEORGIA", "UTAH", "MONTANA", "VIRGINIA", "ILLINOIS", "MICHIGAN", "KANSAS", "IDAHO", "MAINE", "VERMONT"]
        let paints: [(Double, Double, Double)] = [(0.72, 0.74, 0.78), (0.55, 0.12, 0.12), (0.12, 0.2, 0.38), (0.16, 0.3, 0.24), (0.8, 0.62, 0.2),
                                                  (0.3, 0.3, 0.33), (0.85, 0.85, 0.82), (0.42, 0.2, 0.42), (0.1, 0.35, 0.45), (0.6, 0.3, 0.12)]
        // Letters and digits that are not mistaken for one another, so the clip shows the app, not its hard cases.
        let letters = Array("ABCDEFGHJKLMNPRSTUVWXYZ"), digits = Array("23456789")
        var seed: UInt64 = 20261215
        func next(_ bound: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(bound))
        }
        func number() -> String {
            let l = { String(letters[next(letters.count)]) }, d = { String(digits[next(digits.count)]) }
            return next(2) == 0 ? l() + l() + l() + d() + d() + d() + d() : d() + l() + l() + l() + d() + d() + d()
        }
        var all = [Vehicle(plate: "7ABC123", state: "CALIFORNIA", lane: 0, paint: paints[0]) { t in 0.62 + 0.07 * sin(t * 5.5) }]
        var count = 1
        // Two lanes each side, their cars abreast in rows well apart: a plate is then either in full view
        // or wholly behind the row in front, never half hidden. (A half-hidden plate reads as a shorter, wrong
        // number; the app does not yet tell, and the clip is not the place to show it.)
        // The left side pulls away from us and the right side is overtaken, so new plates come from both ends.
        for side in [-1.0, 1.0] {
            let speed = side * 3.6
            for slot in -8...8 {
                for lane in [1.0, 2.0] {
                    let start = 0.75 + Double(slot) * 0.66 + (lane - 1) * 0.03 * side
                    // Only the ones that are in sight at some point in the clip.
                    guard (0...20).contains(where: { let n = start + speed * Double($0) / 20; return n > 0.3 && n < 1.2 }) else { continue }
                    let lorry = side < 0 && lane == 2 && slot == 2
                    all.append(Vehicle(plate: number(), state: states[count % states.count], lane: side * lane,
                                       paint: lorry ? (0.15, 0.2, 0.31) : paints[count % paints.count], lettering: lorry ? "NORTHLINE FREIGHT" : nil) { t in
                        let n = start + speed * t
                        return n > 0.26 && n < 1.3 ? n : nil
                    })
                    count += 1
                }
            }
        }
        return all
    }()

    static func frames(seconds: Double, fps: Int = 30) -> [CVPixelBuffer] {
        let count = Int(seconds * Double(fps))
        return (0..<count).map { frame(at: Double($0) / Double(count)) }
    }

    static func frame(at t: Double) -> CVPixelBuffer {
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Drawn with the origin at the top left, like the fractions above.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        sky(ctx)
        road(ctx, t: t)
        var items: [SyntheticScene.Item] = []
        // The overhead sign comes up and passes over. Its lines are too long to be taken for a plate number, so the
        // recording is the same where the verifier cannot run (the simulator).
        if t > 0.36, t < 0.7 {
            let u = (t - 0.36) / 0.34, width = 220 + 900 * u * u
            let centre = CGPoint(x: 0.5 + 0.16 * (0.4 + u), y: horizon.y - 0.13 - 0.5 * u * u)
            gantry(ctx, centre: centre, width: width)
            items.append(.init(kind: .sign(lines: ["RIVERSIDE", "NEXT RIGHT"]), quad: SyntheticScene.frontal(center: centre, pixelWidth: width, aspect: 2.2, in: size)))
        }
        // Far ones first, so near ones cover them.
        let seen = vehicles.compactMap { v in v.nearness(t).map { (v, $0) } }.sorted { $0.1 < $1.1 }
        for (vehicle, nearness) in seen {
            let sway = vehicle.lane == 0 ? 0.012 * sin(t * 11) : 0
            let ground = CGPoint(x: horizon.x + (vehicle.lane * laneSpacing + sway) * nearness, y: horizon.y + 0.5 * nearness)
            let plateWidth = 150 * nearness
            let plateCentre = CGPoint(x: ground.x, y: ground.y - plateWidth * 0.52 / size.height)
            body(ctx, vehicle, ground: ground, plateWidth: plateWidth)
            // Painted with the vehicle, not laid over the finished picture, so a nearer vehicle covers it.
            paint(ctx, .plate(text: vehicle.plate, stateName: vehicle.state), centre: plateCentre, width: plateWidth, aspect: 2)
            if let lettering = vehicle.lettering {
                paint(ctx, .bodyText(lettering), centre: CGPoint(x: ground.x, y: ground.y - plateWidth * 3.0 / size.height), width: plateWidth * 2.8, aspect: 6)
            }
        }
        var scene = SyntheticScene(size: size, items: items)
        scene.backdrop = ctx.makeImage()
        return scene.render()
    }

    // MARK: Drawing. Points are in pixels from the top left.

    private static func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
    private static func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    private static func paint(_ ctx: CGContext, _ kind: SyntheticScene.Item.Kind, centre: CGPoint, width: CGFloat, aspect: CGFloat) {
        let c = point(centre), height = width / aspect
        // The context counts down from the top; pictures are drawn counting up.
        ctx.saveGState()
        ctx.translateBy(x: c.x - width / 2, y: c.y + height / 2)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(SyntheticScene.picture(of: kind), in: CGRect(x: 0, y: 0, width: width, height: height))
        ctx.restoreGState()
    }

    private static func sky(_ ctx: CGContext) {
        let space = CGColorSpaceCreateDeviceRGB()
        let colours = [colour(0.07, 0.09, 0.2), colour(0.29, 0.2, 0.4), colour(0.86, 0.43, 0.3), colour(0.99, 0.74, 0.42)] as CFArray
        let gradient = CGGradient(colorsSpace: space, colors: colours, locations: [0, 0.5, 0.85, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: horizon.y * size.height), options: [.drawsAfterEndLocation])
        // The sun, just down.
        let glow = CGGradient(colorsSpace: space, colors: [colour(1, 0.9, 0.65, 0.9), colour(1, 0.6, 0.3, 0)] as CFArray, locations: [0, 1])!
        let sun = CGPoint(x: 0.63 * size.width, y: horizon.y * size.height)
        ctx.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 420, options: [])
        // Hills against it.
        ctx.setFillColor(colour(0.1, 0.09, 0.16))
        ctx.move(to: CGPoint(x: 0, y: horizon.y * size.height + 2))
        for step in 0...48 {
            let x = Double(step) / 48
            let height = 0.035 + 0.03 * sin(x * 9) + 0.018 * sin(x * 23 + 1) + 0.03 * abs(x - 0.5)
            ctx.addLine(to: CGPoint(x: x * size.width, y: (horizon.y - height) * size.height))
        }
        ctx.addLine(to: CGPoint(x: size.width, y: horizon.y * size.height + 2))
        ctx.fillPath()
    }

    private static func road(_ ctx: CGContext, t: Double) {
        let top = horizon.y * size.height
        ctx.setFillColor(colour(0.13, 0.12, 0.17))
        ctx.fill(CGRect(x: 0, y: top, width: size.width, height: size.height - top))
        // The carriageway, a little lighter, widening towards us.
        func edge(_ lane: Double, _ nearness: Double) -> CGPoint {
            CGPoint(x: (horizon.x + lane * laneSpacing * nearness) * size.width, y: (horizon.y + 0.5 * nearness) * size.height)
        }
        ctx.setFillColor(colour(0.2, 0.2, 0.24))
        ctx.move(to: edge(-2.5, 0)); ctx.addLine(to: edge(2.5, 0)); ctx.addLine(to: edge(2.5, 1.3)); ctx.addLine(to: edge(-2.5, 1.3)); ctx.fillPath()
        // Solid lines at the sides, dashes between the lanes, running towards us.
        for lane in [-2.5, 2.5] {
            ctx.setFillColor(colour(0.9, 0.88, 0.8, 0.85))
            ctx.move(to: edge(lane, 0)); ctx.addLine(to: edge(lane, 1.3))
            ctx.addLine(to: edge(lane * 1.012, 1.3)); ctx.closePath(); ctx.fillPath()
        }
        ctx.setFillColor(colour(0.95, 0.93, 0.85, 0.9))
        for lane in [-1.5, -0.5, 0.5, 1.5] {
            for dash in 0..<14 {
                // Evenly spaced along the road, which is not evenly spaced on the picture.
                let along = (Double(dash) + (t * 40).truncatingRemainder(dividingBy: 1)) / 14
                let near = 0.08 / (1.08 - along), far = 0.08 / (1.08 - max(0, along - 0.03))
                guard near < 1.3 else { continue }
                let a = edge(lane - 0.016, far), b = edge(lane + 0.016, far), c = edge(lane + 0.016, near), d = edge(lane - 0.016, near)
                ctx.move(to: a); ctx.addLine(to: b); ctx.addLine(to: c); ctx.addLine(to: d); ctx.fillPath()
            }
        }
    }

    private static func gantry(_ ctx: CGContext, centre: CGPoint, width: CGFloat) {
        let c = point(centre), height = width / 2.2
        ctx.setFillColor(colour(0.3, 0.31, 0.35))
        // A beam across the road with a post at each end.
        ctx.fill(CGRect(x: c.x - width * 1.6, y: c.y + height * 0.5, width: width * 3.2, height: height * 0.09))
        for side in [-1.6, 1.52] { ctx.fill(CGRect(x: c.x + width * side, y: c.y + height * 0.5, width: width * 0.08, height: size.height)) }
    }

    private static func body(_ ctx: CGContext, _ vehicle: Vehicle, ground: CGPoint, plateWidth w: CGFloat) {
        let g = point(ground)
        let lorry = vehicle.lettering != nil
        let width = w * (lorry ? 3.5 : 3.2), height = w * (lorry ? 4.6 : 2.1)
        let (r, gr, b) = vehicle.paint
        // Its shadow on the road.
        ctx.setFillColor(colour(0, 0, 0, 0.45))
        ctx.fillEllipse(in: CGRect(x: g.x - width * 0.56, y: g.y - w * 0.12, width: width * 1.12, height: w * 0.5))
        // Wheels.
        ctx.setFillColor(colour(0.03, 0.03, 0.04))
        for side in [-1.0, 1.0] {
            ctx.fill(CGRect(x: g.x + side * width * 0.36 - w * 0.3, y: g.y - w * 0.55, width: w * 0.6, height: w * 0.7))
        }
        let shell = CGRect(x: g.x - width / 2, y: g.y - w * 0.3 - height, width: width, height: height)
        ctx.setFillColor(colour(r, gr, b))
        ctx.addPath(CGPath(roundedRect: shell, cornerWidth: w * (lorry ? 0.12 : 0.5), cornerHeight: w * (lorry ? 0.12 : 0.5), transform: nil))
        ctx.fillPath()
        if lorry {
            // Doors and their bars.
            ctx.setStrokeColor(colour(r * 0.7, gr * 0.7, b * 0.7)); ctx.setLineWidth(max(1, w * 0.04))
            ctx.stroke(shell.insetBy(dx: w * 0.18, dy: w * 0.18))
            ctx.move(to: CGPoint(x: g.x, y: shell.minY + w * 0.18)); ctx.addLine(to: CGPoint(x: g.x, y: shell.maxY - w * 0.18)); ctx.strokePath()
        } else {
            // The rear window, and the roof narrowing above it.
            ctx.setFillColor(colour(0.06, 0.08, 0.12))
            let window = CGMutablePath()
            window.move(to: CGPoint(x: g.x - width * 0.3, y: shell.minY + w * 0.22))
            window.addLine(to: CGPoint(x: g.x + width * 0.3, y: shell.minY + w * 0.22))
            window.addLine(to: CGPoint(x: g.x + width * 0.38, y: shell.minY + w * 0.95))
            window.addLine(to: CGPoint(x: g.x - width * 0.38, y: shell.minY + w * 0.95))
            window.closeSubpath()
            ctx.addPath(window); ctx.fillPath()
        }
        // Bumper, darker, under the plate.
        ctx.setFillColor(colour(r * 0.45, gr * 0.45, b * 0.45))
        ctx.fill(CGRect(x: shell.minX, y: shell.maxY - w * 0.42, width: width, height: w * 0.42))
        // Tail lights, lit.
        for side in [-1.0, 1.0] {
            let light = CGRect(x: g.x + side * width * 0.38 - w * 0.36, y: shell.maxY - w * (lorry ? 0.95 : 1.25), width: w * 0.72, height: w * 0.3)
            ctx.setFillColor(colour(1, 0.15, 0.1, 0.35))
            ctx.fillEllipse(in: light.insetBy(dx: -w * 0.25, dy: -w * 0.25))
            ctx.setFillColor(colour(0.95, 0.12, 0.1))
            ctx.addPath(CGPath(roundedRect: light, cornerWidth: w * 0.08, cornerHeight: w * 0.08, transform: nil)); ctx.fillPath()
        }
        // The recess the plate sits in.
        ctx.setFillColor(colour(r * 0.3, gr * 0.3, b * 0.3))
        ctx.fill(CGRect(x: g.x - w * 0.62, y: g.y - w * 0.52 - w * 0.34, width: w * 1.24, height: w * 0.68))
    }
}
