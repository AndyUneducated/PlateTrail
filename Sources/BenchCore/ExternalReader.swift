import CoreGraphics
import Foundation
import PlateKit
import Synchronization

/// Another plate reader run as a helper program, for trials on this machine only: nothing here is in the app.
///
/// The program is started once. For each plate it is sent one line, the path of a picture, and answers with one line
/// of JSON: `{"text": "ABC123", "conf": 0.97}`. `PLATE_OTHER_READER` holds the command; `PLATE_OTHER_ROLE` is
/// `instead` or `agree`; `PLATE_OTHER_CONFIDENCE` the least it must be sure of every character.
public actor ExternalReader {
    private static let shared = Mutex<[String: ExternalReader]>([:])

    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private var count = 0
    private let folder: URL

    public init(command: String) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("plate-other-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    private struct Answer: Decodable { var text: String; var conf: Float }

    public func read(_ crop: CGImage) throws -> (text: String, confidence: Float)? {
        count += 1
        let file = folder.appendingPathComponent("\(count % 64).jpg")
        StillExperiment.write(crop, to: file)
        input.fileHandleForWriting.write(Data((file.path + "\n").utf8))
        while true {
            if let end = buffer.firstIndex(of: 10) {
                let line = buffer[buffer.startIndex..<end]
                buffer = Data(buffer[buffer.index(after: end)...])
                guard let answer = try? JSONDecoder().decode(Answer.self, from: line), !answer.text.isEmpty else { return nil }
                return (answer.text, answer.conf)
            }
            let more = output.fileHandleForReading.availableData
            if more.isEmpty { throw BenchError("the other reader stopped") }
            buffer.append(more)
        }
    }

    /// The reader the environment asks for, if any, put to work in the recognizer.
    /// The plate reader given with `--reader`, for the whole run.
    public static let plateReader = Mutex<PlateNumberReader?>(nil)

    public static func applied(to recognizer: PlateTextRecognizer) throws -> PlateTextRecognizer {
        let environment = ProcessInfo.processInfo.environment
        guard let command = environment["PLATE_OTHER_READER"], !command.isEmpty else {
            return recognizer.reading(with: plateReader.withLock { $0 })
        }
        // One helper for the whole run, however many recognizers are made.
        let reader = try shared.withLock { cache -> ExternalReader in
            if let existing = cache[command] { return existing }
            let made = try ExternalReader(command: command)
            cache[command] = made
            return made
        }
        let role = OtherReaderRole(rawValue: environment["PLATE_OTHER_ROLE"] ?? "agree") ?? .agree
        let confidence = Float(environment["PLATE_OTHER_CONFIDENCE"] ?? "0") ?? 0
        return recognizer.with(other: { try await reader.read($0) }, as: role, minimumConfidence: confidence)
    }
}
