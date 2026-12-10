// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's cl_dlights, from CL_MAIN.C (CL_AllocDlight, CL_DecayLights).

/// The client's 32 dynamic lights (`cl_dlights`).
struct DynamicLights: Sendable {
    /// `MAX_DLIGHTS`.
    static let capacity = 32

    private(set) var lights = [DynamicLight](repeating: DynamicLight(), count: capacity)

    mutating func removeAll() {
        lights = Array(repeating: DynamicLight(), count: Self.capacity)
    }

    subscript(index: Int) -> DynamicLight {
        get { lights[index] }
        set { lights[index] = newValue }
    }

    /// `CL_AllocDlight`: the light already keyed to `key`, else the first expired one, else the first; cleared
    /// and keyed. Returns its index.
    mutating func allocate(key: Int, time: Double) -> Int {
        let index =
            (key != 0 ? lights.firstIndex { $0.key == key } : nil)
            ?? lights.firstIndex { Double($0.dieTime) < time } ?? 0
        lights[index] = DynamicLight()
        lights[index].key = key
        return index
    }

    /// `CL_DecayLights`: every live light shrinks toward zero by `decay` a second.
    mutating func decay(time: Double, oldTime: Double) {
        let elapsed = Float(time - oldTime)
        for index in lights.indices {
            var light = lights[index]
            guard Double(light.dieTime) >= time, light.radius != 0 else { continue }
            if light.radius > 0 {
                light.radius = max(0, light.radius - elapsed * light.decay)
            } else {
                light.radius = min(0, light.radius + elapsed * light.decay)
            }
            lights[index] = light
        }
    }

    /// The lights a frame at `time` draws (`R_PushDlights`).
    func shining(time: Double) -> [DynamicLight] {
        lights.filter { Double($0.dieTime) >= time && $0.radius != 0 }
    }
}
