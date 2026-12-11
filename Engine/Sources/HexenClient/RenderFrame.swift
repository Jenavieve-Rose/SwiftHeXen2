// SPDX-License-Identifier: GPL-2.0-or-later
import HexenAssets

/// What the status bar, scoreboard, plaques and centred text need to draw one frame.
public struct HUDState: Sendable, Equatable {
    public var time: Double
    /// `host_frametime`: the status bar, the pause picture and the centre text's countdown step by it.
    public var frameDuration: Double = 0
    public var stats: ClientStats
    /// The player's status from `svc_update_inv`: health, mana, inventory, armour and the rest of `cl.v`.
    public var status: PlayerStatus
    /// The inventory row's order and selection.
    public var inventory = InventorySelection()
    /// The status bar's target height and overlays.
    public var statusBar = StatusBarControls()
    /// Names, frags, colours and classes; a renderer draws each player in their class's colours.
    public var scores: [PlayerScore]
    public var gameType: Int
    public var levelName: String
    /// The intermission screen (`cl.intermission`): 0 for none, 1 to 12 for the hub and ending screens.
    public var intermission: Int
    public var completedTime: Double
    public var centerText: String
    public var centerPrintTime: Double
    public var isPaused: Bool
    /// How far down the console reaches, out of 200 lines.
    public var consoleHeight: Float
    /// Recent console output, oldest first.
    public var printedText: [String]
    /// How many texts have been printed since the client started, so a reader can tell which are new.
    public var printedCount: Int
    /// The entity the camera follows: the local player's edict number.
    public var viewEntity: Int
    /// What the host draws over the game: the console's input line, the chat line and the menu.
    public var screen = ScreenInput()
    /// The program string the plaque shows, by number from 1 (`plaquemessage`); 0 for none.
    public var plaque = 0
    /// `sv_kingofhill`: the king of the hill's entity number, or -1.
    public var kingOfHill = -1
    /// `_cl_playerclass`, which the status bar reads for the class name, portrait and armour class (Sbar.c
    /// reads the console variable, not the player's entity). Its default is 5, the Demoness.
    public var playerClass: Float = 5
    /// `dm_mode`: the small deathmatch scores, 0 off, 1 down the left, 2 along the bar.
    public var deathmatchMode: Float = 1
    /// `barspeed`: how fast the bar slides.
    public var barSpeed: Float = 5
    /// `key_dest == key_game`: centred text shows only while the keys go to the game.
    public var keysGoToGame = true
    /// `+infoplaque` is held (`info_up`): the objectives plaque is shown.
    public var showsObjectives = false
    /// `intro_playing`: the mission pack's introduction plays, so the bar is hidden and centred text goes to
    /// the bottom plaque.
    public var isIntroPlaying = false
    /// The loading screen's bars while a level loads (`loading_stage` non-zero); `nil` otherwise.
    public var loading: LoadingProgress?
    /// `scr_drawloading`: the screen SCR_BeginLoadingPlaque drew (the status bar, faded, with the loading
    /// plaque and these counters' bars), which stays up until the next level signs on; `nil` otherwise.
    public var loadingPlaque: LoadingProgress?
}

extension HUDState {
    /// A HUD with no player, scores or text, before any message: for tests and tools to fill in.
    public init() {
        self.init(
            time: 0, stats: ClientStats(), status: PlayerStatus(), scores: [], gameType: 0, levelName: "",
            intermission: 0, completedTime: 0, centerText: "", centerPrintTime: -1, isPaused: false,
            consoleHeight: 0, printedText: [], printedCount: 0, viewEntity: 0)
    }
}

/// One finished client frame: an immutable snapshot that renderers and audio read without touching game state.
public struct RenderFrame: Sendable {
    /// The host frame that produced it.
    public let number: Int
    public let world: ClientWorld
    public let camera: Camera
    public let viewLeaf: Int
    public let potentiallyVisibleSet: PotentiallyVisibleSet
    /// Every entity with a model, by number: the world, the player and the rest.
    public let entities: [EntityPose]
    /// Moving entities, stream segments and effect entities to draw, at most 256 (`cl_visedicts`). The player
    /// is left out. Each pose carries its scale, draw flags (translucency, light style, scale anchor), absolute
    /// light, tint and, for players, the slot whose class colours it wears.
    public let visibleEntities: [EntityPose]
    public let staticEntities: [StaticEntity]
    /// The weapon in front of the camera, if the player holds one.
    public let viewWeapon: EntityPose?
    /// False when the weapon is hidden: the player is dead.
    public let drawsViewWeapon: Bool
    public let lights: [DynamicLight]
    public let particles: [Particle]
    /// The brightness of each of the 64 light styles this frame; 256 is normal.
    public let lightStyleValues: [Int]
    /// 256 RGB triples with the contents, damage, bonus and powerup tints applied.
    public var palette: [UInt8]
    /// How far between the last two server messages the entities were placed, 0 to 1.
    public let interpolationFraction: Float
    /// The 2D layer's state. The host adds its console line and menu before the frame is drawn.
    public var hud: HUDState
    public let sounds: [SoundEvent]
    public let staticSounds: [StaticSound]
    public let cdTrack: Int
    public let loopTrack: Int

    /// Static entities in a leaf the camera can potentially see.
    public var visibleStaticEntities: [StaticEntity] {
        staticEntities.filter { $0.leaves.contains(where: potentiallyVisibleSet.contains(leaf:)) }
    }
}

extension RenderFrame {
    /// The level alone seen from `camera`: no entities, weapon, lights or particles. For still pictures of a
    /// map, such as the renderer's fixture room, where the camera is placed by hand rather than by the view.
    public func level(seenFrom camera: Camera) throws -> RenderFrame {
        let leaf = world.map.leafIndex(containing: camera.origin)
        return RenderFrame(
            number: number, world: world, camera: camera, viewLeaf: leaf,
            potentiallyVisibleSet: try world.map.potentiallyVisibleSet(fromLeaf: leaf), entities: [],
            visibleEntities: [], staticEntities: [], viewWeapon: nil, drawsViewWeapon: false, lights: [],
            particles: [], lightStyleValues: lightStyleValues, palette: palette, interpolationFraction: 1, hud: hud,
            sounds: [], staticSounds: [], cdTrack: cdTrack, loopTrack: loopTrack)
    }
}
