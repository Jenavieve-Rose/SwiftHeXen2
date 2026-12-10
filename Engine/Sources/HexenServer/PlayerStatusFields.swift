// SPDX-License-Identifier: GPL-2.0-or-later
// The entity variables behind each `svc_update_inv` field, as Raven's SV_MAIN.C
// (SV_WriteClientdataToMessage) compares and writes them.
import HexenFoundation
import HexenVM

/// The fields of the player's entity that `svc_update_inv` sends when they change.
struct PlayerStatusFields: Sendable {
    /// The numeric fields. The objectives are server state, and `cameramode` is an entity field that
    /// `ServerFields` already holds.
    let numbers: [StatusField: EntityField<Float>]
    /// `puzzle_inv1` to `puzzle_inv8`.
    let puzzlePieces: [EntityField<StringReference>]

    /// The `entvars_t` name of each numeric field.
    private static let names: [StatusField: String] = [
        .health: "health", .level: "level", .intelligence: "intelligence", .wisdom: "wisdom",
        .strength: "strength", .dexterity: "dexterity", .weapon: "weapon", .blueMana: "bluemana",
        .greenMana: "greenmana", .experience: "experience", .torches: "cnt_torch", .quartzFlasks: "cnt_h_boost",
        .mysticUrns: "cnt_sh_boost", .kraterOfMight: "cnt_mana_boost", .chaosDevices: "cnt_teleport",
        .tomesOfPower: "cnt_tome", .summoningStones: "cnt_summon", .invisibility: "cnt_invisibility",
        .glyphs: "cnt_glyph", .boots: "cnt_haste", .repulsion: "cnt_blast", .polymorph: "cnt_polymorph",
        .flight: "cnt_flight", .forceCubes: "cnt_cubeofforce", .invincibility: "cnt_invincibility",
        .artifactsActive: "artifact_active", .artifactsLow: "artifact_low", .moveType: "movetype",
        .hasted: "hasted", .selectedInventory: "inventory",
        .ringsActive: "rings_active", .ringsLow: "rings_low", .amulet: "armor_amulet", .bracer: "armor_bracer",
        .breastplate: "armor_breastplate", .helmet: "armor_helmet", .ringOfFlight: "ring_flight",
        .ringOfWaterBreathing: "ring_water", .ringOfTurning: "ring_turning",
        .ringOfRegeneration: "ring_regeneration", .hasteTime: "haste_time", .tomeTime: "tome_time",
        .maximumHealth: "max_health", .maximumMana: "max_mana", .flags: "flags",
    ]

    init(_ program: HexenProgram) throws(VirtualMachineError.Fault) {
        var numbers: [StatusField: EntityField<Float>] = [:]
        for (field, name) in Self.names { numbers[field] = try program.field(name) }
        self.numbers = numbers
        var pieces: [EntityField<StringReference>] = []
        for number in 1...8 { pieces.append(try program.field("puzzle_inv\(number)")) }
        puzzlePieces = pieces
    }
}
