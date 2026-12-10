// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_SavegameComment, ShortTime) and Menu.c (M_ScanSaves).
import Foundation
import HexenFoundation

/// The comment line of `info.dat` and of each `.gip`: the level's title and the local date and time,
/// as the load and save menus list a slot.
public enum SaveComment {
    /// `SAVEGAME_COMMENT_LENGTH`.
    public static let length = 39
    /// Where `ShortTime` starts in the comment.
    static let timeColumn = 21

    /// Host_SavegameComment: 39 spaces, the level title from column 0 (`cl.levelname`, cut at the
    /// comment's end), then `strftime ("%m/%d/%Y %H:%M")` from column 21, then every space as `_`
    /// so `fscanf ("%s")` reads it back as one word.
    public static func make(levelTitle: [UInt8], date: Date, timeZone: TimeZone = .current) -> [UInt8] {
        var text = [UInt8](repeating: UInt8(ascii: " "), count: length)
        for (index, byte) in levelTitle.prefix(length).enumerated() { text[index] = byte }
        for (index, byte) in shortTime(date, timeZone: timeZone).utf8.enumerated() where timeColumn + index < length {
            text[timeColumn + index] = byte
        }
        return text.map { $0 == UInt8(ascii: " ") ? UInt8(ascii: "_") : $0 }
    }

    /// `ShortTime`, `%m/%d/%Y %H:%M`, in the Gregorian calendar whatever the Mac's own.
    static func shortTime(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%02d/%02d/%04d %02d:%02d", parts.month ?? 0, parts.day ?? 0, parts.year ?? 0, parts.hour ?? 0,
            parts.minute ?? 0)
    }

    /// M_ScanSaves: the title the menus show for a slot, read from `info.dat` as `"%i\n"` then
    /// `"%79s\n"`, cut to the comment's length, `_` shown as a space.
    public static func title(ofInfoFile bytes: [UInt8]) -> String? {
        var scanner = FormattedTextScanner(bytes)
        guard scanner.integerOfAnyBase() != nil, let word = scanner.word(maximumLength: 79) else { return nil }
        let shown = word.prefix(length).map { $0 == UInt8(ascii: "_") ? UInt8(ascii: " ") : $0 }
        return NetworkMessage.text(from: Array(shown))
    }
}
