// SPDX-License-Identifier: GPL-2.0-or-later
// The driver of Reference/capture_campaign.c (Ref_CampaignCapture), run on the Swift session so the two engines
// can be compared level by level (design doc 10.1, T10.1).
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenServer
import HexenVM

extension ScriptedPlay {
    /// The host frames a checkpoint runs: ten seconds of the level, time enough to sign on, land and meet the
    /// first monsters.
    public static let campaignFrames = 200

    /// The columns of a campaign checkpoint row (`Reference/verify_campaign.py` pins one per level and class).
    public static let campaignHeader =
        "map\tclass\tskill\tprogram\tedicts\tmodels\tsounds\tsignon\tsignedon\tframes\ttime\tx\ty\tz"
        + "\tpitch\tyaw\troll\thealth\texperience\tlevel\tweapon\tflags\n"

    /// Ref_CampaignCapture: `playerclass <class>; map <level>`, then `frames` host frames of a server tick each
    /// with the menu closed, and one row: the level's program and sizes, the frame the player signed on in, and
    /// the player at the end. `observe` sees the last frame the session made, so the renderers can draw it.
    public static func campaign(
        assets: GameAssets, map: String, playerClass: Int, frames: Int = campaignFrames,
        observe: (RenderFrame?) throws -> Void = { _ in }
    ) throws -> String {
        var run = PlayRun(session: try retailSession(assets: assets))
        run.session.openMainMenu()
        run.session.enqueue("togglemenu\n")
        run.session.enqueue("playerclass \(playerClass); map \(map)\n")
        for _ in 0..<frames { try run.frame() }
        guard let server = run.session.server, server.levelName == map else {
            throw ScriptError("campaign: \(map) is not running")
        }
        try observe(run.session.latestRenderFrame)
        let program = try programName(of: server, files: assets.files)
        return campaignRow(run, server: server, program: program, frames: frames)
    }

    /// The file of the program the level runs, as verify_campaign.py names C's from its statement count: the one
    /// `maplist.txt` names when its statements match, otherwise the count itself, which no checkpoint holds.
    private static func programName(of server: GameServer, files: GameFileSystem) throws -> String {
        var library = ProgramLibrary(files: files)
        let name = library.mapList.program(forMap: server.levelName)
        let statements = server.checkpointFacts.statements
        return try library.program(named: name).statements.count == statements ? name : "\(statements) statements"
    }

    /// The row capture_campaign.c writes, `%.9g` for the floats.
    private static func campaignRow(_ run: PlayRun, server: GameServer, program: String, frames: Int) -> String {
        let facts = server.checkpointFacts
        let variables = run.session.host.interpreter.variables
        let playerClass = HexenNumber.value(of: variables.value(named: "_cl_playerclass") ?? "0").truncatedToInt32
        let firstRow = run.record.table.split(separator: "\n").dropFirst().first
        let signedOn = firstRow.map { Int(HexenNumber.leadingInteger(of: String($0))) } ?? 0
        let player = EntityID(1)
        func value(_ name: String) -> SIMD3<Float> { server.entityValue(name, of: player) }
        let (origin, angles) = (value("origin"), value("v_angle"))
        let vectors = [origin.x, origin.y, origin.z, angles.x, angles.y, angles.z]
        let numbers = ["health", "experience", "level", "weapon"].map { value($0).x }
        let counts = [facts.edicts, facts.models, facts.sounds, facts.signOnBytes, signedOn, frames]
        let columns =
            [server.levelName, String(playerClass), String(facts.skill), program] + counts.map(String.init)
            + [String(format: "%.9g", server.time)] + (vectors + numbers).map { String(format: "%.9g", Double($0)) }
            + [String(value("flags").x.truncatedToInt32)]
        return columns.joined(separator: "\t") + "\n"
    }
}
