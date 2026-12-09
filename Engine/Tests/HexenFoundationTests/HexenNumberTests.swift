// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import Testing

@Suite("HeXen II numbers")
struct HexenNumberTests {
    /// Values Visual C++ 5's `atof` returns, also checked against the C engine by the console trace.
    @Test(
        "atof reads a decimal prefix with an exponent, and no hexadecimal, quoted character or special value",
        arguments: [
            ("3", Float(3)), ("4.5abc", 4.5), ("-.5.5", -0.5), ("1.2.3", 1.2), ("12.5e3", 12_500), ("2e", 2),
            ("1E-2x", 0.01), ("0x1F", 0), ("-0x10g", -0), ("'7", 0), ("  1", 1), ("+4", 4), ("\t-7.", -7),
            ("junk", 0), ("", 0), ("-", 0), (".25", 0.25), ("inf", 0), ("nan", 0), ("1e400", .infinity),
        ]
    )
    func atof(text: String, expected: Float) {
        #expect(HexenNumber.value(of: text) == expected)
    }

    @Test("Reading stops at a zero byte, as at the end of a C string")
    func zeroByte() {
        #expect(HexenNumber.value(of: "12\u{0}34") == 12)
    }

    @Test(
        "atoi skips leading space and reads a signed decimal prefix",
        arguments: [("119", 119), ("  -5x", -5), ("+7", 7), ("abc", 0), ("", 0), ("99999999999999999999", Int.max)]
    )
    func cInteger(text: String, expected: Int) {
        #expect(HexenNumber.leadingInteger(of: text) == expected)
    }
}
