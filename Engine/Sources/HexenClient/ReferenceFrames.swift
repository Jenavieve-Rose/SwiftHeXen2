// SPDX-License-Identifier: GPL-2.0-or-later
// The client half of Raven's delta compression (RJNET), from Cl_parse.c: svc_reference, svc_clear_edicts and
// the reference lookups in CL_ParseUpdate.

/// The entity states updates are compressed against (`cl.frames`).
///
/// The server numbers its frames in sequences. The first message of a new sequence carries a full update of
/// every entity that changed since the reference frame; the client collects those updates and, when the
/// next sequence starts, merges them into its reference states, dropping the entities the server cleared.
/// Updates are then decoded against the merged states instead of the baselines.
struct ReferenceFrames: Sendable {
    /// One entity's reference state (`entity_state2_t`).
    struct Entry: Sendable, Equatable {
        var entity: Int
        var state: EntityState
    }

    /// How the client is collecting the next reference (`cl.need_build`).
    enum Collection: Sendable, Equatable {
        /// No reference yet: the next `svc_reference` starts from nothing (2).
        case awaitingFirstReference
        /// This message starts a sequence: its updates are recorded (1).
        case recording
        /// The message continues a sequence: updates are not recorded (0).
        case idle
    }

    /// `MAX_CLIENT_STATES * 2`: the capacity of each of the three state lists.
    static let capacity = 300
    /// `MAX_FRAMES`: the reference frame numbers the server cycles through.
    static let frameNumbers = 1...5

    /// The merged states updates decode against (`cl.frames[0]`), in entity order.
    private(set) var base: [Entry] = []
    /// The states recorded from this sequence's first message (`cl.frames[1]`).
    private(set) var recorded: [Entry] = []
    private(set) var collection = Collection.awaitingFirstReference
    /// The entities the server cleared (`cl.RemoveList`, `cl.NumToRemove`). C never empties the list between
    /// sequences: one without `svc_clear_edicts` merges against the previous sequence's list again.
    private(set) var removals: [Int] = []
    // `CL_ClearState` starts the counters at values no server sends.
    private(set) var currentFrame = 99
    private(set) var currentSequence = 99
    private(set) var lastFrame = 199
    private(set) var lastSequence = 199
    private(set) var referenceFrame = 199

    /// The reference state of `entity`: the first base entry for it (`CL_ParseUpdate`'s search).
    func referenceState(of entity: Int) -> EntityState? {
        base.first { $0.entity == entity }?.state
    }

    /// Records the state an update produced, when this message starts a sequence.
    mutating func record(_ state: EntityState, of entity: Int) throws(ProtocolViolation) {
        guard collection == .recording else { return }
        guard recorded.count < Self.capacity else { throw ProtocolViolation("too many entity states in a frame") }
        recorded.append(Entry(entity: entity, state: state))
    }

    /// `U_CLEAR_ENT`: the entity's base entry, if it has one, starts again from nothing.
    mutating func clearBase(of entity: Int) {
        guard let index = base.firstIndex(where: { $0.entity == entity }) else { return }
        base[index].state = EntityState()
    }

    /// `svc_clear_edicts`: the entities to drop at the next merge, kept only while recording.
    mutating func receiveRemovals(_ entities: [Int]) {
        if collection != .idle { removals = entities }
    }

    /// `svc_reference`: a new frame of the server's; `entityCount` is `cl.num_entities`.
    mutating func receiveReference(frame: Int, sequence: Int, entityCount: Int) {
        lastFrame = currentFrame
        lastSequence = currentSequence
        currentFrame = frame
        currentSequence = sequence
        if collection == .awaitingFirstReference {
            base = []
            recorded = []
            collection = .recording
            referenceFrame = currentFrame
        } else if lastSequence != currentSequence {
            if Self.frameNumbers ~= referenceFrame { base = merged(entityCount: entityCount) }
            recorded = []
            collection = .recording
            referenceFrame = currentFrame
        } else {
            collection = .idle
        }
    }

    /// The recorded states laid over the base, less the removals, walked in entity order as C walks them.
    private func merged(entityCount: Int) -> [Entry] {
        var result: [Entry] = []
        var removalPlace = 0
        var basePlace = 0
        var recordedPlace = 0
        for entity in 0..<entityCount {
            if removalPlace >= removals.count || removals[removalPlace] != entity {
                if recordedPlace < recorded.count && recorded[recordedPlace].entity == entity {
                    result.append(recorded[recordedPlace])
                } else if basePlace < base.count && base[basePlace].entity == entity {
                    result.append(base[basePlace])
                }
            } else {
                removalPlace += 1
            }
            if basePlace < base.count && base[basePlace].entity == entity { basePlace += 1 }
            if recordedPlace < recorded.count && recorded[recordedPlace].entity == entity { recordedPlace += 1 }
        }
        return result
    }
}
