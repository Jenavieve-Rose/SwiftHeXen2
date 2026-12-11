// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import HexenNetworking
import Testing

/// The server's side of the loopback: its only connection, as there is no network play (design doc D-51).
@Suite("Server network")
struct ServerNetworkTests {
    @Test("The local client is accepted once, and with no loopback the connection reads as closed")
    func acceptance() {
        var network = ServerNetwork()
        let withoutLoopback = (network.acceptConnection(), network.receive(from: .loopback))
        #expect(withoutLoopback.0 == nil && withoutLoopback.1 == .closed)
        network.loopback = LoopbackChannel.connect()
        let accepted = [network.acceptConnection(), network.acceptConnection()]
        #expect(accepted == [.loopback, nil])
        #expect(network.connectionCount == 1 && network.address(of: .loopback) == "LOCAL")
        let event = network.receive(from: .loopback)
        #expect(event == .idle)
        network.closeAll()
        #expect(network.connectionCount == 0)
        #expect(throws: ChannelError.closed) { try network.sendReliable([1], to: .loopback) }
    }

    @Test("A message sent first goes ahead of later reliable messages once the channel is free")
    func sendFirst() throws {
        var network = ServerNetwork()
        network.loopback = LoopbackChannel.connect()
        try network.sendReliable([1], to: .loopback)
        network.sendReliableFirst([2], to: .loopback)
        var steps: [Bool] = []
        var delivered: [[UInt8]] = []
        for _ in 0..<2 {
            steps.append(network.canSendReliable(to: .loopback))
            delivered.append(network.loopback?.receive(at: .client)?.bytes ?? [])
        }
        steps.append(network.canSendReliable(to: .loopback))
        #expect(steps == [false, false, true])
        #expect(delivered == [[1], [2]])
    }
}
