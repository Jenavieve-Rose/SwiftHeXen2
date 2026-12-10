// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Sbar.c (SB_InvChanged, SB_InvReset, InvLeft_f, InvRight_f, DrawArtifactInventory) and CLIENT.H
// (`cl.inv_order`, `inv_count`, `inv_startpos`, `inv_selected`). The client keeps this state alone; the server
// learns the selection only through `clc_inv_select`.
import HexenFoundation

/// The artifacts the player holds, in the order the inventory row shows them, and which one is selected.
public struct InventorySelection: Sendable, Equatable {
    /// `INV_MAX_CNT`: the fifteen artifact counts, `cnt_torch` to `cnt_invincibility`.
    public static let artifactCount = 15
    /// `INV_MAX_ICON`: the icons the row shows at once.
    public static let visibleCount = 6
    /// `INVENTORY_DISPLAY_TIME`: seconds the row stays up after the last press.
    public static let displaySeconds: Float = 4

    /// Artifact numbers, 0 (torch) to 14 (invincibility), in the order the row shows them (`inv_order`).
    public private(set) var order: [Int] = []
    /// The selected position in `order` (`inv_selected`); `nil` while nothing is held.
    public private(set) var selected: Int?
    /// The first position the row shows (`inv_startpos`).
    public private(set) var firstShown = 0
    /// The row is up (`inv_flg`).
    public internal(set) var isShown = false
    /// When the row goes down again (`InventoryHideTime`, a float in C).
    public internal(set) var hideTime: Float = 0

    public init() {}

    /// The selected artifact's number, 0 to 14.
    public var selectedArtifact: Int? { selected.map { order[$0] } }

    /// The artifact field a number names (`(&cl.v.cnt_torch)[artifact]`).
    public static func countField(of artifact: Int) -> StatusField? {
        StatusField(rawValue: StatusField.torches.rawValue + artifact)
    }

    /// SB_InvChanged: drops the artifacts no longer held, keeping the rest in order, then adds newly held ones
    /// in artifact order. Returns whether the selection must be sent again (`ForceUpdate`): the selected
    /// artifact ran out, or the selection moved.
    mutating func rebuild(from status: PlayerStatus) -> Bool {
        func count(_ artifact: Int) -> Float { Self.countField(of: artifact).map { status[$0] } ?? 0 }
        var mustSend = selectedArtifact.map { count($0) == 0 } ?? false
        var kept = order.filter { count($0) > 0 }
        for artifact in 0..<Self.artifactCount where !kept.contains(artifact) && count(artifact) > 0 {
            kept.append(artifact)
        }
        order = kept
        if let current = selected, current >= order.count {
            selected = order.isEmpty ? nil : order.count - 1
            mustSend = true
        }
        if !order.isEmpty, selected == nil {
            selected = 0
            mustSend = true
        }
        if firstShown + Self.visibleCount > order.count { firstShown = max(order.count - Self.visibleCount, 0) }
        return mustSend
    }

    /// InvLeft_f: the first press only raises the row; later presses move the selection left. Returns false,
    /// doing nothing, when nothing is held.
    mutating func moveLeft(time: Double) -> Bool {
        guard !order.isEmpty else { return false }
        if isShown {
            if let current = selected, current > 0 {
                selected = current - 1
                firstShown = min(firstShown, current - 1)
            }
        } else {
            isShown = true
        }
        hideTime = Float(time) + Self.displaySeconds
        return true
    }

    /// InvRight_f: as `moveLeft`, to the right, scrolling the row so the selection stays among the six shown.
    mutating func moveRight(time: Double) -> Bool {
        guard !order.isEmpty else { return false }
        if isShown {
            if let current = selected, current < order.count - 1 {
                selected = current + 1
                if current + 1 - firstShown >= Self.visibleCount { firstShown = current + 2 - Self.visibleCount }
            }
        } else {
            isShown = true
        }
        hideTime = Float(time) + Self.displaySeconds
        return true
    }
}
