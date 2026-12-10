// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Cl_parse.c (svc_update_inv): the player's entity variables the client keeps in `cl.v`
// (progdefs.h). The fields and their bits are `StatusField` in HexenFoundation.
import HexenFoundation

/// The values one `svc_update_inv` carries.
public struct StatusUpdate: Sendable, Equatable {
    public var changes: StatusChanges = []
    /// Numeric fields as the client stores them: entity variables are single-precision floats.
    public var numbers: [StatusField: Float] = [:]
    public var puzzlePieces: [Int: String] = [:]
    public var objectiveMasks: [Int: UInt32] = [:]

    public init() {}
}

/// The player's status as the client knows it: the fields of `cl.v`, the puzzle pieces and objectives.
public struct PlayerStatus: Sendable, Equatable {
    /// `cl.puzzle_pieces` holds nine characters and a terminator.
    public static let puzzlePieceLength = 9

    private var numbers = [Float](repeating: 0, count: StatusField.allCases.count)
    public private(set) var puzzlePieces = [String](repeating: "", count: 8)
    /// `cl.info_mask` and `cl.info_mask2`.
    public private(set) var objectiveMasks: [UInt32] = [0, 0]

    public init() {}

    public subscript(field: StatusField) -> Float {
        get { numbers[field.rawValue] }
        set { numbers[field.rawValue] = newValue }
    }

    /// Applies the fields an update carries; the others keep their values.
    public mutating func apply(_ update: StatusUpdate) {
        for (field, value) in update.numbers { self[field] = value }
        for (index, piece) in update.puzzlePieces { puzzlePieces[index] = String(piece.prefix(Self.puzzlePieceLength)) }
        for (index, mask) in update.objectiveMasks { objectiveMasks[index] = mask }
    }
}
