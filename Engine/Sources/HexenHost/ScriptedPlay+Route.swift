// SPDX-License-Identifier: GPL-2.0-or-later
// The route driver of Reference/capture_play.c (walk_route), run on the Swift session.
import Foundation
import HexenServer
import HexenVM

extension ScriptedPlay {
    /// A route leg: walk toward `target` until within `radius` and below `maximumHeight`.
    /// A leg whose height limit is 4096 jumps now and then to get over steps.
    public struct Waypoint: Sendable, Equatable {
        public var target: SIMD2<Float>
        public var radius: Float
        public var maximumHeight: Float

        /// Reads the route table: a header line, then `x y radius max_z` per leg.
        public static func parse(_ text: String) throws(ScriptError) -> [Waypoint] {
            let numbers = text.split(separator: "\n").dropFirst().joined(separator: " ")
                .split(whereSeparator: \.isWhitespace).map { Float($0) }
            guard numbers.count.isMultiple(of: 4), !numbers.isEmpty else { throw ScriptError("Invalid route") }
            var legs: [Waypoint] = []
            for start in stride(from: 0, to: numbers.count, by: 4) {
                guard let x = numbers[start], let y = numbers[start + 1], let radius = numbers[start + 2],
                    let height = numbers[start + 3]
                else { throw ScriptError("Invalid route") }
                legs.append(Waypoint(target: [x, y], radius: radius, maximumHeight: height))
            }
            return legs
        }
    }
}

extension PlayRun {
    /// `walk_route`: each frame, once signed on, turn toward the leg's target, set the run speed for
    /// the distance left and jump now and then on stair legs; move on within the leg's radius. Ends
    /// when the player is on another level; a leg or the whole route that takes too long fails.
    mutating func walk(_ legs: [ScriptedPlay.Waypoint], named name: String, frameLimit: Int) throws {
        guard !legs.isEmpty else { throw ScriptedPlay.ScriptError("Route \(name) has no legs") }
        let startLevel = session.server?.levelName ?? ""
        var leg = 0
        var age = 0
        for _ in 0..<frameLimit {
            if isSignedOn, let server = session.server {
                if server.levelName != startLevel { return }
                let origin = server.entityValue("origin", of: EntityID(1))
                var target = legs[min(leg, legs.count - 1)]
                var offset = target.target - SIMD2(origin.x, origin.y)
                if leg < legs.count, Self.length(offset) < target.radius, origin.z < target.maximumHeight {
                    leg += 1
                    age = 0
                    target = legs[min(leg, legs.count - 1)]
                    offset = target.target - SIMD2(origin.x, origin.y)
                }
                age += 1
                guard age <= ScriptedPlay.legFrameLimit else {
                    throw ScriptedPlay.ScriptError("Stalled at waypoint \(leg) at \(origin.x) \(origin.y) \(origin.z)")
                }
                steer(offset: offset, target: target, age: age)
            }
            try frame()
        }
        throw ScriptedPlay.ScriptError("Route \(name) did not leave \(startLevel) in \(frameLimit) host frames")
    }

    /// `sqrt(dx * dx + dy * dy)` with float products and a double square root, as C computes it.
    private static func length(_ offset: SIMD2<Float>) -> Float {
        Float(Double(offset.x * offset.x + offset.y * offset.y).squareRoot())
    }

    private mutating func steer(offset: SIMD2<Float>, target: ScriptedPlay.Waypoint, age: Int) {
        session.viewAngles.y = Float(atan2(Double(offset.y), Double(offset.x)) * 180 / Double.pi)
        let distance = Self.length(offset)
        let stopDistance: Float = target.radius < 10 ? 3 : 12
        let speed = distance < stopDistance ? 0 : min(distance * 8, 320)
        session.setVariable(named: "cl_forwardspeed", to: String(format: "%f", Double(speed)))
        let jumps = target.maximumHeight == 4096 && age > 65 && age % 35 == 0
        session.enqueue(jumps ? "+jump\n" : "-jump\n")
    }
}
