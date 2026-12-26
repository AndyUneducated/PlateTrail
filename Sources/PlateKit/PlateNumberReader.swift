import CoreGraphics
import RecognitionPipeline
import CoreML
import CoreVideo
import Foundation

/// A reader trained on nothing but licence plates: a tight crop in, the number out, with a probability for each character.
///
/// The model is `cct-s-v2-global` from fast-plate-ocr by ankandrew (MIT), converted to Core ML; see
/// `Training/third-party`. It is right far more often than general text recognition on a small or soft plate, and it
/// offers a number for a plate nobody could read, so it is not trusted alone: the app counts a frame when this reader
/// and the system's read the same number. The two make different mistakes.
public struct PlateNumberReader: Sendable {
    /// A model file that is not what the code around it was written for.
    public struct ModelMismatch: Error, CustomStringConvertible {
        public let what: String
        public var description: String { "Not the model expected: " + what }
    }

    /// The characters a slot can hold; the last is padding.
    public static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_")
    public static let slots = 10
    static let inputWidth = 128, inputHeight = 64

    private final class Box: @unchecked Sendable {
        let model: MLModel
        init(_ model: MLModel) { self.model = model }
    }
    private let box: Box

    public init(modelURL: URL, computeUnits: MLComputeUnits = .all) async throws {
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .resolved(computeUnits)
        let model = try MLModel(contentsOf: compiled, configuration: configuration)
        try Self.check(model.modelDescription)
        box = Box(model)
    }

    /// A model of another shape would load, run, and read nothing for a whole trip; this says so at once instead.
    static func check(_ description: MLModelDescription) throws {
        guard let input = description.inputDescriptionsByName["image"]?.imageConstraint,
              input.pixelsWide == inputWidth, input.pixelsHigh == inputHeight else {
            throw ModelMismatch(what: "the plate reader takes an input \"image\" of \(inputWidth) by \(inputHeight)")
        }
        guard let output = description.outputDescriptionsByName["plate"], output.type == .multiArray else {
            throw ModelMismatch(what: "the plate reader gives an output \"plate\"")
        }
        // Converted models do not always declare their output's shape; one that is declared has to fit.
        let shape = output.multiArrayConstraint?.shape.map(\.intValue) ?? []
        guard shape.isEmpty || shape.reduce(1, *) == slots * alphabet.count else {
            throw ModelMismatch(what: "the plate reader's output holds \(slots) slots of \(alphabet.count) characters, not \(shape)")
        }
    }

    /// The number on a flattened plate and the probability of its least certain character. Nil when no slot holds a character.
    ///
    /// Asynchronous on purpose: when the reader leads, every plate in view is read in every frame, several at once,
    /// and this form does not hold one of the few threads Swift's tasks share. (It was not what froze the phone in
    /// December 2026; that was the verifier. See `Turnstile`.)
    public func read(_ crop: CGImage) async throws -> (text: String, confidence: Float)? {
        let reading = StallRecorder.enter("plate reader")
        defer { StallRecorder.leave("plate reader", reading) }
        guard let pixels = Self.pixelBuffer(from: crop) else { return nil }
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixels)])
        let output = try await box.model.prediction(from: input, options: MLPredictionOptions())
        guard let plate = output.featureValue(for: "plate")?.multiArrayValue, plate.count == Self.slots * Self.alphabet.count else {
            throw ModelMismatch(what: "the plate reader's output holds \(Self.slots) slots of \(Self.alphabet.count) characters")
        }
        var rows: [[Float]] = []
        for slot in 0..<Self.slots {
            rows.append((0..<Self.alphabet.count).map { plate[slot * Self.alphabet.count + $0].floatValue })
        }
        PlateTrace.box?.slots = rows
        return Self.decode(rows)
    }

    /// The most probable character of each slot, padding dropped; the confidence is the least of those probabilities.
    static func decode(_ slots: [[Float]]) -> (text: String, confidence: Float)? {
        var text = "", confidence: Float = 1
        for probabilities in slots {
            guard let best = probabilities.indices.max(by: { probabilities[$0] < probabilities[$1] }), best < alphabet.count else { continue }
            if alphabet[best] == "_" { continue }
            text.append(alphabet[best])
            confidence = min(confidence, probabilities[best])
        }
        return text.isEmpty ? nil : (text, confidence)
    }

    /// The crop stretched to the model's 128 by 64, as it was trained: plates are not kept in proportion.
    static func pixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        guard CVPixelBufferCreate(kCFAllocatorDefault, inputWidth, inputHeight, kCVPixelFormatType_32BGRA, attributes, &buffer) == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: inputWidth, height: inputHeight, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: inputWidth, height: inputHeight))
        return buffer
    }

    /// What the model is shown for a crop, as red, green and blue bytes row by row: for training it on the same thing.
    public static func inputBytes(from crop: CGImage) -> Data? {
        guard let buffer = pixelBuffer(from: crop) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(buffer)
        var bytes = Data(capacity: inputWidth * inputHeight * 3)
        for y in 0..<inputHeight {
            for x in 0..<inputWidth {
                let pixel = base + y * stride + x * 4
                bytes.append(contentsOf: [pixel[2], pixel[1], pixel[0]])
            }
        }
        return bytes
    }
}
