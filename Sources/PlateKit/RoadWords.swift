import Foundation

/// Text that is read beside the road and on the backs of trucks, and that has the length of a plate number.
///
/// The detector marks road signs, and the verifier lets some of them through; a sign that says EXIT 12 then reads as
/// cleanly as a plate does. These are the cases that can be told from the letters alone. A personalised plate that
/// spells one of these words is lost with them, which is the side this app errs on.
public enum RoadWords {
    /// Whole readings, with spaces and punctuation already removed.
    static let words: Set<String> = [
        // Signs.
        "EXIT", "EXITS", "EXITONLY", "CAUTION", "STOP", "YIELD", "SPEED", "LIMIT", "ONLY", "AHEAD", "MERGE", "DETOUR", "CLOSED",
        "NORTH", "SOUTH", "EAST", "WEST", "LEFT", "RIGHT", "LANE", "ROAD", "TOLL", "ZONE", "ONEWAY", "WRONGWAY", "NOTURN", "XING",
        "PARKING", "NOPARKING", "JUNCTION", "ENTRANCE", "AIRPORT", "FREEWAY", "HIGHWAY", "SCHOOL", "HOSPITAL", "RAMP", "TRUCKS",
        "FORLEASE", "FORSALE", "FORRENT", "OPEN",
        // Read off signs on a half-hour drive in 2026-12: "PARK" on a garage's arrow, "MUST" from LEFT LANE MUST TURN LEFT.
        "PARK", "MUST", "TURN", "ENTER", "SLOW", "RADAR", "ENFORCED",
        // Painted on vehicles.
        "UHAUL", "PENSKE", "RYDER", "FEDEX", "BUDGET", "WIDETURN", "WIDELOAD", "OVERSIZE", "LONGLOAD", "SCHOOLBUS", "POLICE",
        "TAXI", "AMBULANCE", "EMERGENCY", "TRUCK", "TRAILER", "DIESEL",
    ]

    /// What follows a numbered street's ordinal on its sign.
    static let streetKinds = ["", "ST", "STREET", "AVE", "AV", "AVENUE", "PL", "DR", "RD", "BLVD", "CT", "LN", "WAY", "TER"]

    public static func contains(_ text: String) -> Bool {
        if words.contains(text) { return true }
        if isClearance(text) { return true }
        if let rest = text.dropPrefix("EXIT"), (1...4).contains(rest.count), rest.first!.isNumber,
           rest.dropLast().allSatisfy(\.isNumber) { return true }
        return isNumberedStreet(text) || (text.count > 4 && "NSEW".contains(text.first!) && isNumberedStreet(String(text.dropFirst())))
    }

    /// A bridge's clearance as its yellow sign gives it, whole or cut off at either end: "15FT4IN", "14FT9IN",
    /// "15FT", "15FT4I", "T3IN", "3IN". Read from driving footage, five records in one half-hour drive.
    static func isClearance(_ text: String) -> Bool {
        // The inch mark is often half read: "4N", "41N" (the I as a 1), "4I".
        let pattern = #"^(\d{1,2}FT|F?T)?\d{1,2}(IN?|1?N)?$|^\d{1,2}FT\d{0,2}[I1]?N?$"#
        guard text.range(of: pattern, options: .regularExpression) != nil else { return false }
        // Only when a foot or an inch mark is there: a plate of digits alone is left to the other rules.
        return text.contains("FT") || text.hasSuffix("IN") || text.hasPrefix("T") || text.hasSuffix("1N")
    }

    /// "22ND", "123RDST", "101STAVE": a number with the ending that number takes in speech, then nothing or a kind of street.
    static func isNumberedStreet(_ text: String) -> Bool {
        let digits = text.prefix(while: \.isNumber)
        guard (1...3).contains(digits.count), let number = Int(digits) else { return false }
        let rest = text.dropFirst(digits.count)
        let ending: String
        switch (number % 100, number % 10) {
        case (11...13, _): ending = "TH"
        case (_, 1): ending = "ST"
        case (_, 2): ending = "ND"
        case (_, 3): ending = "RD"
        default: ending = "TH"
        }
        guard rest.hasPrefix(ending) else { return false }
        return streetKinds.contains(String(rest.dropFirst(2)))
    }
}

private extension String {
    func dropPrefix(_ prefix: String) -> Substring? { hasPrefix(prefix) ? dropFirst(prefix.count) : nil }
}
