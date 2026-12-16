import Testing
@testable import PlateKit

@Suite struct USPlateValidatorTests {
    @Test(arguments: [
        ("7ABC123", "7ABC123"), ("abc 1234", "ABC1234"), ("ABC-123", "ABC123"),
        (" KLM4821 ", "KLM4821"), ("ABCD", "ABCD"), ("EXIT 25", "EXIT25"), ("ABC·123", "ABC123"),
        // Emblems between groups come back from text recognition as arbitrary symbols.
        ("HX~82061", "HX82061"), ("KMD^2571", "KMD2571"), ("BMF×358", "BMF358"), ("MMY+3163", "MMY3163"), ("ZZC•31V|", "ZZC31V"),
        // Seen on real plates in M0: a separator read as two symbols, a capital with a stray accent.
        ("32- JH45", "32JH45"), ("HX -82061", "HX82061"), ("CURRSĘD", "CURRSED"), ("32АA358", "32AA358"), ("KΜT402", "KMT402"), ("КС7IIВ", "KC7IIB"), ("АВС123", "ABC123"), ("AB  12", "AB12"), ("AB--12", "AB12"),
        ("HI ON SF", "HIONSF"), ("9H-25-34", "9H2534"), ("-ABC123", "ABC123"), ("ABC123-", "ABC123"),
    ])
    func accepts(raw: String, expected: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == expected)
    }

    @Test(arguments: ["A", "ABC", "ABCDEFGHI", "A B C 123", "", "   ", "ABC\n123", "!!!", "20453Qą", "7abć123", "A-B-C-123", "РЕСТОРАН", "АВСЕ12"])
    func rejects(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == nil)
    }

    @Test(arguments: ["2012", "1999", "20 26", "2049"])
    func refusesAYearOnASticker(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == nil)
    }

    @Test(arguments: ["2050", "1949", "0412", "20126", "A012", "201B"])
    func keepsFourCharactersThatAreNotAYear(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) != nil)
    }
}
