// SPDX-License-Identifier: GPL-2.0-or-later
// Artifacts on the bar follow Raven's Sbar.c (DrawBarArtifactIcon, DrawBarArtifactNumber, DrawArtifactInventory,
// DrawActiveRings, DrawActiveArtifacts).
import HexenClient
import HexenFoundation

extension StatusBar {
    /// `RING_*` bits of `rings_active`, in the order the column shows them, with their pictures. Regeneration's
    /// row is commented out in C.
    private static let activeRings: [(bit: Int, picture: String)] = [(8, "rngtrn"), (2, "rngwtr"), (1, "rngfly")]
    /// `ART_*` bits of `artifact_active`, in the order the row shows them: the tome, haste, invincibility.
    private static let activeArtifacts: [(bit: Int, picture: String)] = [(4, "pwrbook"), (1, "durhst"), (2, "durshd")]

    /// DrawBarArtifactIcon: `gfx/arti%02d` and, when any is held, the count in `artinum` digits at its corner.
    mutating func drawArtifactIcon(_ artifact: Int, x: Int, y: Int, into screen: inout IndexedFramebuffer) {
        guard (0..<InventorySelection.artifactCount).contains(artifact) else { return }
        drawPicture("gfx/arti" + Self.zeroPadded(artifact, width: 2) + ".lmp", x: x, y: y, masked: true, into: &screen)
        let count = InventorySelection.countField(of: artifact).map { Self.integer(hud.status[$0]) } ?? 0
        guard count > 0 else { return }
        // DrawBarArtifactNumber: tens (of the last two digits) when 10 or more, then units 4 pixels right.
        if count >= 10 {
            drawPicture("gfx/artinum\((count % 100) / 10).lmp", x: x + 20, y: y + 21, masked: true, into: &screen)
        }
        drawPicture("gfx/artinum\(count % 10).lmp", x: x + 24, y: y + 21, masked: true, into: &screen)
    }

    /// DrawArtifactInventory: six icons from x 64, 33 apart, over the bar (or above the floating readout when
    /// the bar is down), the selected one under `artisel`. The client lowers the row when its time is up.
    mutating func drawInventoryRow(into screen: inout IndexedFramebuffer) {
        let inventory = hud.inventory
        guard Double(inventory.hideTime) >= hud.time, inventory.isShown, !inventory.order.isEmpty else { return }
        let y = motion.barHeight < 0 ? Int(Int32(saturating: motion.barHeight - 34)) : -37
        for slot in 0..<InventorySelection.visibleCount {
            let position = inventory.firstShown + slot
            guard position < inventory.order.count else { break }
            let x = 64 + slot * 33
            if position == inventory.selected {
                drawPicture("gfx/artisel.lmp", x: x + 9, y: y - 12, masked: true, into: &screen)
            }
            drawArtifactIcon(inventory.order[position], x: x, y: y, into: &screen)
        }
    }

    /// The animation frame of the active rings and artifacts: 16 a second, 1 to 16.
    private var activeFrame: Int { 1 + (Int(Int32(saturating: hud.time * 16)) & 15) }

    /// DrawActiveRings: a column at the top right, 33 rows apart. Returns how many were drawn.
    mutating func drawActiveRings(into screen: inout IndexedFramebuffer) -> Int {
        let active = Self.integer(hud.status[.ringsActive])
        var row = 1
        var drawn = 0
        for ring in Self.activeRings where active & ring.bit != 0 {
            drawTopRight("gfx/\(ring.picture)\(activeFrame).lmp", x: screenWidth - 50, y: row, into: &screen)
            row += 33
            drawn += 1
        }
        return drawn
    }

    /// DrawActiveArtifacts: a row along the top right, 50 pixels apart, left of the rings when any shows.
    mutating func drawActiveArtifacts(besideRings: Bool, into screen: inout IndexedFramebuffer) {
        let active = Self.integer(hud.status[.artifactsActive])
        var column = besideRings ? 100 : 50
        for artifact in Self.activeArtifacts where active & artifact.bit != 0 {
            drawTopRight("gfx/\(artifact.picture)\(activeFrame).lmp", x: screenWidth - column, y: 1, into: &screen)
            column += 50
        }
    }

    // Draw_TransPic in screen coordinates, not the bar's.
    private mutating func drawTopRight(_ path: String, x: Int, y: Int, into screen: inout IndexedFramebuffer) {
        guard let image = pictures.picture(at: path) else { return }
        screen.drawMaskedPicture(image, x: x, y: y)
    }
}
