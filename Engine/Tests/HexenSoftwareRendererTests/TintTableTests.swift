// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// Design doc A5.3: `mainTransTable` and `transTable` are loaded once and every writer reads the same storage.
@Suite("Tint tables", .tags(.retailData), .enabled(if: ReferenceDemos.isAvailable))
struct TintTableTests {
    private static func address(_ table: [UInt8]) -> UnsafeRawPointer? {
        table.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) }
    }

    @Test("A5.3: drawing translucent water, particles and the centre print never copies a tint table")
    func tablesAreShared() throws {
        let screens = try ReferenceScreens()
        let renderer = try screens.renderer()
        let surfaces = Self.address(renderer.aliasState.tints.surfaces)
        let models = Self.address(renderer.aliasState.tints.models)
        #expect(renderer.aliasState.tints.surfaces.count == 65536 && renderer.aliasState.tints.models.count == 65536)
        #expect(Self.address(renderer.screenOverlay.blendTable) == surfaces, "the fade has its own copy")
        // Frames 230, 1000 and 1700 draw translucent water, particles and the centre print.
        try screens.play(
            ReferenceScreens.centerPrintDemo, through: ReferenceScreens.centerPrintFrame, renderer: renderer
        ) { _ in
            #expect(Self.address(renderer.aliasState.tints.surfaces) == surfaces)
            #expect(Self.address(renderer.aliasState.tints.models) == models)
        }
        #expect(Self.address(renderer.screenOverlay.blendTable) == surfaces)
    }
}
