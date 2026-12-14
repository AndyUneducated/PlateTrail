import Foundation

/// Decides whether a string has the shape of a US plate number. It says nothing about where the text was found.
public enum USPlateValidator {
    /// Returns the upper-cased text without its separator when `raw` is 2–8 letters or digits
    /// with at most one space, hyphen or middle dot between two characters; nil otherwise.
    public static func normalize(_ raw: String, config: PlateConfig) -> String? {
        var result = ""
        var separators = 0
        var previousWasSeparator = true
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        for character in trimmed.uppercased() {
            if character.isASCII, character.isLetter || character.isNumber {
                result.append(character)
                previousWasSeparator = false
            } else if character == " " || character == "-" || character == "·" || character == "•" {
                if previousWasSeparator { return nil }
                separators += 1
                previousWasSeparator = true
            } else {
                return nil
            }
        }
        guard separators <= 1, !previousWasSeparator || separators == 0, config.lengthRange.contains(result.count) else { return nil }
        return result
    }
}
