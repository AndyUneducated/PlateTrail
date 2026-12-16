import Foundation

/// Decides whether a string has the shape of a US plate number. It says nothing about where the text was found.
public enum USPlateValidator {
    /// Groups of characters on a plate are separated by a space, a dash or a small emblem (a star, a state outline),
    /// which text recognition reports as one or two stray symbols. At most this many separators are accepted.
    public static let maximumSeparators = 2

    /// Years that appear on registration and bumper stickers. A four-digit reading in this range is refused.
    static let yearsOnStickers = 1950...2049

    /// Returns the upper-cased letters and digits when `raw` is a plate-length run of letters and digits,
    /// optionally split by up to two separators; nil otherwise.
    ///
    /// - A run of symbols between two characters counts as one separator ("32- JH45").
    /// - Symbols at either end, such as a plate edge read as "|", are ignored.
    /// - A capital letter read with a stray accent ("Ę") is taken as the plain letter. Any other character
    ///   outside A–Z and 0–9 means the text was misread or is not a plate, and the whole string is refused.
    /// Capitals of other alphabets that are the same shape as a Latin capital.
    static let lookAlikes: [Character: Character] = [
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X", "У": "Y", "І": "I", "Ј": "J", "Ѕ": "S",
        "Α": "A", "Β": "B", "Ε": "E", "Ζ": "Z", "Η": "H", "Ι": "I", "Κ": "K", "Μ": "M", "Ν": "N", "Ο": "O", "Ρ": "P", "Τ": "T", "Υ": "Y", "Χ": "X",
    ]

    public static func normalize(_ raw: String, config: PlateConfig) -> String? {
        var characters: [Character] = []
        let foreign = raw.filter { Self.lookAlikes[$0] != nil }.count
        for character in raw {
            if character.isNewline { return nil }
            if character.isASCII {
                characters.append(Character(character.uppercased()))
            } else if let latin = Self.lookAlikes[character], foreign * 2 <= raw.filter({ $0.isLetter || $0.isNumber }).count {
                // Recognition sometimes answers with a Cyrillic or Greek capital that is drawn exactly like the Latin one.
                // Up to half the characters may be such slips ("КС7IIВ" on an amateur radio plate); more than half means
                // the text really is in another alphabet.
                characters.append(latin)
            } else if character.isLetter || character.isNumber {
                // Embossed plates never carry accents; text recognition sometimes sees one in a shadow.
                let folded = String(character).folding(options: .diacriticInsensitive, locale: nil)
                guard character.isUppercase, folded.count == 1, let plain = folded.first, plain.isASCII, plain.isUppercase else { return nil }
                characters.append(plain)
            } else {
                characters.append(character)
            }
        }
        func isPlateCharacter(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
        guard let first = characters.firstIndex(where: isPlateCharacter),
              let last = characters.lastIndex(where: isPlateCharacter) else { return nil }

        var result = ""
        var separators = 0
        var inSeparator = false
        for character in characters[first...last] {
            if isPlateCharacter(character) {
                result.append(character)
                inSeparator = false
            } else if !inSeparator {
                separators += 1
                inSeparator = true
            }
        }
        guard separators <= maximumSeparators, config.lengthRange.contains(result.count) else { return nil }
        // Four digits that make a recent year are a registration sticker or a campaign sticker, far more often than
        // a plate number. Measured on road photographs: a "2012" sticker was recorded as a plate.
        if result.count == 4, let year = Int(result), yearsOnStickers.contains(year) { return nil }
        if config.refusesRoadWords == true, RoadWords.contains(result) { return nil }
        return result
    }
}
