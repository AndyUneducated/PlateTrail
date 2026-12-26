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
        ("HI ON SF", "HIONSF"), ("ABC", "ABC"), ("AB", "AB"), ("7 X", "7X"), ("9H-25-34", "9H2534"), ("-ABC123", "ABC123"), ("ABC123-", "ABC123"),
    ])
    func accepts(raw: String, expected: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == expected)
    }

    @Test(arguments: ["A", "ABCDEFGHI", "A B C 123", "", "   ", "ABC\n123", "!!!", "20453Qą", "7abć123", "A-B-C-123", "РЕСТОРАН", "АВСЕ12"])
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

    // Records taken from road signs and lettering on trucks in real driving footage, every one of them wrong.
    @Test(arguments: ["EXIT", "EXIT 12", "EXIT 14B", "CAUTION", "U-HAUL", "22nd", "w 123rd St", "For Lease", "101ST AVE", "SPEED", "ONE WAY", "E 3RD ST"])
    func refusesWordsOfTheRoad(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .forModel) == nil)
        #expect(USPlateValidator.normalize(raw, config: .forModelRelaxed) == nil)
    }

    // Real plate numbers that sit close to those words, and must still be read.
    @Test(arguments: [("945 RBA", "945RBA"), ("931 RMX", "931RMX"), ("123 RDX", "123RDX"), ("22 NDA", "22NDA"), ("EXT 123", "EXT123"), ("9LEY098", "9LEY098"),
                      ("12TH MAN", "12THMAN"), ("3RD4ME", "3RD4ME"), ("123ND", "123ND"), ("STOPIT", "STOPIT"), ("EXITED", "EXITED"), ("7N4621M", "7N4621M")])
    func keepsPlatesNearThoseWords(raw: String, expected: String) {
        #expect(USPlateValidator.normalize(raw, config: .forModel) == expected)
    }

    @Test func roadWordsAreOnlyRefusedWhereAsked() {
        #expect(USPlateValidator.normalize("EXIT 25", config: .initial) == "EXIT25")
    }
}
