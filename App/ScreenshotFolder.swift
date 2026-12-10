// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's HeXen II Screen.c (SCR_ScreenShot_f): `shots/hexen00.pcx` to `hexen99.pcx`, the first that is free.
import Foundation

/// The `shots` folder screenshots are written to. The game folder is never written, so it lives in the game's
/// settings folder in Application Support, beside `config.cfg` and the saves.
struct ScreenshotFolder {
    static let fileCount = 100

    let directory: URL

    /// The console path of the first free name, `shots/hexen00.pcx` on, or `nil` when all 100 are taken.
    func nextName() -> String? {
        (0..<Self.fileCount).lazy.map { String(format: "shots/hexen%02d.pcx", $0) }.first { name in
            !FileManager.default.fileExists(atPath: directory.appending(path: name).path)
        }
    }

    /// Writes `image` under the next free name and returns what the console prints.
    func save(_ image: PCXImage) -> String {
        guard let name = nextName() else { return "SCR_ScreenShot_f: Couldn't create a PCX file\n" }
        let file = directory.appending(path: name)
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try image.data.write(to: file, options: .atomic)
        } catch {
            return "SCR_ScreenShot_f: Couldn't create a PCX file\n"
        }
        return "Wrote \(name)\n"
    }
}
