import CoreGraphics
import CryptoKit
import Foundation
import RecognitionPipeline

/// Everything that decides what a trip records, in one place: how the picture is searched, how plates are read and
/// settled, and how pictures of departed plates are read.
///
/// The app and the bench both run from this, so a figure from the bench is a figure for the app. Until 2026-12-25 the
/// bench was told the app's search settings through environment variables and its picture rule through a flag; one was
/// forgotten, and a week of figures for "As many as possible" were for one agreeing picture where the app asks for two.
public struct SessionProfile: Codable, Sendable, Equatable {
    /// How the detector's work is spread over the frames.
    public struct Search: Codable, Sendable, Equatable {
        /// The part of the picture searched, normalized, top-left origin: vehicles are in the lower part, not the sky.
        public var view = CGRect(x: 0, y: 0.2, width: 1, height: 0.78)
        /// The whole search runs on one frame in this many. Following only in between, instead of repeating the last
        /// answer, recorded 56 of 134 readable plates for 32, replayed as the phone runs in traffic.
        public var runEvery = 2
        public var runBudget = 5
        public var scanTilesPerFrame = 2
        public var followsBetween = true
        /// The four largest are the ones being read; following all of them records no more (64 of 134 for 65), and
        /// following two loses eight.
        public var maximumFollowedBetween = 4
        public init() {}
    }

    public var name: String
    public var detectorConfidence: Float = 0.35
    public var verifierConfidence: Float = 0.7
    public var search = Search()
    public var reading: PlateConfig
    /// Unsettled plates read in one frame, at most.
    public var readsPerFrame = 8
    /// Whether plates that are not read in time are kept as pictures.
    public var collectsPictures = true
    /// Pictures that must give the same number. Two in every mode since 2026-12-20: with one, "As many as possible"
    /// recorded 11 more of 134 plates for 6 more wrong records.
    public var agreeingPictures = 2
    /// Of those, how many the system's recogniser must have read the same way.
    public var endorsedPictures: Int

    public init(name: String, reading: PlateConfig, endorsedPictures: Int) {
        self.name = name
        self.reading = reading
        self.endorsedPictures = endorsedPictures
    }

    /// Accuracy first, the default.
    public static let steady = SessionProfile(name: "steady", reading: .forModel, endorsedPictures: 1)
    /// Steady without pictures.
    public static let confirmedOnly: SessionProfile = {
        var profile = SessionProfile.steady
        profile.name = "confirmedOnly"
        profile.collectsPictures = false
        return profile
    }()
    /// Fewest missed: "As many as possible".
    public static let most = SessionProfile(name: "most", reading: .forModelLed, endorsedPictures: 0)

    public static let all: [SessionProfile] = [.steady, .confirmedOnly, .most]
    public static func named(_ name: String) -> SessionProfile? { all.first { $0.name == name } }

    /// The search for plates this profile asks for, on a detector.
    public func detector(_ model: ModelRegionDetector) -> AttentiveRegionDetector<ModelRegionDetector> {
        model.attentive(search.view, scanTilesPerFrame: search.scanTilesPerFrame, runEvery: search.runEvery, runBudget: search.runBudget,
                        followsBetween: search.followsBetween, maximumFollowedBetween: search.maximumFollowedBetween)
    }

    /// Fresh votes for one plate.
    public func votes() -> PlateVoter {
        PlateVoter(minimumReadings: reading.agreeingReadings ?? 5, minimumEndorsed: reading.minimumEndorsedReadings ?? 0,
                   unendorsedReadings: reading.unendorsedReadings, doubtfulEndorsed: reading.doubtfulEndorsedReadings)
    }

    /// The reader of a departed plate's pictures.
    public func pictureReader(_ plateReader: OtherPlateReader?) -> StillPlateReader {
        StillPlateReader(config: reading, minimumAgreeing: agreeingPictures, plateReader: plateReader,
                         minimumEndorsed: endorsedPictures, doubtfulEndorsed: reading.doubtfulEndorsedReadings ?? 1)
    }
}

/// Which model file is at work, so that a trip or a bench run says what it was made with.
public enum ModelFingerprint {
    /// Eight hexadecimal digits from the contents of a model: the same file gives the same digits, a new one others.
    /// A compiled model is a folder; every file in it counts, by name and contents.
    public static func of(_ url: URL) -> String? {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return nil }
        let files: [String]
        if isFolder.boolValue {
            files = (FileManager.default.subpaths(atPath: url.path) ?? []).filter { path in
                var folder: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.appendingPathComponent(path).path, isDirectory: &folder) && !folder.boolValue
            }.sorted()
        } else {
            files = [""]
        }
        var hash = SHA256()
        for file in files {
            guard let data = try? Data(contentsOf: file.isEmpty ? url : url.appendingPathComponent(file), options: .mappedIfSafe) else { return nil }
            hash.update(data: Data(file.utf8))
            hash.update(data: data)
        }
        return hash.finalize().prefix(4).map { String(format: "%02x", $0) }.joined()
    }
}
