import CoreGraphics
import Foundation
import RecognitionPipeline

/// What is done with a plate on each frame while its number is not settled, and once it is. The app and the test bench
/// both call this, so that what the bench measures is what the app does. (Each had its own copy until 2026-12-25.)
public struct PlateFollowing: Sendable {
    public var rules: PictureRules
    public var config: PlateConfig
    public var reader: PlateNumberReader?
    public var verifier: PlateVerifier?
    /// Off only when the bench measures what the check of picture against number is worth.
    public var checksIdentity = true

    /// The height pictures and re-readings are cut out at.
    static let cropHeight = 160

    public init(rules: PictureRules = .standard, config: PlateConfig, reader: PlateNumberReader?, verifier: PlateVerifier?) {
        self.rules = rules
        self.config = config
        self.reader = reader
        self.verifier = verifier
    }

    /// One frame of a plate whose number is not settled. Its best pictures are kept, and each kept picture is read once.
    /// A region counts as a plate when the verifier says so and the plate reader makes out plate-like text on one of its
    /// pictures: the verifier alone lets guardrails and signs through (`PictureRules.minimumTextLength`).
    ///
    /// A picture read surely as another plate than the earlier ones means the region has slid onto a neighbour
    /// (`PictureIdentity`). What is returned then is the start of that neighbour's own pictures; the caller finishes
    /// `shots` as if the plate had left, and starts the track over. Between kept pictures the plate is read again every
    /// `PictureIdentity.lookInterval`, since a neighbour of the same size is never kept as a picture.
    ///
    /// - Parameters:
    ///   - thrifty: the phone is hot: pictures are kept, and no model is run on them.
    ///   - listed: the plate is in the list already, so nobody needs to ask whether it is a plate.
    public func see(_ quad: Quad, in frame: Frame, shots: inout PlateSnapshots, thrifty: Bool = false, listed: Bool = false) async -> PlateSnapshots? {
        _ = shots.see(quad, in: frame, rules: rules, config: config)
        guard !thrifty else { return nil }
        var fresh: PlateSnapshots?
        if let reader {
            if let picture = shots.pictureForTextCheck(rules) {
                let reading = (try? await reader.read(picture)) ?? nil
                if shots.noteText(reading, at: frame.time, rules: rules, config: config), checksIdentity {
                    fresh = shots.splitOffNewest(at: frame.time, rules: rules)
                }
            } else if checksIdentity, shots.lookDue(at: frame.time), let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: Self.cropHeight) {
                let reading = (try? await reader.read(crop)) ?? nil
                if shots.noteLook(reading, at: frame.time, config: config) {
                    fresh = PlateSnapshots.starting(at: frame.time, identity: reading.flatMap { USPlateValidator.normalize($0.text, config: config) } ?? "")
                }
            }
        }
        // After a split the question is asked of the new plate, which is the one in view.
        if fresh != nil { await askVerifier(quad, in: frame, shots: &fresh!) } else if !listed { await askVerifier(quad, in: frame, shots: &shots) }
        return fresh
    }

    private func askVerifier(_ quad: Quad, in frame: Frame, shots: inout PlateSnapshots) async {
        guard let verifier, shots.shouldAsk(rules), let look = PlateVerifier.cutOut(quad, from: frame.pixelBuffer),
              let confidence = try? await verifier.plateConfidence(look) else { return }
        shots.noteVerifier(confidence, at: frame.time, rules: rules, textNeeded: reader != nil)
    }

    /// Which picture stands for a plate that already flew into the list as a picture, now that its number is known.
    public enum ListedPicture: Sendable, Equatable {
        /// It reads as the number.
        case stays
        /// It cannot be shown to be this plate: the view the number was read from takes its place.
        case givesWay
        /// It is surely another plate, which the region left behind: it stays an entry of its own.
        case isAnotherPlate
    }

    public func listedPicture(of shots: PlateSnapshots, for number: String) -> ListedPicture {
        guard checksIdentity else { return .stays }
        if shots.agreement(with: number) == .differs { return .isAnotherPlate }
        return shots.listedAgreement(with: number) == .agrees ? .stays : .givesWay
    }

    /// Reads a settled plate's region again when that is due. Returns what it reads now if that is surely another plate:
    /// on a wall of plates, or across a cut in a video, a region can slide onto a neighbour, which would otherwise go on
    /// being shown and counted as the plate before. `lastLook` is kept by the caller, one per plate.
    public func slid(_ quad: Quad, in frame: Frame, from number: String, lastLook: inout TimeInterval?) async -> String? {
        guard checksIdentity, let reader, frame.time - (lastLook ?? -.infinity) >= PictureIdentity.lookInterval else { return nil }
        lastLook = frame.time
        guard let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: Self.cropHeight),
              let reading = (try? await reader.read(crop)) ?? nil, PictureIdentity.slid(reading, from: number, config: config) else { return nil }
        lastLook = nil
        return reading.text
    }
}
