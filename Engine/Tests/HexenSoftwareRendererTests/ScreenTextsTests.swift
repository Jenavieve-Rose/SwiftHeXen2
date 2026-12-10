// SPDX-License-Identifier: GPL-2.0-or-later
import HexenAssets
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// The text tables the plaques, intermission screens and information panel read.
@Suite("Screen texts", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct ScreenTextsTests {
    @Test("strings.txt loads, counted from 0 as pr_string_index is")
    func stringsLoad() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        let texts = ScreenTexts(assets: assets)
        #expect(texts.stringCount > 400)
        #expect(texts.string(zeroBased: 395)?.isEmpty == false)
        #expect(texts.string(zeroBased: texts.stringCount) == nil)
    }
}
