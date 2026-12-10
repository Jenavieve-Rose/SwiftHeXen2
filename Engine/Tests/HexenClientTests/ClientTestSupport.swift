// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenTestSupport

/// A throwaway game directory: a palette, a colormap, two copies of the `room.bsp` fixture and any demos.
final class ClientFixture {
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")

    let directory: URL
    let assets: GameAssets

    init(demos: [String: Data] = [:], sounds: [String] = []) throws {
        let manager = FileManager.default
        directory = manager.temporaryDirectory.appending(path: "hexenclient-\(UUID().uuidString)")
        for folder in ["gfx", "maps", "sound"] {
            try manager.createDirectory(at: directory.appending(path: folder), withIntermediateDirectories: true)
        }
        // A palette whose entries differ, so tints visibly change it.
        try Data((0..<768).map { UInt8($0 % 256) }).write(to: directory.appending(path: "gfx/palette.lmp"))
        try Data(count: 64 * 256).write(to: directory.appending(path: "gfx/colormap.lmp"))
        // A registered game: HeXen II reads loose files in sub-folders only then (COMMON.C, COM_FindFile).
        try RegisteredCheck.genuineFileContents.write(to: directory.appending(path: RegisteredCheck.path))
        for name in ["first", "second"] {
            try manager.copyItem(
                at: Self.fixtures.appending(path: "room.bsp"), to: directory.appending(path: "maps/\(name).bsp"))
        }
        try DemoBuilder.changeLevel.write(to: directory.appending(path: "changelevel.dem"))
        for (name, data) in demos { try data.write(to: directory.appending(path: name)) }
        for name in sounds { try Self.silentWave.write(to: directory.appending(path: "sound/\(name)")) }
        assets = try GameAssets(directory: directory)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A one-sample, 8-bit mono WAV file.
    static var silentWave: Data {
        var wave = ByteBuilder()
        wave.append(signature: "RIFF")
        wave.append(UInt32(37))
        wave.append(signature: "WAVEfmt ")
        wave.append(UInt32(16))
        for value: UInt16 in [1, 1] { wave.append(value) }
        wave.append(UInt32(11025))
        wave.append(UInt32(11025))
        for value: UInt16 in [1, 8] { wave.append(value) }
        wave.append(signature: "data")
        wave.append(UInt32(1))
        wave.append(UInt8(128))
        return wave.data
    }

    func player(_ name: String, isTimedemo: Bool = false) throws -> DemoPlayer {
        try DemoPlayer(assets: assets, demoNamed: name, isTimedemo: isTimedemo)
    }
}

/// Builds `.dem` files: a CD track line, then records of length, view angles and datagram.
struct DemoBuilder {
    private(set) var data: Data

    init(trackLine: String = "-1\n") {
        data = Data(trackLine.utf8)
    }

    /// Where the next record's header will start.
    var nextRecordOffset: Int { data.count }

    mutating func record(_ datagram: [UInt8], length: Int32? = nil, angles: SIMD3<Float> = .zero) {
        var header = ByteBuilder()
        header.append(length ?? Int32(datagram.count))
        header.append(angles)
        data.append(header.data)
        data.append(contentsOf: datagram)
    }
}

extension DemoBuilder {
    /// Two levels in one recording, as the server sends a level change: `first` with light style 0 "abc" and
    /// 75 health, then `reconnect`, `second` with "m" and 50, then the recording's disconnect.
    static var changeLevel: Data {
        var builder = DemoBuilder()
        for (index, level) in [("first", "abc", 75), ("second", "m", 50)].enumerated() {
            if index > 0 {  // The server's last frame: playback waits for its time, so `reconnect` runs first.
                var reconnect = DatagramBuilder()
                reconnect.time(Float(index) + 0.4)
                reconnect.command(.stuffText)
                reconnect.string("reconnect\n")
                builder.record(reconnect.bytes)
            }
            var start = DatagramBuilder()
            start.serverInfo(map: level.0)
            start.command(.lightStyle)
            start.byte(0)
            start.string(level.1)
            start.command(.updateStat)
            start.byte(ClientStat.health.rawValue)
            start.long(level.2)
            start.signOn(through: 3)
            let time = Float(index + 1)
            start.time(time)
            start.entityUpdate(entity: 1, model: 1, x: 0)
            builder.record(start.bytes)
            for step in 1...3 { builder.record(DatagramBuilder.step(time: time + Float(step) / 10)) }
        }
        var end = DatagramBuilder()
        end.command(.disconnect)
        builder.record(end.bytes)
        return builder.data
    }
}

/// Builds server datagrams message by message.
struct DatagramBuilder {
    private var writer = NetworkMessageWriter()
    var bytes: [UInt8] { writer.bytes }

    mutating func byte(_ value: Int) { writer.write(UInt8(truncatingIfNeeded: value)) }
    mutating func short(_ value: Int) { writer.write(Int16(truncatingIfNeeded: value)) }
    mutating func long(_ value: Int) { writer.write(Int32(truncatingIfNeeded: value)) }
    mutating func float(_ value: Float) { writer.writeFloat(value) }
    mutating func string(_ value: String) { try? writer.writeString(value) }
    mutating func position(_ value: SIMD3<Float>) {
        for axis in 0..<3 { try? writer.writeCoordinate(value[axis]) }
    }
    mutating func command(_ command: ServerCommand) { byte(Int(command.rawValue)) }

    mutating func serverInfo(map: String, models: [String] = [], sounds: [String] = []) {
        command(.serverInfo)
        long(19)  // PROTOCOL_VERSION
        byte(1)  // maxclients
        byte(0)  // gametype: coop, so no king-of-the-hill short follows
        string(map)
        for model in ["maps/\(map).bsp"] + models { string(model) }
        string("")
        for sound in sounds { string(sound) }
        string("")
    }

    mutating func signOn(through stage: Int) {
        for number in 1...stage {
            command(.signOnNumber)
            byte(number)
        }
    }

    mutating func time(_ value: Float) {
        command(.time)
        float(value)
    }

    mutating func temporaryEntity(_ kind: TemporaryEntityKind, at origin: SIMD3<Float> = .zero) {
        command(.temporaryEntity)
        byte(Int(kind.rawValue))
        position(origin)
    }

    /// A level start that reaches sign-on stage 3; the first entity update completes it.
    static func levelStart(map: String = "first", models: [String] = [], sounds: [String] = []) -> [UInt8] {
        var datagram = DatagramBuilder()
        datagram.serverInfo(map: map, models: models, sounds: sounds)
        datagram.signOn(through: 3)
        datagram.time(1)
        datagram.entityUpdate(entity: 1, model: 1, x: 0)
        return datagram.bytes
    }

    /// A compact update with a model, an x origin and optionally a yaw in degrees.
    mutating func entityUpdate(entity: Int, model: Int, x: Float, yaw: Float? = nil) {
        byte(0x80 | 0x01 | 0x02 | (yaw == nil ? 0 : 0x10))
        byte(0x04)  // The model flag, in the second flag byte.
        byte(entity)
        short(model)  // HeXen II's model index is a short (Cl_parse.c, CL_ParseUpdate)
        try? writer.writeCoordinate(x)
        if let yaw { byte(Int(yaw * 256 / 360) & 255) }
    }

    /// A datagram that only moves the server clock and entity 1.
    static func step(time: Float, x: Float = 0, yaw: Float? = nil) -> [UInt8] {
        var datagram = DatagramBuilder()
        datagram.time(time)
        datagram.entityUpdate(entity: 1, model: 1, x: x, yaw: yaw)
        return datagram.bytes
    }
}

extension DemoPlayer {
    static let frameTime = Double(Float(1) / 60)

    /// Plays to the end, returning every frame.
    mutating func playToEnd(limit: Int = 10_000) throws -> [RenderFrame] {
        var frames: [RenderFrame] = []
        for _ in 0..<limit where ending == nil {
            if let frame = try advance(delta: Self.frameTime) { frames.append(frame) }
        }
        return frames
    }
}
