// SPDX-License-Identifier: GPL-2.0-or-later
// Allocation follows Raven's PR_EDICT.C (ED_Alloc, ED_Alloc_Temp, ED_ClearEdict, ED_Free) and
// SV_MAIN.C (SV_SpawnServer's temporary edicts).

extension EntityStore {
    /// Reuse is relaxed for edicts freed in the first two seconds of a level.
    static let earlyReuseTime: Float = 2
    /// Otherwise a freed edict waits half a second so clients see it removed first.
    static let reuseDelay: Float = 0.5
    /// SV_SpawnServer stamps the temporary edicts as freed long ago, so the first is reusable at once.
    static let temporaryFreeTime: Float = -999

    /// `ED_Alloc`: reuses the first free edict after the client slots and the temporary edicts that
    /// has been free long enough, otherwise adds one. The edict comes back zeroed and in use.
    mutating func allocate(at time: Double) throws(VirtualMachineError.Fault) -> EntityID {
        let firstOrdinary = reservedCount + temporaryCount
        if let reusable = (firstOrdinary..<max(firstOrdinary, count)).first(where: { isReusable($0, at: time) }) {
            clearEdict(EntityID(reusable))
            return EntityID(reusable)
        }
        guard count < Self.capacity else { throw .noFreeEntities }
        if count < bookkeeping.count {
            clearEdict(EntityID(count))  // An edict a load left past the count.
        } else {
            words.append(contentsOf: repeatElement(0, count: wordsPerEntity))
            bookkeeping.append(Bookkeeping())
        }
        count += 1
        return EntityID(count - 1)
    }

    /// `ED_Alloc_Temp`'s choice: the first reusable temporary edict, or else the one handed out
    /// longest ago, which is still in use and must be freed (`ED_Free`) before `claimTemporary`.
    func temporaryChoice(at time: Double) throws(VirtualMachineError.Fault) -> (entity: EntityID, isInUse: Bool) {
        let temporaries = reservedCount..<reservedCount + temporaryCount
        guard !temporaries.isEmpty else { throw .noFreeEntities }
        if let reusable = temporaries.first(where: { isReusable($0, at: time) }) {
            return (EntityID(reusable), false)
        }
        // C keeps the first edict with the smallest time; `min` keeps an earlier one on a tie.
        let oldest = temporaries.min { bookkeeping[$0].allocationTime < bookkeeping[$1].allocationTime }
        return (EntityID(oldest ?? temporaries.lowerBound), true)
    }

    /// The rest of `ED_Alloc_Temp`: clear the chosen edict and stamp it with `time`.
    mutating func claimTemporary(_ entity: EntityID, at time: Double) {
        clearEdict(entity)
        bookkeeping[entity.index].allocationTime = Float(time)
    }

    /// `sv.time - e->freetime` is a double: the float `freetime` is widened, not `sv.time` narrowed.
    private func isReusable(_ index: Int, at time: Double) -> Bool {
        let record = bookkeeping[index]
        return record.isFree
            && (record.freeTime < Self.earlyReuseTime || time - Double(record.freeTime) > Double(Self.reuseDelay))
    }

    /// Makes room for an edict past the count without counting it, as a load writes one (zeroed, in use).
    mutating func reserveStorage(through entity: EntityID) {
        guard entity.index >= bookkeeping.count else { return }
        let added = entity.index + 1 - bookkeeping.count
        words += repeatElement(0, count: added * wordsPerEntity)
        bookkeeping += repeatElement(Bookkeeping(), count: added)
    }

    /// Whether an edict, counted or stored past the count, is marked free.
    public func isMarkedFree(_ entity: EntityID) -> Bool {
        bookkeeping.indices.contains(entity.index) ? bookkeeping[entity.index].isFree : true
    }

    /// `ED_ClearEdict`: zero every field and mark the edict in use. With RJNET it zeroes the edict's network
    /// baseline too, which the server keeps apart and resets when `clearings(of:)` moves on.
    private mutating func clearEdict(_ entity: EntityID) {
        clear(entity)
        bookkeeping[entity.index].clearings &+= 1
    }

    /// Zero every field and mark the edict in use, as `ED_ClearEdict` and LoadGamestate's `memset` do.
    public mutating func clear(_ entity: EntityID) {
        let start = wordIndex(entity, 0)
        words.replaceSubrange(start..<start + wordsPerEntity, with: repeatElement(0, count: wordsPerEntity))
        bookkeeping[entity.index].isFree = false
    }

    /// Marks an edict free. `time` is recorded for reuse and the allocation time reset, as
    /// `ED_Free` does, unless `time` is `nil`: an entity block in a map with no fields at all is
    /// freed without either.
    mutating func markFree(_ entity: EntityID, at time: Float?) {
        bookkeeping[entity.index].isFree = true
        guard let time else { return }
        bookkeeping[entity.index].freeTime = time
        bookkeeping[entity.index].allocationTime = -1
    }
}
