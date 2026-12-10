// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenTestSupport
import HexenVM
import Testing

/// Gives every model the same bounds, so tests need no files.
private struct StubResources: LevelResourceProvider {
    func modelBounds(at path: String) throws -> BSPBounds {
        BSPBounds(minimum: SIMD3(-8, -8, -8), maximum: SIMD3(8, 8, 8))
    }
}

/// A small game: a world that precaches and sets a light style, an entity that sets its
/// model, and one that becomes static.
private struct SampleGame {
    let program: HexenProgram

    /// The entity fields the spawner and the level builtins read.
    private static let fields: [(String, HexenCType)] = [
        ("classname", .string), ("model", .string), ("message", .string),
        ("spawnflags", .float), ("modelindex", .float), ("solid", .float), ("movetype", .float),
        ("flags", .float), ("frame", .float), ("colormap", .float), ("skin", .float), ("light_lev", .float),
        ("scale", .float), ("drawflags", .float), ("abslight", .float),
        ("nextthink", .float), ("origin", .vector), ("angles", .vector), ("mins", .vector), ("maxs", .vector),
        ("size", .vector), ("absmin", .vector), ("absmax", .vector),
    ]

    init() throws {
        var builder = ProgramBuilder()
        for (name, type) in Self.fields { builder.field(name, type) }
        let selfEntity = builder.global("self", .entity)
        builder.global("time", .float)
        builder.global("mapname", .string)
        for name in ["deathmatch", "coop", "serverflags"] { builder.global(name, .float) }
        func builtin(_ which: Builtin) -> Int {
            builder.reference(toFunction: builder.builtin(which.hexenCName, number: which.rawValue))
        }
        let (precacheModel, precacheSound) = (builtin(.precacheModel), builtin(.precacheSound))
        let (lightStyle, setModel, makeStatic) = (builtin(.lightStyle), builtin(.setModel), builtin(.makeStatic))
        let model = builder.constant(string: "progs/thing.mdl")
        let sound = builder.constant(string: "misc/hum.wav")
        let (zero, style) = (builder.constant(0), builder.constant(string: "abc"))
        let (first, second) = (HexenProgram.firstParameterOffset, HexenProgram.firstParameterOffset + 3)
        builder.function("worldspawn") { _ in
            [
                (.storeString, model, first, 0), ProgramBuilder.call(1, precacheModel),
                (.storeString, sound, first, 0), ProgramBuilder.call(1, precacheSound),
                (.storeFloat, zero, first, 0), (.storeString, style, second, 0), ProgramBuilder.call(2, lightStyle),
                (.done, 0, 0, 0),
            ]
        }
        builder.function("info_thing") { _ in
            [
                (.storeEntity, selfEntity, first, 0), (.storeString, model, second, 0),
                ProgramBuilder.call(2, setModel),
                (.done, 0, 0, 0),
            ]
        }
        builder.function("static_thing") { _ in
            [
                (.storeEntity, selfEntity, first, 0), (.storeString, model, second, 0),
                ProgramBuilder.call(2, setModel),
                (.storeEntity, selfEntity, first, 0), ProgramBuilder.call(1, makeStatic), (.done, 0, 0, 0),
            ]
        }
        program = try builder.program()
    }

    func spawn(_ blocks: [[(String, String)]], settings: LevelSpawner.Settings = .init()) throws -> SpawnedLevel {
        let spawner = LevelSpawner(program: program, resources: StubResources(), settings: settings)
        let entities = blocks.map { BSPMap.Entity(fields: $0.map { BSPMap.Entity.Field(key: $0.0, value: $0.1) }) }
        let world = BSPBounds(minimum: SIMD3(-64, -64, -64), maximum: SIMD3(64, 64, 64))
        return try spawner.spawn(entities: entities, submodelBounds: [world, world], named: "test")
    }
}

private let world = [("classname", "worldspawn"), ("message", "Test")]

@Suite("Level spawning")
struct LevelSpawnerTests {
    @Test("Map keys become typed fields with ED_ParseEdict's renames and escapes")
    func parsesFields() throws {
        let game = try SampleGame()
        let level = try game.spawn([
            world,
            [
                ("classname", "info_thing"), ("angle", "90"), ("light", "200"), ("message", "a\\nb"),
                ("_color", "1 0 0"), ("origin", "1 2 3"), ("unknown", "x"),
            ],
        ])
        #expect(level.entities.map(\.className) == ["worldspawn", "info_thing"])
        let thing = try #require(level.entities.last?.id)
        let machine = level.machine
        let program = game.program
        #expect(machine.entities[thing, try program.field("angles", as: SIMD3<Float>.self)] == SIMD3(0, 90, 0))
        #expect(machine.entities[thing, try program.field("light_lev", as: Float.self)] == 200)
        #expect(machine.entities[thing, try program.field("origin", as: SIMD3<Float>.self)] == SIMD3(1, 2, 3))
        let message = machine.entities[thing, try program.field("message", as: StringReference.self)]
        #expect(try machine.strings.string(message) == "a\nb")
        // setmodel linked the entity: an item-less entity's absolute bounds grow by one unit.
        #expect(machine.entities[thing, try program.field("absmin", as: SIMD3<Float>.self)] == SIMD3(-8, -7, -6))
        #expect(machine.entities[thing, try program.field("size", as: SIMD3<Float>.self)] == SIMD3(16, 16, 16))
        #expect(machine.entities[thing, try program.field("modelindex", as: Float.self)] == 3)
    }

    @Test("The world sets up precaches and light styles in the order C does")
    func worldResources() throws {
        let level = try SampleGame().spawn([world])
        #expect(level.modelPrecache == ["", "maps/test.bsp", "*1", "progs/thing.mdl"])
        #expect(level.soundPrecache == ["", "misc/hum.wav"])
        #expect(level.lightStyles == [0: "abc"])
        #expect(level.machine.isLevelActive)
    }

    @Test("Entities filtered by skill, class or mode, without a class or without a spawn function are freed")
    func filters() throws {
        var settings = LevelSpawner.Settings()
        settings.skill = 1
        settings.playerClass = 1
        let level = try SampleGame().spawn(
            [
                world,
                [("classname", "info_thing"), ("spawnflags", "8192")],  // not in medium skill
                [("origin", "0 0 0")],  // no classname
                [("classname", "monster_unknown")],
                [("classname", "info_thing"), ("spawnflags", "256")],  // not for the paladin
                [("classname", "info_thing"), ("spawnflags", "131072")],  // not in single player
                [("classname", "info_thing"), ("spawnflags", "4096")],  // easy-only exclusion
                [("classname", "info_thing"), ("spawnflags", "512")],  // the cleric's exclusion
            ], settings: settings)
        #expect(level.entities.map(\.className) == ["worldspawn", "info_thing", "info_thing"])
        // At spawn time (1 s) a freed edict is reused at once. Edicts 1 and 2 to 31 are the client
        // and the temporary edicts, so the blocks land in 32 and 33.
        #expect(level.entities.last?.id == EntityID(33))
        #expect(level.machine.entities.count == 34)
    }

    @Test("makestatic writes the entity to the sign-on message and frees it")
    func makeStatic() throws {
        let level = try SampleGame().spawn([
            world, [("classname", "static_thing"), ("origin", "8 0 -8"), ("angle", "90")],
        ])
        #expect(level.machine.entities.isFree(EntityID(32)))
        // svc_spawnstatic, model 3 as a short, frame, colormap, skin, scale, draw flags, absolute
        // light, then coordinate/angle pairs per axis.
        #expect(level.signon == [20, 3, 0, 0, 0, 0, 0, 0, 0, 64, 0, 0, 0, 0, 64, 0xc0, 0xff, 0])
    }

    @Test("A model that was never precached fails, naming the spawn function")
    func unprecachedModel() throws {
        let error = #expect(throws: VirtualMachineError.self) {
            _ = try SampleGame().spawn([[("classname", "info_thing")]])
        }
        #expect(error?.function == "info_thing")
    }
    // The retail spawn test needs collision, so it is in HexenServerTests (RetailSpawnTests).
}
