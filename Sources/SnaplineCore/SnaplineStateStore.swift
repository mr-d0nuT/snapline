import Foundation

/// Snapshot persisted atomically by `SnaplineStateStore`.
public struct WorkspaceSnapshot: Codable, Equatable, Sendable {
    public var items: [SnapItem]
    public var tags: [TagCategory]
    public var schedule: WorkSchedule

    public init(items: [SnapItem] = [], tags: [TagCategory] = [], schedule: WorkSchedule = WorkSchedule()) {
        self.items = items
        self.tags = tags
        self.schedule = schedule
    }
}

/// Pure-Swift, transactional state container for Snapline items, tags,
/// archive/spike state, workday schedule, and multi-step Undo history.
public final class SnaplineStateStore {
    private let storage: AtomicStore<WorkspaceSnapshot>
    private(set) public var items: [SnapItem] = []
    private(set) public var tags: [TagCategory] = []
    private(set) public var schedule: WorkSchedule = WorkSchedule()

    private var undoStack: [WorkspaceSnapshot] = []
    private let maxUndoDepth = 25

    public var canUndo: Bool { !undoStack.isEmpty }

    public init(directory: URL) throws {
        let file = directory.appendingPathComponent("workspace.json")
        self.storage = AtomicStore<WorkspaceSnapshot>(fileURL: file, schemaVersion: 1)
        let loaded = try storage.load(defaultValue: WorkspaceSnapshot())
        self.items = loaded.items
        self.tags = loaded.tags
        self.schedule = loaded.schedule
    }

    public var activeItems: [SnapItem] {
        items.filter { $0.state == .active }
    }

    public var archivedItems: [SnapItem] {
        items
            .filter { $0.state == .archived }
            .sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }
    }

    public func spikeEligibleItems(at instant: Date = Date(), calendar: Calendar = .current) -> [SnapItem] {
        guard let interval = schedule.activeInterval(containing: instant, calendar: calendar) else { return [] }
        return archivedItems.filter { $0.createdAt >= interval.start && $0.createdAt < interval.end }
    }

    public func spikedItems(at instant: Date = Date(), calendar: Calendar = .current) -> [SnapItem] {
        spikeEligibleItems(at: instant, calendar: calendar).filter(\.isOnSpike)
    }

    public func offSpikeItems(at instant: Date = Date(), calendar: Calendar = .current) -> [SnapItem] {
        spikeEligibleItems(at: instant, calendar: calendar).filter { !$0.isOnSpike }
    }

    // MARK: Item CRUD

    @discardableResult
    public func add(_ item: SnapItem, atFront: Bool = true) throws -> SnapItem {
        let trimmed = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SnapError.emptyTitle }
        if let url = item.webURLString, URLSanitizer.parseResumeURL(url) == nil {
            throw SnapError.invalidURL(url)
        }
        var copy = item
        copy.title = trimmed
        copy.layout.zOrder = nextLayer()
        var next = snapshot()
        if atFront {
            next.items.insert(copy, at: 0)
        } else {
            next.items.append(copy)
        }
        try commit(next, recordUndo: true)
        return copy
    }

    public func update(_ item: SnapItem) throws {
        let trimmed = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SnapError.emptyTitle }
        if let url = item.webURLString, URLSanitizer.parseResumeURL(url) == nil {
            throw SnapError.invalidURL(url)
        }
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == item.id }) else {
            throw SnapError.itemNotFound(item.id)
        }
        var copy = item
        copy.title = trimmed
        copy.updatedAt = Date()
        next.items[index] = copy
        try commit(next, recordUndo: false)
    }

    public func updateOCRText(for id: UUID, text: String) throws {
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == id }) else { return }
        guard next.items[index].ocrText != text else { return }
        next.items[index].ocrText = text
        next.items[index].updatedAt = Date()
        try commit(next, recordUndo: false)
    }

    public func setPinned(_ ids: [UUID], pinned: Bool) throws {
        let set = Set(ids)
        var next = snapshot()
        var changed = false
        for i in next.items.indices where set.contains(next.items[i].id) {
            if next.items[i].pinned != pinned {
                next.items[i].pinned = pinned
                next.items[i].updatedAt = Date()
                changed = true
            }
        }
        if changed { try commit(next, recordUndo: true) }
    }

    public func placeItem(_ id: UUID, normalizedX: Double) throws {
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == id }) else {
            throw SnapError.itemNotFound(id)
        }
        next.items[index].layout.x = ShelfGeometry.clampNormalized(normalizedX, bounds: 0.04...0.96)
        next.items[index].layout.zOrder = (next.items.map(\.layout.zOrder).max() ?? 0) + 1
        next.items[index].updatedAt = Date()
        try commit(next, recordUndo: false)
    }

    public func archive(_ ids: [UUID], at date: Date = Date()) throws {
        let set = Set(ids)
        var next = snapshot()
        var changed = false
        for i in next.items.indices where set.contains(next.items[i].id) && next.items[i].state != .archived {
            next.items[i].state = .archived
            next.items[i].archivedAt = date
            next.items[i].spike.attached = true
            next.items[i].updatedAt = date
            changed = true
        }
        if changed { try commit(next, recordUndo: true) }
    }

    public func restore(_ ids: [UUID]) throws {
        let set = Set(ids)
        var next = snapshot()
        var changed = false
        for i in next.items.indices where set.contains(next.items[i].id) && next.items[i].state == .archived {
            next.items[i].state = .active
            next.items[i].archivedAt = nil
            next.items[i].updatedAt = Date()
            changed = true
        }
        if changed { try commit(next, recordUndo: true) }
    }

    public func delete(_ ids: [UUID]) throws {
        let set = Set(ids)
        var next = snapshot()
        let before = next.items.count
        next.items.removeAll { set.contains($0.id) }
        if next.items.count != before { try commit(next, recordUndo: true) }
    }

    // MARK: 3D Done Spike

    public func setSpikeAttached(_ id: UUID, attached: Bool) throws {
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == id && $0.isArchived }) else {
            throw SnapError.itemNotFound(id)
        }
        next.items[index].spike.attached = attached
        next.items[index].updatedAt = Date()
        try commit(next, recordUndo: true)
    }

    public func moveOnSpike(_ id: UUID, x: Double, y: Double, z: Double) throws {
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == id && $0.isOnSpike }) else {
            throw SnapError.itemNotFound(id)
        }
        next.items[index].spike.x = x
        next.items[index].spike.y = y
        next.items[index].spike.z = z
        next.items[index].spike.clamp()
        next.items[index].updatedAt = Date()
        try commit(next, recordUndo: false)
    }

    public func scaleOnSpike(_ id: UUID, scale: Double) throws {
        var next = snapshot()
        guard let index = next.items.firstIndex(where: { $0.id == id && $0.isOnSpike }) else {
            throw SnapError.itemNotFound(id)
        }
        next.items[index].spike.scale = scale
        next.items[index].spike.clamp()
        next.items[index].updatedAt = Date()
        try commit(next, recordUndo: false)
    }

    // MARK: Tags & Schedule

    public func saveTags(_ newTags: [TagCategory]) throws {
        var seen = Set<String>()
        var cleaned: [TagCategory] = []
        for tag in newTags {
            let trimmed = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw SnapError.emptyTagName }
            let key = SearchEngine.normalize(trimmed)
            guard seen.insert(key).inserted else { throw SnapError.duplicateTagName(trimmed) }
            cleaned.append(TagCategory(id: tag.id, name: trimmed, colorHex: tag.colorHex))
        }
        let validIDs = Set(cleaned.map(\.id))
        var next = snapshot()
        next.tags = cleaned
        for i in next.items.indices {
            if let tagID = next.items[i].tagID, !validIDs.contains(tagID) {
                next.items[i].tagID = nil
            }
        }
        try commit(next, recordUndo: true)
    }

    public func assignTag(_ tagID: UUID?, to ids: [UUID]) throws {
        let set = Set(ids)
        var next = snapshot()
        if let tagID, !next.tags.contains(where: { $0.id == tagID }) {
            return
        }
        for i in next.items.indices where set.contains(next.items[i].id) {
            next.items[i].tagID = tagID
            next.items[i].updatedAt = Date()
        }
        try commit(next, recordUndo: true)
    }

    public func updateSchedule(_ schedule: WorkSchedule) throws {
        var next = snapshot()
        next.schedule = schedule
        try commit(next, recordUndo: false)
    }

    // MARK: Undo

    @discardableResult
    public func undo() throws -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        try storage.save(previous)
        items = previous.items
        tags = previous.tags
        schedule = previous.schedule
        return true
    }

    // MARK: Internal

    private func nextLayer() -> Int {
        (items.map(\.layout.zOrder).max() ?? 0) + 1
    }

    private func snapshot() -> WorkspaceSnapshot {
        WorkspaceSnapshot(items: items, tags: tags, schedule: schedule)
    }

    private func commit(_ next: WorkspaceSnapshot, recordUndo: Bool) throws {
        let previous = snapshot()
        try storage.save(next)
        if recordUndo {
            undoStack.append(previous)
            if undoStack.count > maxUndoDepth {
                undoStack.removeFirst(undoStack.count - maxUndoDepth)
            }
        }
        items = next.items
        tags = next.tags
        schedule = next.schedule
    }
}
