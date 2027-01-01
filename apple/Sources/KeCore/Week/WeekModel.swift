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
    /// 正在看的一周。新的一周读好了才换过去，中间不会空一下。
    public private(set) var week: Week
    public private(set) var zone: TimeZone
    /// 现在，精确到分钟。时间走动时自己会变。
    public private(set) var now: Date
    public private(set) var events: [Event] = []
    /// 同样这些日程，换成这一周里的位置。
    public private(set) var items: [WeekItem] = []
    /// 从今天到下周末，按今天所在的那一周算位置，给“接下来”用。和正在看哪一周无关。
    public private(set) var ahead: [WeekItem] = []
    public private(set) var calendars: [CalendarInfo] = []
    public private(set) var history = EditHistory()
    public private(set) var isLoaded = false
    public var notice: Notice?

    @ObservationIgnored private let store: any CalendarStore
    @ObservationIgnored private let editor: CalendarEditor
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var loads = 0
    /// 要看的一周。连按几次“下一周”时，不等前一次读完。
    @ObservationIgnored private var wanted: Week

    public init(store: any CalendarStore, zone: TimeZone, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.zone = zone
        self.clock = clock
        editor = CalendarEditor(store: store)
        let (now, week) = (Self.minute(clock()), Week(containing: clock(), in: zone))
        (self.now, self.week, wanted) = (now, week, week)
    }

    // MARK: 读

    /// 先读一遍，之后系统日历有变化、时间走动，都跟着变。界面消失时由任务取消来结束。
    public func run() async {
        let changes = await store.changes()
        await load()
        let ticking = Task { await tick() }
        defer { ticking.cancel() }
        for await _ in changes { await load() }
    }

    /// 每到整分钟走一格。
    private func tick() async {
        while !Task.isCancelled {
            let date = clock()
            try? await Task.sleep(for: .seconds(max(0.05, 60 - date.timeIntervalSince(Self.minute(date)))))
            if !Task.isCancelled { await clockChanged() }
        }
    }

    /// 时间走了，或者被人调了。过了零点，“接下来”和“今天”都要重新读；正看着这一周的，跟着换到新的一周。
    public func clockChanged() async {
        let new = Self.minute(clock())
        guard new != now else { return }
        let (day, isHome) = (today, wanted == thisWeek)
        now = new
        guard today != day else { return }
        if isHome { wanted = thisWeek }
        await load()
    }

    public func load() async {
        loads += 1
        let turn = loads
        let week = wanted
        let range = week.interval(in: zone)
        let soon = DateInterval(
            start: today.start(in: zone), end: thisWeek.adding(weeks: 2).monday.start(in: zone))
        let access = await store.access()
        var found: (calendars: [CalendarInfo], events: [Event], ahead: [Event]) = ([], [], [])
        var failure: CalendarError?
        if access == .full {
            do {
                found = try await store.perform {
                    ($0.calendars(), try $0.events(in: range, calendar: nil), try $0.events(in: soon, calendar: nil))
                }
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
            wanted = self.week
            notice = .failed(.load, failure)
            return
        }
        self.week = week
        calendars = found.calendars
        events = found.events.sorted(by: Event.inOrder(in: zone))
        items = events.map(ruler.item)
        ahead = found.ahead.sorted(by: Event.inOrder(in: zone)).map(homeRuler.item)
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
        wanted = week
        await load()
    }

    public func step(weeks: Int) async { await show(wanted.adding(weeks: weeks)) }
    public func showToday() async { await show(thisWeek) }

    public func zoneChanged(to zone: TimeZone) async {
        let isHome = wanted == thisWeek
        self.zone = zone
        now = Self.minute(clock())
        if isHome { wanted = thisWeek }
        await load()
    }

    public var today: CalendarDay { CalendarDay(now, in: zone) }
    public var thisWeek: Week { Week(containing: today) }
    public var isThisWeek: Bool { week == thisWeek }
    /// 正在看的一周的尺子，和今天所在那一周的尺子。
    public var ruler: WeekRuler { WeekRuler(week: week, zone: zone) }
    public var homeRuler: WeekRuler { WeekRuler(week: thisWeek, zone: zone) }

    public func calendar(_ id: String) -> CalendarInfo? { calendars.first { $0.id == id } }
    public var writableCalendars: [CalendarInfo] { calendars.filter(\.isWritable) }
    /// 新建的日程放进哪个日历。没有能写的就是 nil。
    public var newEventCalendar: CalendarInfo? { writableCalendars.first(where: \.isDefault) ?? writableCalendars.first }

    /// 这件日程为什么一点都不能动。能动就是 nil。
    public func whyFixed(_ event: Event) -> CalendarError? {
        if calendar(event.fields.calendar)?.isWritable == false { return .calendarReadOnly }
        return event.isInvitation ? .invitation : nil
    }

    // MARK: 改

    /// 新建好的那件。没建成是 nil，原因在 `notice` 里。
    @discardableResult
    public func create(_ fields: EventFields) async -> Event? {
        await change(.create) { try await $0.create(fields) }
    }

    /// 改或删一件的结果。
    public enum Outcome: Hashable, Sendable {
        /// 做完了，是改好的那件，或者删掉的那件。
        case done(Event)
        /// 没做成，原因在 `notice` 里。
        case failed
        /// 还没做：做了就不能撤销。先问过用户，答应了再传 withoutUndo。
        case needsConsent(CalendarError)
    }

    @discardableResult
    public func update(
        _ event: Event, to fields: EventFields, scope: EditScope = .thisOnly, withoutUndo: Bool = false
    ) async -> Outcome {
        guard event.fields != fields else { return .done(event) }
        return await change(.update, asksFor: [.cannotUndo]) {
            try await $0.update(event, to: fields, scope: scope, withoutUndo: withoutUndo)
        }
    }

    @discardableResult
    public func delete(_ event: Event, scope: EditScope = .thisOnly, withoutUndo: Bool = false) async -> Outcome {
        await change(.delete, asksFor: [.cannotUndo, .hasAttendees, .leavesOwnChanges]) {
            try await $0.delete(event, scope: scope, withoutUndo: withoutUndo)
            return event
        }
    }

    private func change(
        _ action: Action, asksFor reasons: Set<CalendarError>, _ body: (CalendarEditor) async throws -> Event
    ) async -> Outcome {
        var reason: CalendarError?
        let result = await change(action) { editor -> Event? in
            do {
                return try await body(editor)
            } catch let error as CalendarError where reasons.contains(error) {
                reason = error
                return nil
            }
        }
        guard let reason else { return (result ?? nil).map(Outcome.done) ?? .failed }
        notice = nil
        return .needsConsent(reason)
    }

    public func undo() async { await step { try await $0.undo().map(Notice.undone) } }
    public func redo() async { await step { try await $0.redo().map(Notice.redone) } }

    private func change<T: Sendable>(_ action: Action, _ body: (CalendarEditor) async throws -> T) async -> T? {
        var result: T?
        var error: CalendarError?
        do {
            result = try await body(editor)
        } catch let caught {
            error = Self.wrap(caught)
        }
        history = await editor.history
        if let error { notice = .failed(action, error) } else { notice = history.undo.map(Notice.done) }
        await load()
        return result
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

    private static func minute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
