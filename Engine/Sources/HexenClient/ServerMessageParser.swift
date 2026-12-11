// SPDX-License-Identifier: GPL-2.0-or-later
// Decoding follows Raven's Cl_parse.c (CL_ParseServerMessage), CL_TENT.C, cl_effect.c and R_PART.C.
import HexenFoundation

/// Decodes the messages packed into one server datagram or demo record, in order.
///
/// Decoding checks only what the bytes alone can tell: lengths, protocol numbers, fixed table sizes and
/// known kinds. Checks that need the client's state (precache counts, sign-on order) happen when the client
/// applies the message. Every read stays inside the datagram: a field that would run past its end throws.
public struct ServerMessageParser: Sendable {
    /// A decoded message with the byte that introduced it, as the opcode trace records it.
    public struct Element: Sendable, Equatable {
        public let commandByte: UInt8
        public let message: ServerMessage
    }

    public static let protocolVersion = Int(HexenProtocol.version)
    /// `MAX_STYLESTRING` less its terminator.
    public static let maximumLightStyleLength = 63
    /// `MAX_SCOREBOARD`.
    public static let maximumClients = 16
    public static let lightStyleCount = 64

    var reader: NetworkMessageReader

    public init(_ bytes: [UInt8]) {
        reader = NetworkMessageReader(bytes)
    }

    /// Where the next message starts, from the start of the datagram.
    public var offset: Int { reader.offset }
    public var isAtEnd: Bool { reader.isAtEnd }

    /// Decodes the next message. On failure the parser should be discarded; the datagram is unusable.
    public mutating func next() throws(ProtocolViolation) -> Element {
        let commandByte = UInt8(try byte())
        if commandByte & ServerCommand.entityUpdateMarker != 0 {
            let update = try entityUpdate(lowFlags: UInt32(commandByte & ~ServerCommand.entityUpdateMarker))
            return Element(commandByte: commandByte, message: .entityUpdate(update))
        }
        guard let command = ServerCommand(rawValue: commandByte), command.isAcceptedByClients else {
            throw ProtocolViolation("illegible server message \(commandByte)")
        }
        return Element(commandByte: commandByte, message: try message(for: command))
    }

    private mutating func message(for command: ServerCommand) throws(ProtocolViolation) -> ServerMessage {
        switch command {
        case .bad, .finale, .sellScreen, .cutscene: throw ProtocolViolation("illegible server message")
        case .nop: return .nop
        case .disconnect: return .disconnect
        case .updateStat: return try updateStat()
        case .version: return .version(try protocolNumber())
        case .setView: return .setView(entity: try short())
        case .sound: return .sound(try soundStart())
        case .soundUpdatePosition:
            let channel = try short()
            // Cl_parse.c lets entity MAX_EDICTS through: its test is `ent > MAX_EDICTS`.
            guard channel >> 3 <= HexenProtocol.maximumEntities else {
                throw ProtocolViolation("svc_sound_update_pos: ent = \(channel >> 3)")
            }
            return .soundUpdatePosition(entity: channel >> 3, channel: channel & 7, origin: try position())
        case .stopSound:
            let channel = try short()
            return .stopSound(entity: channel >> 3, channel: channel & 7)
        case .time: return .time(try float())
        case .print: return .print(try string())
        case .centerPrint: return .centerPrint(try string())
        case .stuffText: return .stuffText(try string())
        case .setAngle: return .setAngle(try angles())
        case .setAngleInterpolate: return .setAngleInterpolate(try angles())
        case .serverInfo: return .serverInfo(try serverInfo())
        case .lightStyle: return try lightStyle()
        case .updateName: return .updateName(player: try byte(), name: try string())
        case .updateFrags: return .updateFrags(player: try byte(), frags: try short())
        case .updateColors: return .updateColors(player: try byte(), colors: try byte())
        case .updateClass: return .updateClass(player: try byte(), playerClass: try byte())
        case .updateKingOfHill: return .updateKingOfHill(try short() - 1)
        case .clientData: return .clientData(try clientData())
        default: return try effectMessage(for: command)
        }
    }

    /// The messages about effects, entities, the level and the player's status.
    private mutating func effectMessage(for command: ServerCommand) throws(ProtocolViolation) -> ServerMessage {
        switch command {
        case .particle, .particle2, .particle3, .particle4, .particleExplosion:
            return .particles(try particleBurst(command))
        case .rainEffect: return .rain(try rainEffect())
        case .damage: return .damage(armor: try byte(), blood: try byte(), from: try position())
        case .spawnStatic: return .spawnStatic(try entityState())
        case .spawnBaseline: return .spawnBaseline(entity: try short(), try entityState())
        case .temporaryEntity: return .temporaryEntity(try temporaryEntity())
        case .setPause: return .setPause(try byte() != 0)
        case .signOnNumber: return .signOnNumber(try byte())
        case .killedMonster: return .killedMonster
        case .foundSecret: return .foundSecret
        case .spawnStaticSound:
            return .spawnStaticSound(
                origin: try position(), sound: try short(), volume: try byte(), attenuation: try byte())
        case .intermission: return .intermission(try byte())
        case .cdTrack: return .cdTrack(track: try byte(), loop: try byte())
        case .midiName: return .midiName(try string())
        case .toggleStatusBar: return .toggleStatusBar
        case .setViewFlags: return .setViewFlags(DrawFlags(rawValue: UInt8(try byte())))
        case .clearViewFlags: return .clearViewFlags(DrawFlags(rawValue: UInt8(try byte())))
        case .setViewTint: return .setViewTint(try byte())
        case .startEffect: return .startEffect(try effectStart())
        case .endEffect: return .endEffect(slot: try byte())
        case .plaque: return .plaque(try short())
        case .reference: return .reference(frame: try byte(), sequence: try byte())
        case .clearEdicts:
            let count = try byte()
            var entities: [Int] = []
            for _ in 0..<count { entities.append(try short()) }
            return .clearEdicts(entities)
        case .updateInventory: return .updateInventory(try statusUpdate())
        default: throw ProtocolViolation("illegible server message \(command.rawValue)")
        }
    }

    private mutating func updateStat() throws(ProtocolViolation) -> ServerMessage {
        let index = try byte()
        guard index < ClientStats.count else { throw ProtocolViolation("svc_updatestat: \(index) is invalid") }
        return .updateStat(index: index, value: try long())
    }

    mutating func protocolNumber() throws(ProtocolViolation) -> Int {
        let version = try long()
        guard version == Self.protocolVersion else {
            throw ProtocolViolation("server is protocol \(version) instead of \(Self.protocolVersion)")
        }
        return version
    }

    private mutating func angles() throws(ProtocolViolation) -> SIMD3<Float> {
        SIMD3(try angle(), try angle(), try angle())
    }

    private mutating func lightStyle() throws(ProtocolViolation) -> ServerMessage {
        let index = try byte()
        guard index < Self.lightStyleCount else { throw ProtocolViolation("svc_lightstyle > MAX_LIGHTSTYLES") }
        let pattern = try string()
        guard pattern.unicodeScalars.count <= Self.maximumLightStyleLength else {
            throw ProtocolViolation("light style \(index) is longer than \(Self.maximumLightStyleLength)")
        }
        return .lightStyle(index: index, pattern: pattern)
    }
}
