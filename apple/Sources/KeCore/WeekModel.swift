import Foundation
import Observation

/// 一周的日程，和对它的所有操作。界面只读这里的状态、调用这里的方法。
@MainActor
@Observable
public final class WeekModel {
    public enum Action: Hashable, Sendable { case load, access, create, update, delete, undo(EditLabel), redo(EditLabel) }

    /// 要告诉用户的一件事。怎么说由界面决定。
    public enum Notice: Hashable, Sendable {
        case done(EditLabel)
        case undone(EditLabel)
        case redone(EditLabel)
        case failed(Action, CalendarError)
    }

    public private(set) var access: CalendarAccess?
    public private(set) var week: Week
    public private(set) var zone: TimeZone
    public private(set) var events: [Event] = []
    public private(set) var calendars: [CalendarInfo] = []
    public private(set) var history = EditHistory()
    public private(set) var isLoaded = false
    public var notice: Notice?

    @ObservationIgnored private let store: any CalendarStore
    @ObservationIgnored private let editor: CalendarEditor
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var loads = 0

    public init(store: any CalendarStore, zone: TimeZone, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.zone = zone
        self.now = now
        editor = CalendarEditor(store: store)
        week = Week(containing: now(), in: zone)
    }

    // MARK: 读

    /// 先读一遍，之后系统日历一有变化就再读。界面消失时由任务取消来结束。
    public func run() async {
        let changes = await store.changes()
        await load()
        for await _ in changes { await load() }
    }

    public func load() async {
        loads += 1
        let turn = loads
        let range = week.interval(in: zone)
        let access = await store.access()
        var found: (calendars: [CalendarInfo], events: [Event]) = ([], [])
        var failure: CalendarError?
        if access == .full {
            do {
                found = try await store.perform { ($0.calendars(), try $0.events(in: range, calendar: nil)) }
            } catch {
                failure = Self.wrap(error)
            }
        }
        // 期间又读了一次，这次的结果已经旧了。
        guard turn == loads else { return }
        self.access = access
        isLoaded = true
        if let failure {
            // 读失败时留着原来的内容，不让日程看起来像是没了。
            notice = .failed(.load, failure)
            return
        }
        calendars = found.calendars
        events = found.events.sorted(by: Event.inOrder(in: zone))
    }

    public func requestAccess() async {
        do {
            access = try await store.requestAccess()
        } catch {
            notice = .failed(.access, Self.wrap(error))
        }
        await load()
    }

    public func show(_ week: Week) async {
        self.week = week
        await load()
    }

    public func showToday() async { await show(Week(containing: today)) }

    public func zoneChanged(to zone: TimeZone) async {
        self.zone = zone
        await load()
    }

    public var today: CalendarDay { CalendarDay(now(), in: zone) }
    public var agenda: WeekAgenda { WeekAgenda(week: week, events: events, zone: zone) }
    public var writableCalendars: [CalendarInfo] { calendars.filter(\.isWritable) }

    public func calendar(_ id: String) -> CalendarInfo? { calendars.first { $0.id == id } }

    /// 某一天的日程，全天的在前面。跨天的每天都有。
    public func events(on day: CalendarDay) -> [Event] {
        let range = DateInterval(start: day.start(in: zone), end: day.adding(days: 1).start(in: zone))
        let own = events.filter { $0.fields.time.overlaps(range, in: zone) }
        return own.filter(\.fields.time.isAllDay) + own.filter { !$0.fields.time.isAllDay }
    }

    /// 新建的草稿。没有能写的日历时是 nil。
    public func draft(on day: CalendarDay? = nil) -> EventDraft? {
        guard let calendar = writableCalendars.first(where: \.isDefault) ?? writableCalendars.first else { return nil }
        let day = day ?? (week.days.contains(today) ? today : week.monday)
        return EventDraft(newIn: calendar.id, on: day, now: now(), zone: zone)
    }

    // MARK: 改

    @discardableResult
    public func create(_ fields: EventFields) async -> Bool {
        await change(.create) { _ = try await $0.create(fields) }
    }

    @discardableResult
    public func update(_ event: Event, to fields: EventFields, scope: EditScope = .thisOnly) async -> Bool {
        guard event.fields != fields else { return true }
        return await change(.update) { _ = try await $0.update(event, to: fields, scope: scope) }
    }

    /// 拖动：挪几天、几分钟，不用进编辑页。
    @discardableResult
    public func move(_ event: Event, days: Int = 0, minutes: Int = 0, scope: EditScope = .thisOnly) async -> Bool {
        var fields = event.fields
        fields.time = fields.time.moved(days: days, minutes: minutes, seenIn: zone)
        return await update(event, to: fields, scope: scope)
    }

    @discardableResult
    public func delete(_ event: Event, scope: EditScope = .thisOnly) async -> Bool {
        await change(.delete) { try await $0.delete(event, scope: scope) }
    }

    public func undo() async { await step { try await $0.undo().map(Notice.undone) } }
    public func redo() async { await step { try await $0.redo().map(Notice.redone) } }

    private func change(_ action: Action, _ body: (CalendarEditor) async throws -> Void) async -> Bool {
        let error: CalendarError?
        do {
            try await body(editor)
            error = nil
        } catch let caught {
            error = Self.wrap(caught)
        }
        history = await editor.history
        if let error { notice = .failed(action, error) } else { notice = history.undo.map(Notice.done) }
        await load()
        return error == nil
    }

    private func step(_ body: (CalendarEditor) async throws -> Notice?) async {
        var result: Notice?
        do {
            result = try await body(editor)
        } catch let error as UndoError {
            result = .failed(error.isRedo ? .redo(error.label) : .undo(error.label), error.reason)
        } catch {
            result = .failed(.load, Self.wrap(error))
        }
        history = await editor.history
        if let result { notice = result }
        await load()
    }

    private static func wrap(_ error: any Error) -> CalendarError {
        error as? CalendarError ?? .saveFailed(error.localizedDescription)
    }
}
