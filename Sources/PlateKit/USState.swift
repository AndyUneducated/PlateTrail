import Foundation

/// A US state or the District of Columbia.
public struct USState: Sendable, Hashable, Codable {
    /// Postal abbreviation, e.g. "CA".
    public let code: String
    public let name: String

    public static let all: [USState] = [
        ("AL", "Alabama"), ("AK", "Alaska"), ("AZ", "Arizona"), ("AR", "Arkansas"), ("CA", "California"), ("CO", "Colorado"),
        ("CT", "Connecticut"), ("DE", "Delaware"), ("DC", "District of Columbia"), ("FL", "Florida"), ("GA", "Georgia"), ("HI", "Hawaii"),
        ("ID", "Idaho"), ("IL", "Illinois"), ("IN", "Indiana"), ("IA", "Iowa"), ("KS", "Kansas"), ("KY", "Kentucky"), ("LA", "Louisiana"),
        ("ME", "Maine"), ("MD", "Maryland"), ("MA", "Massachusetts"), ("MI", "Michigan"), ("MN", "Minnesota"), ("MS", "Mississippi"),
        ("MO", "Missouri"), ("MT", "Montana"), ("NE", "Nebraska"), ("NV", "Nevada"), ("NH", "New Hampshire"), ("NJ", "New Jersey"),
        ("NM", "New Mexico"), ("NY", "New York"), ("NC", "North Carolina"), ("ND", "North Dakota"), ("OH", "Ohio"), ("OK", "Oklahoma"),
        ("OR", "Oregon"), ("PA", "Pennsylvania"), ("RI", "Rhode Island"), ("SC", "South Carolina"), ("SD", "South Dakota"), ("TN", "Tennessee"),
        ("TX", "Texas"), ("UT", "Utah"), ("VT", "Vermont"), ("VA", "Virginia"), ("WA", "Washington"), ("WV", "West Virginia"),
        ("WI", "Wisconsin"), ("WY", "Wyoming"),
    ].map { USState(code: $0.0, name: $0.1) }

    public static func named(_ code: String) -> USState? { all.first { $0.code == code } }
}

/// Tells which state a plate is from by the words printed on it: the state's name, or a slogan only that state uses.
/// It never guesses from the number's pattern or the plate's colours.
public enum StateNameMatcher {
    /// Slogans and web addresses that appear on standard plates and belong to one state only.
    static let slogans: [(text: String, code: String)] = [
        ("SUNSHINESTATE", "FL"), ("MYFLORIDACOM", "FL"), ("GARDENSTATE", "NJ"), ("LANDOFLINCOLN", "IL"), ("EMPIRESTATE", "NY"),
        ("LONESTARSTATE", "TX"), ("GRANDCANYONSTATE", "AZ"), ("FIRSTSTATE", "DE"), ("PEACHSTATE", "GA"), ("ALOHASTATE", "HI"),
        ("FAMOUSPOTATOES", "ID"), ("CONSTITUTIONSTATE", "CT"), ("LIVEFREEORDIE", "NH"), ("OCEANSTATE", "RI"), ("VOLUNTEERSTATE", "TN"),
        ("GREENMOUNTAINSTATE", "VT"), ("EVERGREENSTATE", "WA"), ("AMERICASDAIRYLAND", "WI"), ("LANDOFENCHANTMENT", "NM"),
        ("10000LAKES", "MN"), ("SHOWMESTATE", "MO"), ("BIGSKYCOUNTRY", "MT"), ("TREASURESTATE", "MT"), ("FIRSTINFLIGHT", "NC"),
        ("FIRSTINFREEDOM", "NC"), ("BIRTHPLACEOFAVIATION", "OH"), ("THELASTFRONTIER", "AK"), ("THENATURALSTATE", "AR"),
        ("SPORTSMANSPARADISE", "LA"), ("VACATIONLAND", "ME"), ("WILDWONDERFUL", "WV"), ("DMVCAGOV", "CA"), ("HEARTOFDIXIE", "AL"),
        ("SWEETHOMEALABAMA", "AL"), ("LIFEELEVATED", "UT"), ("GREATESTSNOWONEARTH", "UT"), ("PUREMICHIGAN", "MI"), ("GREATLAKESSTATE", "MI"),
        ("VISITPACOM", "PA"), ("BLUEGRASSSTATE", "KY"), ("UNBRIDLEDSPIRIT", "KY"), ("THESILVERSTATE", "NV"), ("HOMEMEANSNEVADA", "NV"),
        ("PACIFICWONDERLAND", "OR"), ("VIRGINIAISFORLOVERS", "VA"), ("GREATFACESGREATPLACES", "SD"), ("PEACEGARDENSTATE", "ND"),
        ("LEGENDARY", "ND"), ("COLORFULCOLORADO", "CO"), ("THEGOLDENSTATE", "CA"), ("SPIRITOFAMERICA", "MA"), ("TAXATIONWITHOUTREPRESENTATION", "DC"),
        ("KEYSTONESTATE", "PA"), ("EXCELSIOR", "NY"), ("NATIVEAMERICA", "OK"), ("WHILEIBREATHEIHOPE", "SC"),
        ("SMILINGFACESBEAUTIFULPLACES", "SC"), ("BIRTHPLACEOFAMERICASMUSIC", "MS"), ("STARSFELLON", "AL"), ("EXPLOREMINNESOTA", "MN"),
    ]

    /// Letters and digits only, upper case.
    static func squash(_ text: String) -> String {
        String(text.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) })
    }

    /// The state named by a line of text from a plate, if it names exactly one.
    ///
    /// A long name may be off by a letter or two, since small print is read imperfectly ("CALIFORNIN"); short names
    /// such as OHIO, UTAH and IOWA must be exact, because a slip there easily turns one word into another.
    public static func state(in line: String) -> USState? {
        let text = squash(line)
        guard text.count >= 4 else { return nil }
        // A name or slogan spelled out exactly settles it; near misses are considered only when nothing is exact,
        // so "SOUTH DAKOTA" is not also taken for a misspelt "NORTH DAKOTA".
        var found: Set<String> = []
        for slogan in slogans where text.contains(slogan.text) { found.insert(slogan.code) }
        for state in USState.all where text.contains(squash(state.name)) { found.insert(state.code) }
        if found.isEmpty {
            for state in USState.all {
                let name = squash(state.name)
                guard name.count >= 7, abs(text.count - name.count) <= 2 else { continue }
                if editDistance(text, name) <= (name.count >= 10 ? 2 : 1) { found.insert(state.code) }
            }
        }
        // "WASHINGTON, DC" is the District, not the state.
        if text.contains("WASHINGTONDC") { found.remove("WA"); found.insert("DC") }
        // "WEST VIRGINIA" contains "VIRGINIA", and so on: the longer name is the one meant.
        for (longer, shorter) in [("WV", "VA"), ("AR", "KS")] where found.contains(longer) && found.contains(shorter) && text.contains(squash(USState.named(longer)!.name)) {
            found.remove(shorter)
        }
        return found.count == 1 ? USState.named(found.first!) : nil
    }

    /// The state the lines agree on. Nil when none names a state or two lines name different ones.
    public static func state(inLines lines: [String]) -> USState? {
        var states = Set(lines.compactMap(state(in:)))
        // A name split over two lines: "WEST" on one and "VIRGINIA" on the next is West Virginia.
        let words = Set(lines.flatMap { $0.uppercased().split(whereSeparator: { !$0.isLetter }).map(String.init) })
        if words.contains("WEST"), states == [USState.named("VA")!] { states = [USState.named("WV")!] }
        return states.count == 1 ? states.first : nil
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let current = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = current
            }
        }
        return row[b.count]
    }
}
