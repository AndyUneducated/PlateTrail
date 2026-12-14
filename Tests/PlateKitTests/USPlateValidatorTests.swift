import Testing
@testable import PlateKit

@Suite struct USPlateValidatorTests {
    @Test(arguments: [
        ("7ABC123", "7ABC123"), ("abc 1234", "ABC1234"), ("ABC-123", "ABC123"),
        (" KLM4821 ", "KLM4821"), ("ABCD", "ABCD"), ("EXIT 25", "EXIT25"), ("ABC·123", "ABC123"),
    ])
    func accepts(raw: String, expected: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == expected)
    }

    @Test(arguments: ["A", "ABC", "ABCDEFGHI", "AB C 12", "7ABC!23", "", "   ", "-ABC123", "ABC123-", "AB--12", "ÀBC123", "ABC\n123"])
    func rejects(raw: String) {
        #expect(USPlateValidator.normalize(raw, config: .initial) == nil)
    }
}
