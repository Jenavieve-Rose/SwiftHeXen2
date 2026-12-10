// SPDX-License-Identifier: GPL-2.0-or-later
// The inventory row's client-side selection, against Raven's Sbar.c (SB_InvChanged, InvLeft_f, InvRight_f,
// InvUse_f, Inv_Update) and Sbar.c's CalcAC.
import HexenFoundation
import Testing

@testable import HexenClient

@Suite("Inventory selection")
struct InventorySelectionTests {
    static func status(_ counts: [StatusField: Float]) -> PlayerStatus {
        var status = PlayerStatus()
        for (field, count) in counts { status[field] = count }
        return status
    }

    @Test("SB_InvChanged keeps held artifacts in order, appends new ones in artifact order, selects the first")
    func rebuildKeepsOrder() {
        var inventory = InventorySelection()
        let result1 = inventory.rebuild(from: Self.status([.tomesOfPower: 1]))
        #expect(result1)
        #expect(inventory.order == [5] && inventory.selectedArtifact == 5)
        // A torch arrives: it goes after the tome, and the selection stays, so nothing need be sent.
        let result2 = inventory.rebuild(from: Self.status([.tomesOfPower: 1, .torches: 2]))
        #expect(!result2)
        #expect(inventory.order == [5, 0])
        // The tome runs out while selected: the selection is sent again.
        let result3 = inventory.rebuild(from: Self.status([.torches: 2]))
        #expect(result3)
        #expect(inventory.order == [0] && inventory.selectedArtifact == 0)
        let result4 = inventory.rebuild(from: PlayerStatus())
        #expect(result4)
        #expect(inventory.order.isEmpty && inventory.selectedArtifact == nil)
    }

    @Test("The first press raises the row; later presses move, scrolling to keep six shown; each waits 4 s")
    func movingScrollsTheRow() {
        var inventory = InventorySelection()
        let all = Dictionary(
            uniqueKeysWithValues: (0..<15).compactMap { InventorySelection.countField(of: $0) }
                .map { ($0, Float(1)) })
        _ = inventory.rebuild(from: Self.status(all))
        let result5 = inventory.moveRight(time: 10)
        #expect(result5)
        #expect(inventory.isShown && inventory.selected == 0 && inventory.hideTime == 14)
        for _ in 0..<7 { _ = inventory.moveRight(time: 11) }
        #expect(inventory.selected == 7 && inventory.firstShown == 2)
        for _ in 0..<20 { _ = inventory.moveRight(time: 11) }
        #expect(inventory.selected == 14 && inventory.firstShown == 9)
        for _ in 0..<10 { _ = inventory.moveLeft(time: 12) }
        #expect(inventory.selected == 4 && inventory.firstShown == 4)
        var empty = InventorySelection()
        let result6 = empty.moveLeft(time: 0)
        #expect(!result6 && !empty.isShown)
    }

    @Test("invuse sends clc_inv_select with the selected artifact plus 1 and asks for impulse 23")
    func useSendsTheSelection() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        let result7 = client.useInventory()
        #expect(!result7)
        client.state.status[.torches] = 3
        client.state.status[.quartzFlasks] = 2
        client.inventoryCountsChanged()
        client.outgoing = NetworkMessageWriter()
        client.selectInventoryRight()
        client.selectInventoryRight()
        #expect(client.state.inventory.selectedArtifact == 1)
        let result8 = client.useInventory()
        #expect(result8)
        #expect(client.outgoing.bytes == [ClientCommand.inventorySelect.rawValue, 2])
        #expect(client.state.status[.selectedInventory] == 2)
        #expect(!client.state.inventory.isShown)
        let result9 = client.takeLocalSounds()
        #expect(result9 == ["misc/invmove.wav", "misc/invmove.wav", "misc/invuse.wav"])
        #expect(GameClient.useInventoryImpulse == 23)
    }

    @Test("The raised row lowers itself once its time is up, sending the selection (DrawArtifactInventory)")
    func rowTimesOut() throws {
        var client = GameClient(assets: try ClientFixture().assets, source: .localServer)
        client.state.status[.torches] = 1
        client.inventoryCountsChanged()
        client.selectInventoryLeft()
        client.outgoing = NetworkMessageWriter()
        client.state.time = Double(client.state.inventory.hideTime) + 0.1
        client.sendInventorySelection(force: false)
        #expect(client.outgoing.bytes == [ClientCommand.inventorySelect.rawValue, 1])
        #expect(!client.state.inventory.isShown)
        client.outgoing = NetworkMessageWriter()
        client.sendInventorySelection(force: false)
        #expect(client.outgoing.bytes.isEmpty)
    }

    @Test("CalcAC adds each armour piece's class value and a fifth of its count, as ints; class 5 is out of the table")
    func armorClass() {
        var status = PlayerStatus()
        status[.amulet] = 7
        status[.helmet] = 3
        // Paladin: amulet 8, helmet 4, plus (int)(7/5.0) and (int)(3/5.0) folded in after each.
        #expect(status.armorClass(playerClass: 1) == Int(Float(Int(Float(8) + 7.0 / 5)) + 4 + 3.0 / 5))
        // Outside 1...4 the table's fifth column, the Demoness's, is used.
        #expect(status.armorClass(playerClass: 0) == status.armorClass(playerClass: 5))
        #expect(PlayerStatus().armorClass(playerClass: 2) == 0)
    }
}
