// SPDX-License-Identifier: GPL-2.0-or-later
// Precache loading follows Raven's Cl_parse.c (CL_ParseServerInfo) and MODEL.C (Mod_ForName).
import Foundation
import HexenAssets
import HexenFoundation

/// A model the server precached, decoded and ready to draw.
public enum ClientModel: Sendable {
    /// Model 0 of the world map, or one of its inline brush models (`*1`, `*2`…).
    case worldBrush(submodel: Int)
    /// A separate `.bsp` file used as a model, such as an ammo box.
    case brush(BSPMap)
    case alias(AliasModel)
    case sprite(SpriteModel)

    var trailEffects: ModelFlags {
        if case .alias(let model) = self { return model.flags }
        return []
    }

    var hasRandomSync: Bool {
        switch self {
        case .alias(let model): model.syncType == .random
        case .sprite(let model): model.syncType == .random
        case .worldBrush, .brush: false
        }
    }
}

/// The level the server described in `svc_serverinfo`: its map and every precached model and sound.
public struct ClientWorld: Sendable {
    /// Which level this client has loaded: 1 for its first, counting up.
    public let generation: Int
    /// Unique to this load of the level, across every client: a renderer that sees a new identity starts the
    /// level afresh, even when another client loaded the same map with the same generation.
    public let identity = UUID()
    public let levelName: String
    public let map: BSPMap
    /// Indexed like `modelNames`; slot 0 is `nil`. Models the client loads itself for effects follow the
    /// server's precaches.
    public private(set) var models: [ClientModel?]
    public private(set) var modelNames: [String]
    /// How many models the server precached; the rest were loaded on demand.
    public let precachedModelCount: Int
    /// Indexed like `soundNames`; `nil` for slot 0 and for sounds that failed to load.
    public let sounds: [SoundEffect?]
    public let soundNames: [String]
    /// Sounds that could not be loaded. HeXen II plays on without them.
    public let missingSounds: [String]

    /// Loads every precache. A missing or broken model stops the client, as `Model %s not found` does.
    init(info: ServerInfo, assets: GameAssets, generation: Int) throws {
        guard info.modelNames.count > 1, info.modelNames[1].hasSuffix(".bsp") else {
            throw ProtocolViolation("model 1 must be the world map")
        }
        let map = try Self.loadMap(info.modelNames[1], from: assets)
        var models: [ClientModel?] = [nil, .worldBrush(submodel: 0)]
        for path in info.modelNames.dropFirst(2) {
            models.append(try Self.loadModel(path, world: map, from: assets))
        }
        var sounds: [SoundEffect?] = [nil]
        var missing: [String] = []
        for name in info.soundNames.dropFirst() {
            let sound = try? assets.sound(at: "sound/" + name)
            if sound == nil { missing.append(name) }
            sounds.append(sound)
        }
        self.generation = generation
        levelName = info.levelName
        self.map = map
        self.models = models
        modelNames = info.modelNames
        precachedModelCount = info.modelNames.count
        self.sounds = sounds
        soundNames = info.soundNames
        missingSounds = missing
    }

    private static func loadMap(_ path: String, from assets: GameAssets) throws -> BSPMap {
        let file = try assets.files.file(path)
        return try BSPMap(data: file.contents, file: path, source: file.source)
    }

    private static func loadModel(_ path: String, world: BSPMap, from assets: GameAssets) throws -> ClientModel {
        if path.hasPrefix("*") {
            guard let submodel = Int(path.dropFirst()), world.submodels.indices.contains(submodel) else {
                throw ProtocolViolation("no inline model \(path) in \(world.file)")
            }
            return .worldBrush(submodel: submodel)
        }
        if path.hasSuffix(".mdl") { return .alias(try assets.aliasModel(at: path)) }
        if path.hasSuffix(".spr") { return .sprite(try assets.spriteModel(at: path)) }
        if path.hasSuffix(".bsp") { return .brush(try loadMap(path, from: assets)) }
        throw ProtocolViolation("unknown model type: \(path)")
    }

    /// The index of a model path, precached or loaded on demand.
    func modelIndex(of path: String) -> Int? {
        modelNames.firstIndex(of: path)
    }

    /// `Mod_ForName`: the index of `path`, loading it and adding it to the list if it is new. `nil` when the
    /// file is missing or broken.
    mutating func loadModel(_ path: String, from assets: GameAssets) -> Int? {
        if let index = modelIndex(of: path) { return index }
        guard let model = try? Self.loadModel(path, world: map, from: assets) else { return nil }
        models.append(model)
        modelNames.append(path)
        return models.count - 1
    }
}
