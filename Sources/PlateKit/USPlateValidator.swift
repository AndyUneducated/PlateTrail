import Foundation

/// Decides whether a string has the shape of a US plate number. It says nothing about where the text was found.
public enum USPlateValidator {
    /// Groups of characters on a plate are separated by a space, a dash or a small emblem (a star, a state outline),
    /// which text recognition reports as one stray symbol. At most this many separators are accepted.
    public static let maximumSeparators = 2

    /// Returns the upper-cased letters and digits when `raw` is a plate-length run of ASCII letters and digits,
    /// optionally split by up to two single-symbol separators; nil otherwise.
    /// Symbols at either end, such as a plate edge read as "|", are ignored.
    public static func normalize(_ raw: String, config: PlateConfig) -> String? {
        func isPlateCharacter(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
        let characters = Array(raw.uppercased())
        // A letter or digit outside ASCII is a misreading wherever it sits, and a line break means two lines of text.
        guard !characters.contains(where: { !isPlateCharacter($0) && ($0.isLetter || $0.isNumber || $0.isNewline) }) else { return nil }
        guard let first = characters.firstIndex(where: isPlateCharacter),
              let last = characters.lastIndex(where: isPlateCharacter) else { return nil }

        var result = ""
        var separators = 0
        var previousWasSeparator = false
        for character in characters[first...last] {
            if isPlateCharacter(character) {
                result.append(character)
                previousWasSeparator = false
            } else {
                if previousWasSeparator { return nil }
                separators += 1
                previousWasSeparator = true
            }
        }
        guard separators <= maximumSeparators, config.lengthRange.contains(result.count) else { return nil }
        return result
    }
}
