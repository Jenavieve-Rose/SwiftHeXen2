// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C: the particle pool (R_InitParticles, R_ClearParticles, AllocParticle) and the expiry pass
// that R_DrawParticles and R_UpdateParticles share.
import HexenFoundation

/// The client's particles (`particles`, `active_particles`, `free_particles`).
///
/// A fixed pool threaded onto two singly linked lists, as in C. Allocation takes the head of the free list and
/// pushes it onto the head of the active list, so the active list runs newest first; an expired particle goes
/// back onto the head of the free list. A particle keeps the fields of its previous use, because `AllocParticle`
/// clears nothing and several effects leave fields unset.
struct ParticleSystem: Sendable {
    /// `MAX_PARTICLES`: the pool's size, as no `-particles` option changes it.
    static let capacity = 7000

    private(set) var records = [Record](repeating: Record(), count: capacity)
    /// Each record's `next`: the following particle on whichever list it is on.
    private var links: [Int?]
    /// `active_particles`.
    private(set) var firstActive: Int?
    /// `free_particles`.
    private var firstFree: Int?
    /// `rider_origin`: the point `RiderParticle` and `GravityWellParticle` pull their particles toward. A static
    /// in C, so clearing the particles keeps it.
    var riderOrigin = SIMD3<Float>.zero
    /// `R_RocketTrail`'s static `tracercount`, which clearing keeps too.
    var tracerCount: Int32 = 0

    init() {
        links = Self.poolOrder()
        firstFree = 0
    }

    /// Every record linked to the next, the last to none, as `R_ClearParticles` links them.
    private static func poolOrder() -> [Int?] {
        (0..<capacity).map { $0 + 1 < capacity ? $0 + 1 : nil }
    }

    /// `R_ClearParticles`: every particle back on the free list in pool order. Their fields stay as they were.
    mutating func removeAll() {
        links = Self.poolOrder()
        firstFree = 0
        firstActive = nil
    }

    /// `AllocParticle`: the free list's head, now the active list's head; `nil` once the pool is used up.
    mutating func allocate() -> Int? {
        guard let index = firstFree else { return nil }
        firstFree = links[index]
        links[index] = firstActive
        firstActive = index
        return index
    }

    subscript(index: Int) -> Record {
        get { records[index] }
        set { records[index] = newValue }
    }

    /// The active particle after `index`, toward older ones.
    func next(after index: Int) -> Int? { links[index] }

    /// The kill loops of `R_DrawParticles` and `R_UpdateParticles`: frees every particle whose `die` is before
    /// `time`, in list order. C interleaves this with each particle's update, but an update changes only its own
    /// particle, which has already been checked, so freeing first frees the same particles in the same order.
    mutating func removeExpired(before time: Double) {
        while let head = firstActive, Double(records[head].die) < time {
            firstActive = links[head]
            free(head)
        }
        var cursor = firstActive
        while let index = cursor {
            while let next = links[index], Double(records[next].die) < time {
                links[index] = links[next]
                free(next)
            }
            cursor = links[index]
        }
    }

    private mutating func free(_ index: Int) {
        links[index] = firstFree
        firstFree = index
    }

    /// The active particles' indices, newest first.
    var activeIndices: [Int] {
        var indices: [Int] = []
        var cursor = firstActive
        while let index = cursor {
            indices.append(index)
            cursor = links[index]
        }
        return indices
    }

    /// `a % b` as the reference build computes it on arm64, where `sdiv` by zero gives 0 instead of trapping, so
    /// `a % 0` is `a`. Rain and snow boxes and coloured explosions can divide by a zero size.
    static func remainder(_ dividend: Int, dividingBy divisor: Int) -> Int {
        divisor == 0 ? dividend : dividend % divisor
    }

    /// C's `(int)value`, as an `Int`.
    static func truncated(_ value: Float) -> Int { Int(Int32(saturating: value)) }
}

/// The trail a moving model leaves (`R_RocketTrail`'s type: `rt_*` in D_IFACE.H).
enum TrailKind: Int, Sendable, CaseIterable {
    case rocket = 0
    case smoke = 1
    case blood = 2
    case tracer = 3
    case slightBlood = 4
    case tracer2 = 5
    case voorTrail = 6
    case fireball = 7
    case ice = 8
    case spit = 9
    case spell = 10
    case vorpal = 11
    case setStaff = 12
    case magicMissile = 13
    case boneShard = 14
    case scarab = 15
    case acidBall = 16
    case bloodShot = 17
}
