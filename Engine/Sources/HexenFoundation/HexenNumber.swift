// SPDX-License-Identifier: GPL-2.0-or-later
// Parsing follows the C library's atof and atoi, which Raven's engine calls everywhere Quake called
// Q_atof and Q_atoi (CVAR.C, CL_INPUT.C, Pr_edict.c, Host_cmd.c).

/// Reads numbers out of console text the way HeXen II does.
///
/// Raven replaced Quake's own `Q_atof` with the C library's `atof`. The shipped game linked Visual C++ 5's,
/// which reads leading space, a sign, decimal digits with an optional point and an optional exponent, and
/// nothing else: no hexadecimal, no quoted character, no `inf` or `nan` (design doc D-12).
public enum HexenNumber {
    /// The value `atof` gives, stored in a `float` as `Cvar_Set` stores it.
    public static func value(of text: some StringProtocol) -> Float {
        let characters = String(decoding: text.utf8.prefix { $0 != 0 }, as: UTF8.self)
        return Float(CLocaleNumbers.double(characters, allowsSpecialValues: false))
    }

    /// The value C's `atoi` gives: optional leading space and sign, then decimal digits.
    public static func leadingInteger(of text: some StringProtocol) -> Int {
        var bytes = Array(text.utf8)[...].drop { $0 == 0x20 || (0x09...0x0d).contains($0) }
        var sign = 1
        if let first = bytes.first, first == UInt8(ascii: "-") || first == UInt8(ascii: "+") {
            sign = first == UInt8(ascii: "-") ? -1 : 1
            bytes = bytes.dropFirst()
        }
        var value = 0
        for byte in bytes {
            guard let digit = decimalDigit(byte) else { break }
            // atoi's overflow is undefined behaviour in C; saturating keeps the result defined.
            guard value <= (Int.max - digit) / 10 else { return sign * .max }
            value = value * 10 + digit
        }
        return sign * value
    }

    private static func decimalDigit(_ byte: UInt8) -> Int? {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) ? Int(byte - UInt8(ascii: "0")) : nil
    }
}
