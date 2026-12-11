// SPDX-License-Identifier: GPL-2.0-or-later
// Screen.c's loading globals (`loading_stage`, `current_loading_size`, `total_loading_size`) and the places
// that move them: SV_SpawnServer (SV_MAIN.C), ED_LoadFromFile (Pr_edict.c), Host_Map_f (Host_cmd.c),
// CL_ParseServerInfo (Cl_parse.c) and CL_Disconnect (CL_MAIN.C). Each D_ShowLoadingSize (VID_WIN.C) call drew
// SCR_DrawLoading straight to the screen in the middle of the load.
import HexenAssets

/// The loading screen's counters, and every screen `D_ShowLoadingSize` drew while a level loaded.
///
/// The Swift load runs in one call, so the screens drawn in its middle are recorded in `shownSteps` rather
/// than presented; the counters are what `SCR_UpdateScreen` sees afterwards.
public struct LoadingScreen: Sendable, Equatable {
    /// `loading_stage`: 0 when no level is loading, 1 while the server spawns, 2 while the client loads.
    public private(set) var stage = 0
    public private(set) var current = 0
    public private(set) var total = 0
    /// What each `D_ShowLoadingSize` drew during the latest load, oldest first. A new load starts the list
    /// afresh, so it never holds more than one load's screens.
    public private(set) var shownSteps: [LoadingProgress] = []

    public init() {}

    /// The bars `SCR_UpdateScreen` draws last, while `loading_stage` is non-zero; `nil` otherwise.
    public var progress: LoadingProgress? {
        stage == 0 ? nil : LoadingProgress(stage: stage, current: current, total: total)
    }

    /// The counters as they stand, whatever the stage: what SCR_BeginLoadingPlaque's one screen draws.
    var snapshot: LoadingProgress { LoadingProgress(stage: stage, current: current, total: total) }

    /// SV_SpawnServer before the level's file is read: stage 1 of 100, then 10 for the program and 5 more.
    public mutating func beginServerSpawn() {
        shownSteps = []
        total = 100
        current = 0
        stage = 1
        advance(by: 10)
        advance(by: 5)
    }

    /// SV_SpawnServer once the world model is in, and ED_LoadFromFile's step at each entity's opening brace:
    /// 80 of the 100 shared out by how far into the entity lump the parse stands.
    public mutating func loadEntities(of map: BSPMap) {
        advance(by: 5)
        let start = current
        guard map.entityLumpSize != 0 else { return }
        for offset in map.entityStarts {
            current = start + offset * 80 / map.entityLumpSize
            shownSteps.append(snapshot)
        }
    }

    /// The end of SV_SpawnServer, and its failure when the map cannot be loaded: the counters clear.
    public mutating func finish() {
        total = 0
        stage = 0
    }

    /// Host_Map_f once the server is up: stage 2, with nothing counted until the client loads.
    public mutating func awaitClient() {
        stage = 2
    }

    /// CL_ParseServerInfo with `precache` on (the client always loads every precache): stage 2 counting every
    /// model after the world and every sound, one step each, then cleared.
    mutating func precache(modelCount: Int, soundCount: Int) {
        // A client loading on its own, as a demo does, starts a new load; after a local server's spawn it
        // continues that load (stage 2, from `awaitClient`).
        if stage == 0 { shownSteps = [] }
        total = modelCount + soundCount
        current = 1
        stage = 2
        for _ in 2..<max(2, modelCount) { advance(by: 1) }
        for _ in 1..<max(1, soundCount) { advance(by: 1) }
        finish()
    }

    /// CL_Disconnect: the stage clears; the sizes are left as they were.
    mutating func disconnect() {
        stage = 0
    }

    /// The screens drawn in the middle of loads since the last call.
    public mutating func takeShownSteps() -> [LoadingProgress] {
        defer { shownSteps = [] }
        return shownSteps
    }

    private mutating func advance(by size: Int) {
        current += size
        shownSteps.append(snapshot)
    }
}
