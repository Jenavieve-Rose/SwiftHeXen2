// SPDX-License-Identifier: GPL-2.0-or-later
// Storage follows Raven's PROGS.H (edict_t) and PR_EDICT.C; allocation is in EntityStore+Allocation.swift.

/// Every edict's HexenC fields, stored back to back with the same number of words per entity.
///
/// This is the only place that turns an entity and a field offset into a word index, and the
/// only place that encodes or resolves the field pointers made by the `address` instruction.
public struct EntityStore: Sendable {
    /// `MAX_EDICTS`.
    public static let capacity = 600

    /// What the engine records about an edict besides its fields.
    struct Bookkeeping: Sendable {
        var isFree = false
        /// `freetime`: the server time it was freed, for the reuse rule.
        var freeTime: Float = 0
        /// `alloctime`: when `allocateTemporary` last handed it out; -1 once freed.
        var allocationTime: Float = 0
        /// How many times `ED_ClearEdict` has zeroed it, network baseline included (see `clearings(of:)`).
        var clearings: UInt32 = 0
    }

    public let wordsPerEntity: Int
    /// The world and the client slots, which allocation never hands out.
    public let reservedCount: Int
    /// `max_temp_edicts`: the edicts after the client slots kept for short-lived effects (`spawn_temp`).
    public let temporaryCount: Int
    var words: [UInt32]
    var bookkeeping: [Bookkeeping]

    /// A store holding the world and `clientSlots` player entities, in use and zeroed, then
    /// `temporarySlots` free temporary edicts, as SV_SpawnServer lays them out.
    init(wordsPerEntity: Int, clientSlots: Int, temporarySlots: Int = 0) {
        self.wordsPerEntity = wordsPerEntity
        reservedCount = clientSlots + 1
        temporaryCount = temporarySlots
        let total = reservedCount + temporarySlots
        words = Array(repeating: 0, count: wordsPerEntity * total)
        bookkeeping = Array(repeating: Bookkeeping(), count: reservedCount)
        bookkeeping += repeatElement(
            Bookkeeping(isFree: true, freeTime: Self.temporaryFreeTime, allocationTime: 0), count: temporarySlots)
        count = total
    }

    /// `sv.num_edicts`: entities allocated so far, free or not. The storage may hold edicts past it,
    /// which a saved game wrote there (LoadGamestate parses edicts past `sv.num_edicts` without
    /// counting them): they keep their fields, but nothing counts, runs or saves them until
    /// allocation reaches them and clears them.
    public internal(set) var count: Int
    public var ids: [EntityID] { (0..<count).map(EntityID.init) }

    public func contains(_ entity: EntityID) -> Bool { (0..<count).contains(entity.index) }
    /// Whether an edict is free; numbers past the allocated edicts count as free.
    public func isFree(_ entity: EntityID) -> Bool { contains(entity) ? bookkeeping[entity.index].isFree : true }
    /// How many times allocation has handed the edict out afresh (`ED_ClearEdict`), which also zeroes its network
    /// baseline and `ClearCount` in C (PR_EDICT.C, RJNET); zero for numbers past the stored edicts.
    public func clearings(of entity: EntityID) -> UInt32 {
        bookkeeping.indices.contains(entity.index) ? bookkeeping[entity.index].clearings : 0
    }
    /// When an edict was freed; zero for numbers past the allocated edicts.
    public func freeTime(of entity: EntityID) -> Float { contains(entity) ? bookkeeping[entity.index].freeTime : 0 }

    /// Checks that an entity number read from HexenC names an allocated edict.
    public func validated(_ entity: EntityID) throws(VirtualMachineError.Fault) -> EntityID {
        guard contains(entity) else { throw .invalidEntity(entity.index) }
        return entity
    }

    // MARK: Typed fields

    public subscript<Value: ProgramValue>(entity: EntityID, field: EntityField<Value>) -> Value {
        get { Value.read(from: words, at: wordIndex(entity, field.offset)) }
        set { newValue.write(to: &words, at: wordIndex(entity, field.offset)) }
    }

    /// The value of a field chosen at run time, typed by its definition.
    public func value(of definition: FieldDefinition, for entity: EntityID) -> HexenCValue {
        HexenCValue.read(definition.type, from: words, at: wordIndex(entity, definition.offset))
    }

    public mutating func setValue(_ value: HexenCValue, of definition: FieldDefinition, for entity: EntityID) {
        value.write(to: &words, at: wordIndex(entity, definition.offset))
    }

    // MARK: Untyped access for the interpreter

    /// Reads `count` words of a field whose offset came from HexenC.
    func loadWords(of entity: EntityID, fieldOffset: Int, count: Int) throws(VirtualMachineError.Fault) -> [UInt32] {
        let start = try checkedWordIndex(entity, fieldOffset, count: count)
        return Array(words[start..<start + count])
    }

    /// Encodes a pointer to one field of one entity. Pointers are one-based so zero is never valid.
    func pointer(to entity: EntityID, fieldOffset: Int) throws(VirtualMachineError.Fault) -> UInt32 {
        UInt32(try checkedWordIndex(entity, fieldOffset, count: 1) + 1)
    }

    /// Reads `count` words through a pointer made by `pointer(to:fieldOffset:)`.
    func loadWords(through pointer: UInt32, count: Int) throws(VirtualMachineError.Fault) -> [UInt32] {
        let index = try pointedWordIndex(pointer, count: count)
        return Array(words[index..<index + count])
    }

    /// Stores words through a pointer and reports which entity and field they landed in.
    mutating func store(
        _ values: some Collection<UInt32>, through pointer: UInt32
    ) throws(VirtualMachineError.Fault) -> (entity: EntityID, fieldOffset: Int) {
        let index = try pointedWordIndex(pointer, count: values.count)
        words.replaceSubrange(index..<index + values.count, with: values)
        return (EntityID(index / wordsPerEntity), index % wordsPerEntity)
    }

    /// The word a pointer names, checked to lie inside one entity's fields for `count` words.
    private func pointedWordIndex(_ pointer: UInt32, count: Int) throws(VirtualMachineError.Fault) -> Int {
        let index = Int(pointer) - 1
        guard index >= 0, index + count <= words.count, index % wordsPerEntity + count <= wordsPerEntity else {
            throw .invalidPointer(pointer)
        }
        return index
    }

    func wordIndex(_ entity: EntityID, _ fieldOffset: Int) -> Int {
        entity.index * wordsPerEntity + fieldOffset
    }

    private func checkedWordIndex(
        _ entity: EntityID, _ fieldOffset: Int, count: Int
    ) throws(VirtualMachineError.Fault) -> Int {
        guard contains(entity) else { throw .invalidEntity(entity.index) }
        guard fieldOffset >= 0, fieldOffset + count <= wordsPerEntity else { throw .invalidField(fieldOffset) }
        return wordIndex(entity, fieldOffset)
    }
}
