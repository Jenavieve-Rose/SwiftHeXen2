// SPDX-License-Identifier: GPL-2.0-or-later
// A copy of one edict's fields (`entvars_t`), as Raven's SV_MAIN.C keeps in `client->old_v` and
// Host_cmd.c writes to `clients.gip` when players travel between levels.

/// Every field word of one entity, taken at one moment.
public struct EntityRecord: Sendable, Equatable {
    let words: [UInt32]

    /// A record of all-zero fields, as a fresh `old_v` is.
    public init(wordsPerEntity: Int) {
        words = Array(repeating: 0, count: wordsPerEntity)
    }

    init(words: [UInt32]) { self.words = words }

    public subscript<Value: ProgramValue>(field: EntityField<Value>) -> Value {
        Value.read(from: words, at: field.offset)
    }
}

extension EntityStore {
    /// A copy of every field of `entity`.
    public func record(of entity: EntityID) -> EntityRecord {
        let start = wordIndex(entity, 0)
        return EntityRecord(words: Array(words[start..<start + wordsPerEntity]))
    }

    /// Overwrites every field of `entity` with a record taken from the same program.
    public mutating func restore(_ record: EntityRecord, to entity: EntityID) {
        precondition(record.words.count == wordsPerEntity, "a record from another program")
        let start = wordIndex(entity, 0)
        words.replaceSubrange(start..<start + wordsPerEntity, with: record.words)
    }
}
