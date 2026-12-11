// SPDX-License-Identifier: GPL-2.0-or-later
// The screen half of a host frame follows Raven's Screen.c (SCR_UpdateScreen), VIEW.C (V_RenderView,
// V_UpdatePalette), R_MAIN.C (R_RenderView's V_SetContentsColor, R_DrawViewModel's checks) and R_LIGHT.C
// (R_AnimateLight).
import HexenAssets
import HexenFoundation

extension GameClient {
    /// What `SCR_UpdateScreen` changes: the view, unless the console is forced up or an intermission screen
    /// covers it, then the palette. Nothing changes while the loading plaque is up. Returns whether the view
    /// was rendered (`R_RenderView` ran).
    mutating func updateScreen(delta: Double, pitchDrift: MoveSettings?) -> Bool {
        guard !isLoadingScreenUp else { return false }
        var rendersView = false
        if isSignedOn, !(1...12).contains(state.intermission) {
            renderView(delta: delta, pitchDrift: pitchDrift)
            rendersView = true
        }
        _ = view.palette.update(
            shifts: &state.colorShifts, previous: &state.previousColorShifts,
            artifactsActive: state.status[.artifactsActive], frameTime: delta, base: assets.palette)
        return rendersView
    }

    /// `V_RenderView` and the state `R_RenderView` changes: the camera's leaf tints the palette, and the
    /// camera becomes `r_origin` for the next frame's effects.
    private mutating func renderView(delta: Double, pitchDrift: MoveSettings?) {
        if state.intermission != 0 {
            view.placeIntermissionCamera(
                player: state.entities[state.viewEntity].pose, viewHeight: state.viewHeight, time: state.time)
            state.viewWeapon.model = 0
        } else if !state.isPaused {
            if state.status[.cameraMode] == 0 {
                if let pitchDrift { driftPitch(settings: pitchDrift, frameTime: delta) }
                driftRoll(frameTime: delta)
            }
            var player = state.entities[state.viewEntity].pose
            view.placeCamera(viewInput(delta: delta), player: &player, weapon: &state.viewWeapon)
            state.entities[state.viewEntity].pose = player
        }
        measureViewLighting()
        lastCameraOrigin = view.camera.origin
        if let map = state.world?.map {
            let leaf = map.leafIndex(containing: view.camera.origin)
            state[shift: .contents] = view.palette.contentsShift(map.leaves[leaf].contents)
        }
    }

    private func viewInput(delta: Double) -> ViewCalculator.Input {
        let weapon = state.stats[.weapon]
        let precached = state.world?.precachedModelCount ?? 0
        return ViewCalculator.Input(
            time: state.time, oldTime: state.oldTime, frameTime: delta, viewAngles: state.viewAngles,
            velocity: state.velocity, punchAngles: state.punchAngles, viewHeight: state.viewHeight,
            isOnGround: state.isOnGround, health: state.status[.health], moveType: state.status[.moveType],
            weaponModel: (0..<precached).contains(weapon) ? weapon : 0, weaponFrame: state.stats[.weaponFrame],
            viewSize: viewSize)
    }

    func finishFrame(world: ClientWorld, particles: [Particle], fraction: Float) throws -> RenderFrame {
        let camera = view.camera
        let viewLeaf = world.map.leafIndex(containing: camera.origin)
        let weapon = state.viewWeapon
        return RenderFrame(
            number: frameNumber, world: world, camera: camera, viewLeaf: viewLeaf,
            potentiallyVisibleSet: try world.map.potentiallyVisibleSet(fromLeaf: viewLeaf),
            entities: state.entities.prefix(state.entityCount).map(\.pose).filter { $0.model != 0 },
            visibleEntities: visibleEntities, staticEntities: state.staticEntities,
            viewWeapon: weapon.model == 0 ? nil : weapon,
            drawsViewWeapon: weapon.model != 0 && state.status[.health] > 0,
            lights: lights.shining(time: state.time), particles: particles, lightStyleValues: lightStyleValues(),
            palette: view.palette.colors, interpolationFraction: fraction, hud: hudState(), sounds: state.sounds,
            staticSounds: state.staticSounds, cdTrack: state.cdTrack, loopTrack: state.loopTrack)
    }

    /// Each style's brightness this frame (`R_AnimateLight`): 'a' dark, 'm' normal, 'z' double, stepped at 10
    /// letters a second, or 10, 20 or 30 when the pattern starts with '1', '2' or '3'. An unset style is normal.
    func lightStyleValues() -> [Int] {
        let steps = [Int(state.time * 10), Int(state.time * 20), Int(state.time * 30)]
        let letterA = Int(UnicodeScalar("a").value)
        return state.lightStyles.map { pattern in
            let letters = Array(pattern.unicodeScalars).map { Int($0.value) }
            guard let first = letters.first else { return 256 }
            if let rate = [49, 50, 51].firstIndex(of: first) {  // '1', '2', '3'.
                guard letters.count > 1 else { return 256 }
                return (letters[steps[rate] % (letters.count - 1) + 1] - letterA) * 22
            }
            return (letters[steps[0] % letters.count] - letterA) * 22
        }
    }

    /// The 2D layer's state, also when there is no level to draw (the console and menus at start-up).
    public func hudState() -> HUDState {
        var hud = HUDState(
            time: state.time, stats: state.stats, status: state.status, scores: state.scores,
            gameType: state.gameType, levelName: state.world?.levelName ?? "", intermission: state.intermission,
            completedTime: state.completedTime, centerText: state.centerText,
            centerPrintTime: state.centerPrintTime, isPaused: state.isPaused, consoleHeight: consoleHeight,
            printedText: state.printedText, printedCount: state.printedCount, viewEntity: state.viewEntity)
        hud.frameDuration = lastFrameDuration
        hud.inventory = state.inventory
        hud.statusBar = statusBar
        hud.plaque = state.plaque
        hud.kingOfHill = kingOfHill
        hud.isIntroPlaying = isIntroPlaying
        hud.loading = loading.progress
        hud.loadingPlaque = loadingPlaque
        return hud
    }
}
