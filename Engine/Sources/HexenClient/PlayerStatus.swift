// SPDX-License-Identifier: GPL-2.0-or-later
// Bits and field order from Raven's PROTOCOL.H (SC1_*, SC2_*) and Cl_parse.c (svc_update_inv); the
// fields are the player's entity variables the client keeps in `cl.v` (progdefs.h).

/// One piece of the player's status that `svc_update_inv` can change, in wire order. The raw value is the
/// bit: 0–31 are the first status-change set (`SC1_*`), 32–55 the second (`SC2_*`).
public enum StatusField: Int, Sendable, CaseIterable {
    case health = 0
    case level
    case intelligence
    case wisdom
    case strength
    case dexterity
    case weapon
    case blueMana
    case greenMana
    case experience
    case torches
    case quartzFlasks
    case mysticUrns
    case kraterOfMight
    case chaosDevices
    case tomesOfPower
    case summoningStones
    case invisibility
    case glyphs
    case boots
    case repulsion
    case polymorph
    case flight
    case forceCubes
    case invincibility
    case artifactsActive
    case artifactsLow
    case moveType
    case cameraMode
    case hasted
    case selectedInventory
    case ringsActive
    case ringsLow = 32
    case amulet
    case bracer
    case breastplate
    case helmet
    case ringOfFlight
    case ringOfWaterBreathing
    case ringOfTurning
    case ringOfRegeneration
    case hasteTime
    case tomeTime
    case puzzle1
    case puzzle2
    case puzzle3
    case puzzle4
    case puzzle5
    case puzzle6
    case puzzle7
    case puzzle8
    case maximumHealth
    case maximumMana
    case flags
    case objectives
    case objectives2

    /// How the field is written after the change bits.
    public enum Encoding: Sendable, Equatable {
        case byte
        case short
        case long
        case float
        /// A string, of which the client keeps the first nine characters.
        case puzzlePiece(Int)
        /// A 32-bit mask of the objectives shown in the objectives screen, first or second word.
        case objectiveMask(Int)
    }

    public var encoding: Encoding {
        switch self {
        case .health, .maximumHealth: .short
        case .experience: .long
        case .artifactsActive, .artifactsLow, .hasted, .ringsActive, .ringsLow, .hasteTime, .tomeTime, .flags: .float
        case .puzzle1, .puzzle2, .puzzle3, .puzzle4, .puzzle5, .puzzle6, .puzzle7, .puzzle8:
            .puzzlePiece(rawValue - StatusField.puzzle1.rawValue)
        case .objectives: .objectiveMask(0)
        case .objectives2: .objectiveMask(1)
        default: .byte
        }
    }

    /// The fields that change the status bar (`SC1_STAT_BAR`): every first-set field up to the invincibility count.
    public var changesStatusBar: Bool { rawValue <= StatusField.invincibility.rawValue }
    /// The fields that change the inventory (`SC1_INV`): the artifact counts.
    public var changesInventory: Bool {
        (StatusField.torches.rawValue...StatusField.invincibility.rawValue) ~= rawValue
    }
}

/// Which status fields one `svc_update_inv` carries.
public struct StatusChanges: OptionSet, Sendable, Hashable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }

    public init(_ fields: [StatusField]) {
        self.init(rawValue: fields.reduce(0) { $0 | 1 << UInt64($1.rawValue) })
    }

    public func contains(_ field: StatusField) -> Bool { rawValue & 1 << UInt64(field.rawValue) != 0 }

    /// The fields present, in wire order.
    public var fields: [StatusField] { StatusField.allCases.filter(contains) }
}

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
