import Foundation

/// 一次改动叫什么，给撤销菜单和提示用。
public struct EditLabel: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case create, move, edit, delete }
    public let kind: Kind
    public let title: String
}

public struct EditHistory: Hashable, Sendable {
    public var undo: EditLabel?
    public var redo: EditLabel?
    public init() {}
}

/// 所有改动都走这里，每一次都记得怎么撤销。一次只做一件事，连按撤销也按顺序来。
public actor CalendarEditor {
    private struct Entry {
        let label: EditLabel
        var change: CalendarChange
    }

    private let store: any CalendarStore
    private var undone: [Entry] = []
    private var done: [Entry] = []
    private var last: Task<Void, Never>?

    public init(store: any CalendarStore) {
        self.store = store
    }

    public var history: EditHistory {
        var history = EditHistory()
        history.undo = done.last?.label
        history.redo = undone.last?.label
        return history
    }

    @discardableResult
    public func create(_ fields: EventFields) async throws -> Event {
        try await inOrder {
            let (event, recording) = try await self.store.perform { try $0.create(fields) }
            try await self.record(.init(kind: .create, title: fields.title), recording)
            return try await self.saved(event, fields)
        }
    }

    /// withoutUndo：用户已经知道这一步不能撤销。不整齐的重复日程只能这样改，有参会人的只能这样删。
    /// 这时之前的撤销记录也一起清掉：不然接着按 ⌘Z，撤销的是更早的另一件，用户却以为是这一次。
    @discardableResult
    public func update(
        _ event: Event, to fields: EventFields, scope: EditScope = .thisOnly, withoutUndo: Bool = false
    ) async throws -> Event {
        guard fields != event.fields else { return event }
        return try await inOrder {
            let (new, recording) = try await self.store.perform {
                try $0.edit(event, to: fields, scope: scope, withoutUndo: withoutUndo)
            }
            var rest = fields
            rest.time = event.fields.time
            try await self.record(.init(kind: rest == event.fields ? .move : .edit, title: fields.title), recording)
            return try await self.saved(new, fields)
        }
    }

    public func delete(_ event: Event, scope: EditScope = .thisOnly, withoutUndo: Bool = false) async throws {
        try await inOrder {
            let recording = try await self.store.perform { try $0.delete(event, scope: scope, withoutUndo: withoutUndo) }
            try await self.record(.init(kind: .delete, title: event.fields.title), recording)
        }
    }

    /// 没有可撤销的就返回 nil。失败会抛错，日历保持现在的样子。
    @discardableResult
    public func undo() async throws -> EditLabel? {
        try await inOrder { try await self.step(back: true) }
    }

    @discardableResult
    public func redo() async throws -> EditLabel? {
        try await inOrder { try await self.step(back: false) }
    }

    // MARK: -

    /// 没有记录，就是用户答应了这一步不能撤销。
    private func record(_ label: EditLabel, _ recording: Recording?) async throws {
        guard let recording else { return forget() }
        do {
            let change = try await store.perform { try $0.change(from: recording) }
            done.append(Entry(label: label, change: change))
            undone = []
        } catch {
            // 已经保存了，但读不到保存后的样子（比如权限刚被收回）。没法保证还能撤销，之前的记录也接不上了。
            forget()
            throw error
        }
    }

    private func forget() { (done, undone) = ([], []) }

    /// 存下来的是不是要的那样。不是就要说出来，不能当作成功。
    private func saved(_ event: Event, _ wanted: EventFields) async throws -> Event {
        guard let now = try await store.perform({ try $0.current(event) }), now.fields.title == wanted.title,
            now.fields.time == wanted.time, now.fields.calendar == wanted.calendar
        else { throw CalendarError.savedDifferently }
        return now
    }

    private func rename(_ ids: [String: String]) {
        for index in done.indices { done[index].change.rename(ids) }
        for index in undone.indices { undone[index].change.rename(ids) }
    }

    private func step(back: Bool) async throws -> EditLabel? {
        guard var entry = back ? done.last : undone.last else { return nil }
        let change = entry.change
        do {
            let (inverse, renamed) = try await store.perform { try $0.revert(change) }
            take(back)
            try await confirm(inverse)
            entry.change = inverse
            if back { undone.append(entry) } else { done.append(entry) }
            rename(renamed)
            return entry.label
        } catch let error as CalendarError {
            switch error {
            // 别处改过的，再试也一样，不挡着前面的改动。
            case .changedElsewhere, .eventNotFound: take(back)
            // 这一步恢复不了，更早的都接在它前面，也就接不上了。
            case .cannotRestore: if back { done = [] } else { undone = [] }
            // 其他失败（比如没有权限）留着，还能再试。
            default: break
            }
            throw UndoError(label: entry.label, isRedo: !back, reason: error)
        }
    }

    /// 撤销以后按真正存下来的核对。对不上就说出来，之前的记录也接不上了。
    private func confirm(_ change: CalendarChange) async throws {
        do {
            guard try await store.perform({ try $0.isNow(change) }) else { throw CalendarError.savedDifferently }
        } catch {
            forget()
            throw error
        }
    }

    private func take(_ back: Bool) {
        if back { done.removeLast() } else { undone.removeLast() }
    }

    private func inOrder<T: Sendable>(_ body: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = last
        let task = Task {
            await previous?.value
            return try await body()
        }
        last = Task { _ = await task.result }
        return try await task.value
    }
}

public struct UndoError: Error, Hashable, Sendable {
    public let label: EditLabel
    public let isRedo: Bool
    public let reason: CalendarError
}
