import Testing
@testable import PlateKit

@Suite struct USPlateValidatorTests {
    @Test(arguments: [
        ("7ABC123", "7ABC123"), ("abc 1234", "ABC1234"), ("ABC-123", "ABC123"),
        (" KLM4821 ", "KLM4821"), ("ABCD", "ABCD"), ("EXIT 25", "EXIT25"), ("ABC·123", "ABC123"),
        // Emblems between groups come back from text recognition as arbitrary symbols.
        ("HX~82061", "HX82061"), ("KMD^2571", "KMD2571"), ("BMF×358", "BMF358"), ("MMY+3163", "MMY3163"), ("ZZC•31V|", "ZZC31V"),
        ("HI ON SF", "HIONSF"), ("9H-25-34", "9H2534"), ("-ABC123", "ABC123"), ("ABC123-", "ABC123"),
    ])
    func accepts(raw: String, expected: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == expected)
    }

    @Test(arguments: ["A", "ABC", "ABCDEFGHI", "A B C 123", "", "   ", "AB--12", "ÀBC123", "ÜDF 28D", "ABC\n123", "!!!", "AB  12"])
    func rejects(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == nil)
    }
}
