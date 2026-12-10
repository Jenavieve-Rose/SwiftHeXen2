// SPDX-License-Identifier: GPL-2.0-or-later
// Materials follow Raven's cl_effect.h (THINGTYPE_*); models, skins and trails follow cl_effect.c (CL_ParseEffect
// and CL_UpdateEffects, case CE_CHUNK).
import HexenFoundation

/// What a `CE_CHUNK` effect's debris is made of (`THINGTYPE_*`).
enum ChunkMaterial: Int, Sendable {
    case greyStone = 1
    case wood
    case metal
    case flesh
    case fire
    case clay
    case leaves
    case hay
    case brownStone
    case cloth
    case woodAndLeaves
    case woodAndMetal
    case woodAndStone
    case metalAndStone
    case metalAndCloth
    case webs
    case glass
    case ice
    case clearGlass
    case redGlass
    case acid
    case meteor
    case greenFlesh
    case bone

    /// The material a message names. Unknown numbers fall to grey stone, as the C's last `else` does; it also
    /// leaves no trail, like an unknown number.
    init(number: Int) {
        self = ChunkMaterial(rawValue: number) ?? .greyStone
    }

    /// The model a piece gets for a random fraction in 0..<1. The C stores the fraction as a `float` and
    /// compares it with `double` constants, so the comparison is made in `Double`.
    func modelPath(fraction: Float) -> String {
        let (thresholds, names) = modelChoices
        let index = thresholds.firstIndex { Double(fraction) < $0 } ?? thresholds.count
        return "models/\(names[index]).mdl"
    }

    /// The skin a piece is drawn with.
    var skin: Int {
        switch self {
        case .clearGlass, .brownStone, .bone: 1
        case .redGlass: 2
        case .webs: 3
        default: 0
        }
    }

    /// `DRF_TRANSLUCENT` and `MLS_ABSLIGHT` as the C sets them on a new piece.
    var drawFlags: DrawFlags {
        switch self {
        case .clearGlass, .webs: ClientEffects.translucent
        case .ice: DrawFlags(rawValue: ClientEffects.translucent.rawValue | ClientEffects.absoluteLight.rawValue)
        default: DrawFlags(rawValue: 0)
        }
    }

    /// The trail a piece leaves while it flies, or `nil`. Meteors smoke even when stopped.
    func trail(isMoving: Bool) -> TrailKind? {
        switch self {
        case .flesh: isMoving ? .bloodShot : nil  // The C passes the bare number 17.
        case .ice: isMoving ? .ice : nil
        case .acid, .greenFlesh: isMoving ? .acidBall : nil
        case .meteor: .smoke  // The C passes the bare number 1.
        default: nil
        }
    }

    private static let shardModels = ["shard1", "shard2", "shard3", "shard4", "shard5"]
    private static let splinterModels = ["splnter1", "splnter2", "splnter3", "splnter4"]
    private static let metalModels = ["metlchk1", "metlchk2", "metlchk3", "metlchk4"]
    private static let stoneModels = ["schunk1", "schunk2", "schunk3", "schunk4"]
    private static let clayModels = ["clshard1", "clshard2", "clshard3", "clshard4"]
    private static let leafModels = ["leafchk1", "leafchk2", "leafchk3"]
    private static let clothModels = ["clthchk1", "clthchk2", "clthchk3"]
    private static let quarters = [0.25, 0.50, 0.75]
    private static let thirds = [0.33, 0.66]
    private static let sevenths = [0.14, 0.28, 0.42, 0.56, 0.70, 0.84]
    private static let eighths = [0.125, 0.25, 0.375, 0.50, 0.625, 0.75, 0.875]

    /// Interleaves two model lists: a, b, a, b…
    private static func alternating(_ first: [String], _ second: [String]) -> [String] {
        first.indices.flatMap { index in index < second.count ? [first[index], second[index]] : [first[index]] }
    }

    /// The upper bounds of each model's share of the fraction, and the models; the last model takes the rest.
    private var modelChoices: (thresholds: [Double], names: [String]) {
        switch self {
        case .glass, .redGlass, .clearGlass, .webs: ([0.20, 0.40, 0.60, 0.80], Self.shardModels)
        case .wood: (Self.quarters, Self.splinterModels)
        case .metal: (Self.quarters, Self.metalModels)
        case .flesh: (Self.thirds, ["flesh1", "flesh2", "flesh3"])
        case .clay, .bone: (Self.quarters, Self.clayModels)
        case .leaves: (Self.thirds, Self.leafModels)
        case .hay: (Self.thirds, ["hay1", "hay2", "hay3"])
        case .cloth: (Self.thirds, Self.clothModels)
        case .woodAndLeaves: (Self.sevenths, Self.alternating(Self.splinterModels, Self.leafModels))
        case .woodAndMetal: (Self.eighths, Self.alternating(Self.splinterModels, Self.metalModels))
        case .woodAndStone: (Self.eighths, Self.alternating(Self.splinterModels, Self.stoneModels))
        case .metalAndStone: (Self.eighths, Self.alternating(Self.metalModels, Self.stoneModels))
        case .metalAndCloth: (Self.sevenths, Self.alternating(Self.metalModels, Self.clothModels))
        case .ice: ([], ["shard"])
        case .meteor: ([], ["tempmetr"])
        case .acid: ([], ["sucwp2p"])
        case .greenFlesh: (Self.thirds, ["sflesh1", "sflesh2", "sflesh3"])
        case .greyStone, .fire, .brownStone: (Self.quarters, Self.stoneModels)
        }
    }
}
