// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import HexenNetworking
import Testing

/// T1.4: messages at HeXen II's size limits (`Quakedef.h`, `NET.H`) travel whole, and one byte more is refused.
@Suite("Message size limits")
struct MessageLimitTests {
    @Test("The limits are HeXen II's, not Quake's")
    func limits() {
        #expect(HexenProtocol.maximumReliableMessage == 20_000)
        #expect(HexenProtocol.maximumNetworkMessage == 16_384)
        #expect(HexenProtocol.maximumDatagram == 1_024)
    }

    @Test("A reliable message of the transport's full size crosses a datagram link intact")
    func largestReliableMessage() throws {
        let message = Self.pattern(count: HexenProtocol.maximumNetworkMessage)
        var sender = ReliableChannel()
        var receiver = ReliableChannel()
        try sender.sendReliable(message, at: 0)
        var delivered: [ChannelMessage] = []
        var time = 0.0
        for _ in 0..<64 where delivered.isEmpty {
            time += 0.01
            for packet in sender.takeOutgoing() {
                if let received = receiver.receive(packet) { delivered.append(received) }
            }
            for packet in receiver.takeOutgoing() { _ = sender.receive(packet) }
            _ = sender.canSendReliable(at: time)
        }
        #expect(delivered == [ChannelMessage(isReliable: true, bytes: message)])
    }

    @Test("One byte over a limit is refused")
    func oversizedMessages() {
        var channel = ReliableChannel()
        #expect(throws: ChannelError.badLength) {
            try channel.sendReliable(Self.pattern(count: HexenProtocol.maximumNetworkMessage + 1), at: 0)
        }
        #expect(throws: ChannelError.badLength) {
            try channel.sendUnreliable(Self.pattern(count: HexenProtocol.maximumDatagram + 1))
        }
        #expect(throws: Never.self) { try channel.sendUnreliable(Self.pattern(count: HexenProtocol.maximumDatagram)) }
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
