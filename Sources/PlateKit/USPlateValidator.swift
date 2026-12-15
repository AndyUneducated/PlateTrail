import Foundation

/// Decides whether a string has the shape of a US plate number. It says nothing about where the text was found.
public enum USPlateValidator {
    /// Groups of characters on a plate are separated by a space, a dash or a small emblem (a star, a state outline),
    /// which text recognition reports as one or two stray symbols. At most this many separators are accepted.
    public static let maximumSeparators = 2

    /// Returns the upper-cased letters and digits when `raw` is a plate-length run of letters and digits,
    /// optionally split by up to two separators; nil otherwise.
    ///
    /// - A run of symbols between two characters counts as one separator ("32- JH45").
    /// - Symbols at either end, such as a plate edge read as "|", are ignored.
    /// - A capital letter read with a stray accent ("Ę") is taken as the plain letter. Any other character
    ///   outside A–Z and 0–9 means the text was misread or is not a plate, and the whole string is refused.
    public static func normalize(_ raw: String, config: PlateConfig) -> String? {
        var characters: [Character] = []
        for character in raw {
            if character.isNewline { return nil }
            if character.isASCII {
                characters.append(Character(character.uppercased()))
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
        return result
    }
}
