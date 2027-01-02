import Foundation
import Observation

/// 一页日程，和对它的所有操作。界面只读这里的状态、调用这里的方法。
@MainActor
@Observable
public final class CalendarModel {
    public enum Action: Hashable, Sendable { case load, access, create, update, delete, undo(EditLabel), redo(EditLabel) }

    /// 要告诉用户的一件事。怎么说由界面决定。
    public enum Notice: Hashable, Sendable {
        case done(EditLabel)
        case undone(EditLabel)
        case redone(EditLabel)
        case failed(Action, CalendarError)
    }

    public private(set) var access: CalendarAccess?
    /// 正在看的一页。手头已经有内容就马上换过去，没有就等读好了再换，中间不会空一下。
    public private(set) var page: Page
    /// 自己选过的那天。总在画面上；没有选过就是空的。
    public private(set) var picked: CalendarDay?
    public private(set) var zone: TimeZone
    /// 现在，精确到分钟。时间走动时自己会变。
    public private(set) var now: Date
    /// 这一页的日程，按开始排好，换成这一页里的位置。
    public private(set) var items: [DayItem] = []
    public var events: [Event] { items.map(\.event) }
    /// The page and its neighbours as they were read last. nil before the first read.
    private var shelf: Shelf?
    /// 从今天往后的，按今天所在的那一周算位置，给大字用。和翻到了哪一页无关。
    public private(set) var ahead: [DayItem] = []
    public private(set) var calendars: [CalendarInfo] = []
    public private(set) var history = EditHistory()
    public private(set) var isLoaded = false
    public var notice: Notice?

    @ObservationIgnored private let store: any CalendarStore
    @ObservationIgnored private let editor: CalendarEditor
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var loads = 0
    /// 月视图的大字往后找多少天：半年。
    private static let farthest = 183
    /// 要看的一页，和要选中的那天。连着翻几页时，不等前一次读完。
    @ObservationIgnored private var wanted: (page: Page, picked: CalendarDay?)
    /// Something is being written or dragged on this page, so midnight must not turn it.
    @ObservationIgnored public var isPageHeld: () -> Bool = { false }

    /// - kind: what the page shows at first.
    /// - day: the day it opens on. nil is today.
    public init(
        store: any CalendarStore, zone: TimeZone, opening kind: Page.Kind = .day, on day: CalendarDay? = nil,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.zone = zone
        self.clock = clock
        editor = CalendarEditor(store: store)
        let today = CalendarDay(clock(), in: zone)
        let page = Page(kind, containing: day ?? today)
        (now, self.page, wanted) = (Self.minute(clock()), page, (page, day == today ? nil : day))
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

    /// 时间走了，或者被人调了。过了零点，“接下来”和“今天”都要重新读；正看着这一周、这个月的，跟着换。
    public func clockChanged() async {
        let new = Self.minute(clock())
        guard new != now else { return }
        let day = today
        await followToday {
            now = new
            // 选的是今天，过了零点就还是跟着今天走。
            if wanted.picked == day { wanted.picked = nil }
        }
    }

    public func load() async {
        loads += 1
        let turn = loads
        let page = wanted.page
        let stretch = Shelf.Stretch(around: page, in: zone)
        let home = homeRuler
        let horizon = page.kind == .month ? today.adding(days: Self.farthest) : thisWeek.adding(weeks: 2).monday
        let soon = DateInterval(start: today.start(in: zone), end: horizon.start(in: zone))
        let access = await store.access()
        var found: (calendars: [CalendarInfo], shelf: Shelf, ahead: [DayItem]) = ([], Shelf(stretch, []), [])
        var failure: CalendarError?
        if access == .full {
            do {
                // Counting the minutes of hundreds of events takes long enough to be seen, so it is done where they are read.
                found = try await store.perform {
                    (
                        $0.calendars(), Shelf(stretch, try $0.events(in: stretch.interval, calendar: nil)),
                        try $0.events(in: soon, calendar: nil).map(home.item).sorted(by: DayItem.inOrder)
                    )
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
            wanted = (self.page, picked)
            notice = .failed(.load, failure)
            return
        }
        // Most reads bring nothing new. Saying so would draw the whole page again.
        if calendars != found.calendars { calendars = found.calendars }
        if ahead != found.ahead { ahead = found.ahead }
        if shelf != found.shelf { shelf = found.shelf }
        put(page, from: found.shelf)
    }

    private func put(_ page: Page, from shelf: Shelf) {
        let new = shelf.items(on: page)
        if self.page != page { self.page = page }
        picked = wanted.picked.flatMap { page.shows($0) ? $0 : nil }
        if items != new { items = new }
    }

    /// The events of a page next to this one, placed by its own ruler. Empty when it has not been read.
    public func items(on page: Page) -> [DayItem] {
        if page == self.page { return items }
        return shelf.flatMap { $0.covers(page, in: zone) ? $0.items(on: page) : nil } ?? []
    }

    public func requestAccess() async {
        do {
            access = try await store.requestAccess()
        } catch {
            notice = .failed(.access, Self.wrap(error))
        }
        await load()
    }

    /// 翻到某一页，顺便选中一天。
    public func show(_ page: Page, picking day: CalendarDay? = nil) async {
        wanted = (page, day)
        if let shelf, shelf.covers(page, in: zone) { put(page, from: shelf) }
        await load()
    }

    /// 往后翻几页，一页就是一天、一周或者一个月。停在同一个星期几、同一个几号上。
    public func step(_ pages: Int) async {
        let day = wanted.page.turned(pages, from: chosen(wanted.page, wanted.picked))
        await show(wanted.page.adding(pages), picking: day == today ? nil : day)
    }
    public func showToday() async { await show(home(wanted.page.kind)) }

    /// 日、周、月来回切：从选中的那天去，回来还是那天。
    public func flip(to kind: Page.Kind) async {
        guard kind != wanted.page.kind else { return }
        let day = chosen(wanted.page, wanted.picked)
        await show(Page(kind, containing: day), picking: day == today ? nil : day)
    }

    /// 选中画面上的一天。nil 是不选，回到平常看的那天。
    public func pick(_ day: CalendarDay?) {
        guard day.map(wanted.page.shows) ?? true else { return }
        wanted.picked = day
        if wanted.page == page { picked = day }
    }

    /// 选中一天。画面上没有这天，就翻过去。
    public func go(to day: CalendarDay) async {
        if wanted.page.shows(day) { pick(day) } else { await show(Page(wanted.page.kind, containing: day), picking: day) }
    }

    /// 正说着的那天：选过的；没有选过，就是今天，今天不在这一页就是第一天。
    public var chosen: CalendarDay { chosen(page, picked) }
    private func chosen(_ page: Page, _ picked: CalendarDay?) -> CalendarDay {
        picked ?? (isHome(page) ? today : page.first)
    }

    public func zoneChanged(to zone: TimeZone) async {
        await followToday {
            self.zone = zone
            now = Self.minute(clock())
        }
    }

    /// 换了时区或者过了零点，今天可能是另一天。正看着今天这一页的，跟着换。
    private func followToday(_ change: () -> Void) async {
        let (old, isHome) = ((today, zone), isHome(wanted.page))
        change()
        guard (today, zone) != old else { return }
        if isHome {
            if isPageHeld() { wanted.picked = wanted.picked ?? old.0 } else { wanted.page = home(wanted.page.kind) }
        }
        await load()
    }

    public var today: CalendarDay { CalendarDay(now, in: zone) }
    public var thisWeek: Week { Week(containing: today) }
    /// 正看着今天所在的那一页。
    public var isHome: Bool { isHome(page) }
    private func home(_ kind: Page.Kind) -> Page { Page(kind, containing: today) }
    private func isHome(_ page: Page) -> Bool { page.has(today) }
    /// 正在看的一页的尺子，和今天所在那一周的尺子。
    public var ruler: DayRuler { DayRuler(week: page.weeks[0], zone: zone) }
    public var homeRuler: DayRuler { DayRuler(week: thisWeek, zone: zone) }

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
        case needsConsent(Set<CalendarError.Loss>)
    }

    @discardableResult
    public func update(
        _ event: Event, to fields: EventFields, scope: EditScope = .thisOnly, withoutUndo: Bool = false
    ) async -> Outcome {
        guard event.fields != fields else { return .done(event) }
        return await asking(.update) {
            try await $0.update(event, to: fields, scope: scope, withoutUndo: withoutUndo)
        }
    }

    @discardableResult
    public func delete(_ event: Event, scope: EditScope = .thisOnly, withoutUndo: Bool = false) async -> Outcome {
        await asking(.delete) {
            try await $0.delete(event, scope: scope, withoutUndo: withoutUndo)
            return event
        }
    }

    private func asking(_ action: Action, _ body: (CalendarEditor) async throws -> Event) async -> Outcome {
        var losses: Set<CalendarError.Loss>?
        let result = await change(action) { editor -> Event? in
            do {
                return try await body(editor)
            } catch CalendarError.cannotUndo(let found) {
                losses = found
                return nil
            }
        }
        guard let losses else { return (result ?? nil).map(Outcome.done) ?? .failed }
        notice = nil
        return .needsConsent(losses)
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
