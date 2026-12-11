// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import HexenNetworking
import Testing

/// T1.4: messages at HeXen II's size limits (`Quakedef.h`, `NET.H`) travel whole, and one byte more is refused.
/// The demo record limit, `MAX_MSGLEN`, is pinned by `DemoRecordingTests`. No network play (design doc D-51), so the
/// limits a datagram link adds are not tested.
@Suite("Message size limits")
struct MessageLimitTests {
    @Test("The limits are HeXen II's, not Quake's")
    func limits() {
        #expect(HexenProtocol.maximumReliableMessage == 20_000)
        #expect(HexenProtocol.maximumNetworkMessage == 16_384)
        #expect(HexenProtocol.maximumDatagram == 1_024)
    }

    @Test("An unreliable message that would overfill the loopback queue is dropped")
    func loopbackUnreliableLimit() {
        // Loop_SendUnreliableMessage counts the type byte and the two-byte length, not the alignment.
        var channel = LoopbackChannel.connect()
        let limit = HexenProtocol.maximumNetworkMessage
        let tooLong = channel.sendUnreliable(Self.pattern(count: limit - 2), from: .server)
        let longest = channel.sendUnreliable(Self.pattern(count: limit - 3), from: .server)
        #expect(!tooLong && longest)
        #expect(!channel.hasMessages(at: .server) && channel.hasMessages(at: .client))
    }

    @Test("A loopback queue holds one message of the transport's full size, less its four bytes of framing")
    func loopbackQueue() throws {
        var channel = LoopbackChannel.connect()
        let message = Self.pattern(count: HexenProtocol.maximumNetworkMessage - 4)
        try channel.sendReliable(message, from: .server)
        #expect(channel.receive(at: .client) == ChannelMessage(isReliable: true, bytes: message))

        var overfull = LoopbackChannel.connect()
        #expect(throws: ChannelOverflow.self) {
            try overfull.sendReliable(Self.pattern(count: HexenProtocol.maximumNetworkMessage - 3), from: .server)
        }
    }

    private static func pattern(count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ 3) }
    }
}
