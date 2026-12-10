// SPDX-License-Identifier: GPL-2.0-or-later
// Protocol 19 as Raven's Cl_parse.c reads it (CL_ParseServerMessage and the functions it calls).
import HexenClient
import HexenFoundation
import Testing

@Suite("Server message parser")
struct ServerMessageParserTests {
    private func parse(_ bytes: [UInt8]) throws(ProtocolViolation) -> [ServerMessage] {
        var parser = ServerMessageParser(bytes)
        var messages: [ServerMessage] = []
        while !parser.isAtEnd { messages.append(try parser.next().message) }
        return messages
    }

    @Test("An update reads both extension bytes, a long entity number, a short model and only the flagged fields")
    func entityUpdate() throws {
        var datagram = DatagramBuilder()
        datagram.byte(0x80 | 0x01 | 0x10)  // U_SIGNAL, U_MOREBITS, U_ANGLE2.
        datagram.byte(0x80 | 0x40 | 0x04)  // U_MOREBITS2, U_LONGENTITY, U_MODEL.
        datagram.byte(0x01 | 0x02 | 0x04)  // U_SKIN, U_EFFECTS, U_SCALE.
        datagram.short(300)
        datagram.short(400)  // HeXen II's model index is a short, past Quake's 255.
        datagram.byte(2)  // Skin.
        datagram.byte(Int(DrawFlags.LightStyle.absoluteLight.rawValue))  // Draw flags.
        datagram.byte(Int(EntityEffects.muzzleFlash.rawValue))
        datagram.byte(64)  // Yaw: 64/256 of a turn.
        datagram.byte(150)  // Scale, in hundredths.
        datagram.byte(40)  // Absolute light.
        let messages = try parse(datagram.bytes)
        guard case .entityUpdate(let update) = messages.first else {
            Issue.record("expected an entity update, got \(messages)")
            return
        }
        #expect(update.entity == 300 && update.model == 400 && update.skin == 2)
        #expect(update.effects == .muzzleFlash && update.scale == 150 && update.absoluteLight == 40)
        #expect(update.flags.isSuperset(of: [.signal, .moreBits, .yaw, .moreBits2, .longEntity, .model, .skin]))
        #expect(update.angles == [nil, 90, nil] && update.origin == [nil, nil, nil] && update.frame == nil)
        var reference = EntityState()
        reference.frame = 3
        reference.origin = SIMD3(1, 2, 3)
        let state = update.applied(to: reference)
        #expect(state.frame == 3 && state.origin == SIMD3(1, 2, 3) && state.angles.y == 90 && state.model == 400)
    }

    @Test("Client data reads only the flagged fields and leaves the rest unknown")
    func clientData() throws {
        var datagram = DatagramBuilder()
        datagram.command(.clientData)
        datagram.short(Int(ClientDataFlags([.velocityY, .onGround, .weapon, .armor]).rawValue))
        datagram.byte(-3)
        datagram.byte(9)  // Armour.
        datagram.short(300)  // Weapon model, a short.
        guard case .clientData(let data) = try parse(datagram.bytes).first else {
            Issue.record("expected client data")
            return
        }
        #expect(data.viewHeight == nil && data.idealPitch == nil && data.weaponFrame == nil)
        #expect(data.velocity == [nil, -48, nil])
        #expect(data.isOnGround && !data.isInWater)
        #expect(data.armor == 9 && data.weaponModel == 300)
    }

    @Test("Every status field round-trips through svc_update_inv into the player's status")
    func statusRoundTrip() throws {
        for field in StatusField.allCases {
            var datagram = DatagramBuilder()
            datagram.command(.updateInventory)
            let bit = field.rawValue
            let byteIndex = bit < 32 ? bit / 8 : 4 + (bit - 32) / 8
            datagram.byte(1 << byteIndex)
            datagram.byte(1 << (bit % 8))
            let expected: Float
            switch field.encoding {
            case .byte:
                datagram.byte(200)
                expected = 200
            case .short:
                datagram.short(-300)
                expected = -300
            case .long:
                datagram.long(70_000)
                expected = 70_000
            case .float:
                datagram.float(2.5)
                expected = 2.5
            case .puzzlePiece:
                datagram.string("mithl")
                expected = 0
            case .objectiveMask:
                datagram.long(0x1234_5678)
                expected = 0
            }
            guard case .updateInventory(let update) = try parse(datagram.bytes).first else {
                Issue.record("\(field): expected a status update")
                continue
            }
            #expect(update.changes == StatusChanges([field]), "\(field)")
            var status = PlayerStatus()
            status.apply(update)
            switch field.encoding {
            case .puzzlePiece(let index): #expect(update.puzzlePieces[index] == "mithl", "\(field)")
            case .objectiveMask(let index): #expect(status.objectiveMasks[index] == 0x1234_5678, "\(field)")
            default: #expect(status[field] == expected, "\(field)")
            }
        }
    }

    @Test("Every temporary entity kind decodes; streams carry their entity, flags, duration and ends")
    func temporaryEntities() throws {
        for kind in TemporaryEntityKind.allCases {
            var datagram = DatagramBuilder()
            datagram.command(.temporaryEntity)
            datagram.byte(Int(kind.rawValue))
            if kind.stream != nil {
                datagram.short(4)
                datagram.byte(1)
                datagram.byte(20)  // 20 ticks: one second.
                if kind == .streamColorBeam { datagram.byte(3) }
                datagram.position(SIMD3(8, 16, 24))
                datagram.position(SIMD3(80, 0, 0))
            } else if [.lightning1, .lightning2, .lightning3].contains(kind) {
                datagram.short(4)
                datagram.position(SIMD3(8, 16, 24))
                datagram.position(SIMD3(80, 0, 0))
            } else {
                datagram.position(SIMD3(8, 16, 24))
            }
            let messages = try parse(datagram.bytes)
            #expect(messages.count == 1, "\(kind)")
            if case .temporaryEntity(.stream(let stream)) = messages.first {
                #expect(stream.entity == 4 && stream.flags == 1 && stream.duration == 1, "\(kind)")
                #expect(stream.source == SIMD3(8, 16, 24) && stream.destination == SIMD3(80, 0, 0), "\(kind)")
                #expect(stream.skin == (kind == .streamColorBeam ? 3 : 0), "\(kind)")
            }
        }
    }

    @Test(
        "Truncating a message at any byte is reported, never read past (audit A4.1)",
        arguments: [
            ServerCommand.serverInfo, .clientData, .lightStyle, .sound, .particle, .damage, .spawnBaseline, .updateStat,
            .reference, .clearEdicts, .updateInventory, .temporaryEntity,
        ])
    func truncation(command: ServerCommand) throws {
        let complete = Self.sample(command)
        #expect(try parse(complete).count == 1)
        for length in 1..<complete.count {
            #expect(throws: ProtocolViolation.self, "\(command) cut to \(length) bytes") {
                try parse(Array(complete.prefix(length)))
            }
        }
    }

    @Test(
        "Invalid values name what is wrong, as Raven's Host_Error and Sys_Error messages do",
        arguments: [
            ([99], "illegible server message 99"),
            ([0], "illegible server message"),
            ([4, 15, 0, 0, 0], "protocol 15"),
            ([3, 64, 0, 0, 0, 0], "svc_updatestat: 64"),
            ([12, 64, 0], "svc_lightstyle > MAX_LIGHTSTYLES"),
            ([23, 14], "CL_ParseTEnt: bad type 14"),
            ([11, 19, 0, 0, 0, 0], "bad maxclients (0)"),
            ([11, 19, 0, 0, 0, 17], "bad maxclients (17)"),
        ] as [([UInt8], String)])
    func invalidValues(bytes: [UInt8], reason: String) {
        let violation = #expect(throws: ProtocolViolation.self) { try parse(bytes) }
        #expect(violation?.reason.contains(reason) == true, "\(violation?.reason ?? "")")
    }

    @Test("Random bytes either decode within the datagram or fail cleanly (audit A4.1)")
    func randomBytesStayInBounds() {
        var random = HexenRandomGenerator(seed: 4)
        for _ in 0..<5000 {
            let bytes = (0..<(random.next() % 60)).map { _ in UInt8(random.next() & 0xff) }
            var parser = ServerMessageParser(bytes)
            while !parser.isAtEnd {
                guard (try? parser.next()) != nil else { break }
                #expect(parser.offset <= bytes.count)
            }
        }
    }

    private static func sample(_ command: ServerCommand) -> [UInt8] {
        var datagram = DatagramBuilder()
        switch command {
        case .serverInfo: datagram.serverInfo(map: "first", models: ["models/paladin.mdl"], sounds: ["misc/null.wav"])
        case .clientData:
            datagram.command(.clientData)
            datagram.short(Int(ClientDataFlags([.viewHeight, .armor, .weapon]).rawValue))
            datagram.byte(20)
            datagram.byte(4)
            datagram.short(30)
        case .lightStyle:
            datagram.command(.lightStyle)
            datagram.byte(1)
            datagram.string("mmnmmommommnonmmonqnmmo")
        case .sound:
            datagram.command(.sound)
            datagram.byte(3)
            datagram.byte(200)
            datagram.byte(32)
            datagram.short(9)
            datagram.byte(1)
            datagram.position(SIMD3(1, 2, 3))
        case .particle:
            datagram.command(.particle)
            datagram.position(.zero)
            for value in [16, -16, 0, 20, 73] { datagram.byte(value) }
        case .damage:
            datagram.command(.damage)
            datagram.byte(3)
            datagram.byte(10)
            datagram.position(SIMD3(5, 5, 5))
        case .spawnBaseline:
            datagram.command(.spawnBaseline)
            datagram.short(2)
            datagram.short(1)  // Model, a short.
            // Frame, colormap, skin, scale, draw flags and absolute light.
            for value in [0, 0, 0, 0, 0, 0] { datagram.byte(value) }
            for _ in 0..<3 {
                datagram.short(8)
                datagram.byte(0)
            }
        case .reference:
            datagram.command(.reference)
            datagram.byte(1)
            datagram.byte(1)
        case .clearEdicts:
            datagram.command(.clearEdicts)
            datagram.byte(2)
            datagram.short(5)
            datagram.short(6)
        case .updateInventory:
            datagram.command(.updateInventory)
            datagram.byte(1)
            datagram.byte(1)  // Health, a short.
            datagram.short(100)
        case .temporaryEntity:
            datagram.command(.temporaryEntity)
            datagram.byte(Int(TemporaryEntityKind.streamColorBeam.rawValue))
            datagram.short(4)
            datagram.byte(0)
            datagram.byte(10)
            datagram.byte(2)
            datagram.position(.zero)
            datagram.position(SIMD3(64, 0, 0))
        default:
            datagram.command(.updateStat)
            datagram.byte(ClientStat.health.rawValue)
            datagram.long(100)
        }
        return datagram.bytes
    }
}
