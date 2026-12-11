// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake net_main.c (NET_CheckNewConnections, NET_GetMessage, NET_SendMessage,
// NET_SendUnreliableMessage, NET_CanSendMessage, NET_Close) for the loopback driver only: SwiftHeXen2 has no
// network play (design doc D-51), so the server's one connection is the local player's.

/// Which connection a client slot uses. No network play (design doc D-51): the only one is the loopback.
public enum ConnectionID: Hashable, Sendable {
    /// The player on this machine, through the loopback channel (driver 0).
    case loopback
}

/// What reading a connection found.
public enum ConnectionEvent: Sendable, Equatable {
    case message(ChannelMessage)
    /// Nothing has arrived.
    case idle
    /// The connection is gone (`NET_GetMessage` returned -1).
    case closed
}

/// A message a connection cannot send.
public enum ChannelError: Error, Sendable, Equatable {
    /// The receiver's queue would overflow (`Loop_SendMessage: overflow`).
    case overflow
    /// The connection has been closed.
    case closed
}

/// The server's connections: the loopback channel to the local player.
///
/// Time is the host's real time in seconds; set `time` before each frame's calls.
public struct ServerNetwork: Sendable {
    /// `net_time`.
    public var time = 0.0
    /// The loopback channel; the local client reads and writes its other end.
    public var loopback: LoopbackChannel?
    private var isLoopbackAccepted = false
    /// A reliable message that goes before anything else on the connection.
    private var waiting: [UInt8]?

    public init() {}

    /// The number of open connections (`net_activeconnections`).
    public var connectionCount: Int { isLoopbackAccepted ? 1 : 0 }

    /// `NET_CheckNewConnections`: the local client, once it has connected.
    public mutating func acceptConnection() -> ConnectionID? {
        guard loopback?.acceptConnection() == true else { return nil }
        isLoopbackAccepted = true
        return .loopback
    }

    /// `NET_GetMessage` on the server's side of a connection.
    public mutating func receive(from connection: ConnectionID) -> ConnectionEvent {
        guard loopback != nil else { return .closed }
        return loopback?.receive(at: .server).map(ConnectionEvent.message) ?? .idle
    }

    /// `NET_CanSendMessage`. A message waiting to go first is sent as soon as the channel is free.
    public mutating func canSendReliable(to connection: ConnectionID) -> Bool {
        guard let first = waiting else { return isChannelFree }
        guard isChannelFree else { return false }
        waiting = nil
        try? sendReliable(first, to: connection)
        return false
    }

    /// `NET_SendToAll` for one connection, without waiting: `message` goes before any later
    /// reliable message, now if the channel is free or else as soon as it is.
    public mutating func sendReliableFirst(_ message: [UInt8], to connection: ConnectionID) {
        if waiting == nil, isChannelFree, (try? sendReliable(message, to: connection)) != nil { return }
        waiting = (waiting ?? []) + message
    }

    private var isChannelFree: Bool { loopback?.canSendReliable(from: .server) ?? false }

    /// `NET_SendMessage`. Throws when the message cannot go: the receiver's queue is full or the
    /// connection is closed.
    public mutating func sendReliable(_ message: [UInt8], to connection: ConnectionID) throws(ChannelError) {
        guard loopback != nil else { throw .closed }
        do {
            try loopback?.sendReliable(message, from: .server)
        } catch {
            throw .overflow
        }
    }

    /// `NET_SendUnreliableMessage`. Returns whether the message went.
    @discardableResult
    public mutating func sendUnreliable(_ message: [UInt8], to connection: ConnectionID) -> Bool {
        loopback?.sendUnreliable(message, from: .server) ?? false
    }

    /// The address a connection comes from (`qsocket_t.address`): `LOCAL` for loopback.
    public func address(of connection: ConnectionID) -> String { "LOCAL" }

    /// `NET_Close`.
    public mutating func close(_ connection: ConnectionID) {
        waiting = nil
        isLoopbackAccepted = false
    }

    /// Closes the connection, as `NET_Shutdown` does.
    public mutating func closeAll() {
        close(.loopback)
        loopback = nil
    }
}
