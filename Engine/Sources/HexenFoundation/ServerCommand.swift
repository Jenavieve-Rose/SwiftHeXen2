// SPDX-License-Identifier: GPL-2.0-or-later
// Command numbers from Raven's PROTOCOL.H (svc_*), protocol 19.

/// The first byte of every server-to-client message in protocol 19.
///
/// A byte with the top bit set is not a command but a compact entity update; see `UpdateFlags`.
public enum ServerCommand: UInt8, Sendable, CaseIterable {
    case bad = 0
    case nop = 1
    case disconnect = 2
    case updateStat = 3
    case version = 4
    case setView = 5
    case sound = 6
    case time = 7
    case print = 8
    case stuffText = 9
    case setAngle = 10
    case serverInfo = 11
    case lightStyle = 12
    case updateName = 13
    case updateFrags = 14
    case clientData = 15
    case stopSound = 16
    case updateColors = 17
    case particle = 18
    case damage = 19
    case spawnStatic = 20
    case rainEffect = 21
    case spawnBaseline = 22
    case temporaryEntity = 23
    case setPause = 24
    case signOnNumber = 25
    case centerPrint = 26
    case killedMonster = 27
    case foundSecret = 28
    case spawnStaticSound = 29
    case intermission = 30
    /// Defined, but `CL_ParseServerMessage` comments its case out: a client that receives it stops.
    case finale = 31
    case cdTrack = 32
    /// Defined, but its client case is commented out, as `finale`'s is.
    case sellScreen = 33
    case particle2 = 34
    /// Defined, but its client case is commented out, as `finale`'s is.
    case cutscene = 35
    case midiName = 36
    case updateClass = 37
    case particle3 = 38
    case particle4 = 39
    case setViewFlags = 40
    case clearViewFlags = 41
    case startEffect = 42
    case endEffect = 43
    case plaque = 44
    case particleExplosion = 45
    case setViewTint = 46
    case reference = 47
    case clearEdicts = 48
    case updateInventory = 49
    case setAngleInterpolate = 50
    case updateKingOfHill = 51
    case toggleStatusBar = 52
    case soundUpdatePosition = 53

    /// The byte that marks a compact entity update rather than a command.
    public static let entityUpdateMarker: UInt8 = 0x80

    /// The commands a protocol 19 client refuses: `bad` and the three whose cases Raven commented out.
    public var isAcceptedByClients: Bool {
        switch self {
        case .bad, .finale, .sellScreen, .cutscene: false
        default: true
        }
    }

    /// The name `svc_strings` gives the command, for diagnostics.
    public var protocolName: String {
        switch self {
        case .updateStat: "svc_updatestat"
        case .setView: "svc_setview"
        case .stuffText: "svc_stufftext"
        case .setAngle: "svc_setangle"
        case .serverInfo: "svc_serverinfo"
        case .lightStyle: "svc_lightstyle"
        case .updateName: "svc_updatename"
        case .updateFrags: "svc_updatefrags"
        case .clientData: "svc_clientdata"
        case .stopSound: "svc_stopsound"
        case .updateColors: "svc_updatecolors"
        case .spawnStatic: "svc_spawnstatic"
        case .rainEffect: "svc_raineffect"
        case .spawnBaseline: "svc_spawnbaseline"
        case .temporaryEntity: "svc_temp_entity"
        case .setPause: "svc_setpause"
        case .signOnNumber: "svc_signonnum"
        case .centerPrint: "svc_centerprint"
        case .killedMonster: "svc_killedmonster"
        case .foundSecret: "svc_foundsecret"
        case .spawnStaticSound: "svc_spawnstaticsound"
        case .cdTrack: "svc_cdtrack"
        case .sellScreen: "svc_sellscreen"
        case .midiName: "svc_midi_name"
        case .updateClass: "svc_updateclass"
        case .setViewFlags: "svc_set_view_flags"
        case .clearViewFlags: "svc_clear_view_flags"
        case .startEffect: "svc_start_effect"
        case .endEffect: "svc_end_effect"
        case .particleExplosion: "svc_particle_explosion"
        case .setViewTint: "svc_set_view_tint"
        case .clearEdicts: "svc_clear_edicts"
        case .updateInventory: "svc_update_inv"
        case .setAngleInterpolate: "svc_setangle_interpolate"
        case .updateKingOfHill: "svc_update_kingofhill"
        case .toggleStatusBar: "svc_toggle_statbar"
        case .soundUpdatePosition: "svc_sound_update_pos"
        default: "svc_\(self)"
        }
    }
}

/// What a client sends its server (`clc_*` in PROTOCOL.H).
public enum ClientCommand: UInt8, Sendable, CaseIterable {
    case bad = 0
    case nop = 1
    case disconnect = 2
    case move = 3
    case stringCommand = 4
    /// The inventory slot the player selected.
    case inventorySelect = 5
    /// The acknowledgement of a reference frame (`svc_reference`).
    case frame = 6
}

/// Constants of protocol 19 that both ends share (PROTOCOL.H, Quakedef.h).
public enum HexenProtocol {
    /// `PROTOCOL_VERSION`.
    public static let version: Int32 = 19
    /// `MAX_DATAGRAM`: the largest unreliable message.
    public static let maximumDatagram = 1024
    /// `NET_MAXMESSAGE` (`NET.H`): the largest message the transport carries, and the size of a
    /// loopback queue. Quake's was 8,192.
    public static let maximumNetworkMessage = 16_384
    /// `MAX_MSGLEN` (`Quakedef.h`): the reliable text a server may queue for one client, and the
    /// largest demo record. Raised from Quake's 8,000 for the mission pack's `tibet2`.
    public static let maximumReliableMessage = 20_000
    /// `DEFAULT_VIEWHEIGHT`.
    public static let defaultViewHeight: Float = 22
    /// `DEFAULT_SOUND_PACKET_VOLUME` and `DEFAULT_SOUND_PACKET_ATTENUATION`.
    public static let defaultSoundVolume = 255
    public static let defaultSoundAttenuation: Float = 1
    /// `GAME_COOP` and `GAME_DEATHMATCH` in `svc_serverinfo`.
    public static let cooperativeGame: UInt8 = 0
    public static let deathmatchGame: UInt8 = 1
    /// `MAX_EDICTS`: entity numbers run below this.
    public static let maximumEntities = 600
    /// `MAX_MODELS` and `MAX_SOUNDS`: precache slots, slot 0 included.
    public static let maximumModels = 512
    public static let maximumSounds = 512
}
