// SPDX-License-Identifier: GPL-2.0-or-later

/// Reads text the way the C library's `fscanf` and `fgetc` read a file in the C locale, for the save
/// files Raven's Host_cmd.c and cl_effect.c read back with them.
///
/// Each conversion skips leading white space as `fscanf` does and returns `nil`, consuming nothing more
/// than `fscanf` would, when the text does not hold one; the caller then stops that call's remaining
/// directives, as `fscanf` stops at its first failure. `isAtEnd` is `feof`: it turns true once a read
/// looked past the last byte.
public struct FormattedTextScanner: Sendable {
    public let bytes: [UInt8]
    public private(set) var position = 0
    /// `feof`: a read has run into the end of the text.
    public private(set) var isAtEnd = false

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The byte at the read position, or `nil` (marking the end as reached) past the last one.
    private mutating func peek() -> UInt8? {
        guard position < bytes.count else {
            isAtEnd = true
            return nil
        }
        return bytes[position]
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0d).contains(byte) }
    private static func isDigit(_ byte: UInt8) -> Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) }

    /// A white-space directive (`" "` or `"\n"` in a format): any amount of white space, none included.
    public mutating func skipWhitespace() {
        while let byte = peek(), Self.isSpace(byte) { position += 1 }
    }

    /// Ordinary characters of a format, white space in it matching any white space. `false` at the
    /// first byte that differs.
    public mutating func match(_ literal: String) -> Bool {
        for expected in literal.utf8 {
            if Self.isSpace(expected) {
                skipWhitespace()
                continue
            }
            guard peek() == expected else { return false }
            position += 1
        }
        return true
    }

    /// `fgetc`: the next byte, or `nil` at the end.
    public mutating func nextByte() -> UInt8? {
        guard let byte = peek() else { return nil }
        position += 1
        return byte
    }

    /// `%s`, at most `maximumLength` bytes: a run of bytes that are not white space.
    public mutating func word(maximumLength: Int = .max) -> [UInt8]? {
        skipWhitespace()
        let start = position
        while position - start < maximumLength, let byte = peek(), !Self.isSpace(byte) { position += 1 }
        return position > start ? Array(bytes[start..<position]) : nil
    }

    /// `%d`: a decimal integer, kept to 32 bits as an `int` is.
    public mutating func integer() -> Int32? {
        integer(automaticBase: false)
    }

    /// `%i`: an integer whose base its prefix gives, `0x` hexadecimal and a leading `0` octal.
    public mutating func integerOfAnyBase() -> Int32? {
        integer(automaticBase: true)
    }

    private mutating func integer(automaticBase: Bool) -> Int32? {
        skipWhitespace()
        var isNegative = false
        if let sign = peek(), sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") {
            isNegative = sign == UInt8(ascii: "-")
            position += 1
        }
        var base: UInt64 = 10
        if automaticBase, peek() == UInt8(ascii: "0") {
            base = 8
            if position + 2 < bytes.count, bytes[position + 1] | 0x20 == UInt8(ascii: "x"),
                Self.digitValue(bytes[position + 2], base: 16) != nil
            {
                base = 16
                position += 2
            }
        }
        var value: UInt64 = 0
        var digits = 0
        while let byte = peek(), let digit = Self.digitValue(byte, base: base) {
            value = value &* base &+ digit
            digits += 1
            position += 1
        }
        guard digits > 0 else { return nil }
        let magnitude = Int32(truncatingIfNeeded: value)
        return isNegative ? 0 &- magnitude : magnitude
    }

    private static func digitValue(_ byte: UInt8, base: UInt64) -> UInt64? {
        let value: UInt64
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): value = UInt64(byte - UInt8(ascii: "0"))
        case UInt8(ascii: "a")...UInt8(ascii: "f"): value = UInt64(byte - UInt8(ascii: "a") + 10)
        case UInt8(ascii: "A")...UInt8(ascii: "F"): value = UInt64(byte - UInt8(ascii: "A") + 10)
        default: return nil
        }
        return value < base ? value : nil
    }

    /// `%f` into a float: `[sign] digits [. digits] [e [sign] digits]`, the longest prefix that reads
    /// as a number, rounded as `strtof` rounds.
    public mutating func float() -> Float? {
        skipWhitespace()
        let start = position
        if let sign = peek(), sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") { position += 1 }
        var digits = skipDigits()
        if peek() == UInt8(ascii: ".") {
            position += 1
            digits += skipDigits()
        }
        guard digits > 0 else { return nil }
        if let exponent = peek(), exponent | 0x20 == UInt8(ascii: "e") {
            let mantissaEnd = position
            position += 1
            if let sign = peek(), sign == UInt8(ascii: "-") || sign == UInt8(ascii: "+") { position += 1 }
            if skipDigits() == 0 { position = mantissaEnd }
        }
        return CLocaleNumbers.float(String(decoding: bytes[start..<position], as: UTF8.self))
    }

    private mutating func skipDigits() -> Int {
        let start = position
        while let byte = peek(), Self.isDigit(byte) { position += 1 }
        return position - start
    }
}
