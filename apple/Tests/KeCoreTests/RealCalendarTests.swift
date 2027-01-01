import Foundation
import Testing

@testable import KeCore

/// 连着 iCloud、谷歌、Exchange 的真实日历时才会遇到的情况：别处加的参会人、正好同步进来的改动、app 写不了的规则。
@Suite struct 真实日历 {
    private static let friends = [Attendee(name: "我", isMe: true, isOrganizer: true), Attendee(name: "阿哲", status: .pending)]
    private static let january = DateInterval(
        start: CalendarDay(year: 2027, month: 1, day: 1).start(in: .gmt),
        end: CalendarDay(year: 2027, month: 2, day: 1).start(in: .gmt))

    private let memory = InMemoryCalendarStore(
        calendars: [CalendarInfo(id: "work", title: "工作", isDefault: true)], zone: .gmt)

    private func fields(_ title: String, day: Int = 5, _ recurrence: Recurrence? = nil) -> EventFields {
        let start = WallTime(day: CalendarDay(year: 2027, month: 1, day: day), hour: 9, minute: 0)
        return EventFields(
            title: title, time: .timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt), calendar: "work",
            recurrence: recurrence)
    }

    private func all() async throws -> [Event] {
        try await memory.events(in: Self.january).sorted(by: Event.inOrder(in: .gmt))
    }

    private func moved(_ event: Event, minutes: Int = 60) -> EventFields {
        var fields = event.fields
        fields.time = fields.time.moved(minutes: minutes, seenIn: .gmt)
        return fields
    }

    private func days(_ events: [Event]) -> [Int] {
        events.map { CalendarDay($0.fields.time.interval(in: .gmt).start, in: .gmt).day }
    }

    // MARK: 参会人

    @Test func 新建后别处加了参会人_撤销不会把它删掉() async throws {
        let editor = CalendarEditor(store: memory)
        let event = try await editor.create(fields("开会"))
        await memory.invite(Self.friends, to: event)
        let error = await #expect(throws: UndoError.self) { try await editor.undo() }
        #expect(error?.reason == .changedElsewhere)
        #expect(try await all().map(\.attendees) == [Self.friends])
    }

    @Test func 画面上还没有参会人_其实刚加上_也不能直接删() async throws {
        let editor = CalendarEditor(store: memory)
        let event = try await editor.create(fields("开会"))
        await memory.invite(Self.friends, to: event)
        await #expect(throws: CalendarError.cannotUndo([.attendees])) { try await editor.delete(event) }
        #expect(try await all().count == 1)
    }

    @Test(arguments: [(0, EditScope.thisOnly), (0, .thisAndFuture), (1, .thisOnly), (1, .thisAndFuture)])
    func 后面有一次加了参会人_删之前要先问(_ index: Int, _ scope: EditScope) async throws {
        let editor = CalendarEditor(store: memory)
        try await editor.create(fields("跑步", Recurrence(.daily, end: .count(5))))
        await memory.invite(Self.friends, to: try await all()[3])
        let before = try await all()
        await #expect(throws: CalendarError.cannotUndo([.attendees, .uneven])) {
            try await editor.delete(before[index], scope: scope)
        }
        #expect(try await all() == before)
        // 用户答应了就能删。
        try await editor.delete(before[index], scope: scope, withoutUndo: true)
        #expect(try await all().count == (scope == .thisOnly ? 4 : index))
    }

    @Test func 参会人在前面几次_删后面的只说不能撤销() async throws {
        let editor = CalendarEditor(store: memory)
        try await editor.create(fields("跑步", Recurrence(.daily, end: .count(5))))
        await memory.invite(Self.friends, to: try await all()[1])
        let before = try await all()
        for scope in [EditScope.thisOnly, .thisAndFuture] {
            await #expect(throws: CalendarError.cannotUndo([.uneven])) { try await editor.delete(before[3], scope: scope) }
            #expect(try await all() == before)
        }
        try await editor.delete(before[3], scope: .thisAndFuture, withoutUndo: true)
        #expect(try await all().map(\.attendees) == before.prefix(3).map(\.attendees))
    }

    @Test(arguments: [0, 1]) func 后面有一次加了参会人_不能改这次及以后_只改这次可以(_ index: Int) async throws {
        let editor = CalendarEditor(store: memory)
        try await editor.create(fields("跑步", Recurrence(.daily, end: .count(5))))
        await memory.invite(Self.friends, to: try await all()[3])
        let before = try await all()
        await #expect(throws: CalendarError.hasAttendees) {
            try await editor.update(before[index], to: moved(before[index]), scope: .thisAndFuture)
        }
        #expect(try await all() == before)
        try await editor.update(before[index], to: moved(before[index]))
        try await editor.undo()
        #expect(try await all().map(\.attendees) == before.map(\.attendees))
        #expect(try await all().map(\.fields) == before.map(\.fields))
    }

    @Test func 拆出去的那段有参会人_删前一段时系统会连带删掉它_也要先问() async throws {
        let editor = CalendarEditor(store: memory)
        try await editor.create(fields("跑步", Recurrence(.daily, end: .count(6))))
        let third = try await all()[3]
        try await editor.update(third, to: moved(third), scope: .thisAndFuture)
        await memory.invite(Self.friends, to: try await all()[5])
        let before = try await all()
        await #expect(throws: CalendarError.cannotUndo([.attendees, .laterPart, .leftover])) {
            try await editor.delete(before[1], scope: .thisAndFuture)
        }
        #expect(try await all() == before)
    }

    // MARK: 正好同步进来的改动

    /// 每做完第几次读写，就有一个改动从别处同步进来。
    private actor Busy: CalendarStore {
        private let inner: InMemoryCalendarStore
        private var count = 0
        private var arrivals: [Int: @Sendable (any CalendarTransaction) throws -> Void] = [:]

        init(_ inner: InMemoryCalendarStore) { self.inner = inner }

        func arrive(after turns: Int, _ change: @escaping @Sendable (any CalendarTransaction) throws -> Void) {
            arrivals[count + turns] = change
        }

        func access() async -> CalendarAccess { await inner.access() }
        func requestAccess() async throws -> CalendarAccess { await inner.requestAccess() }
        func changes() async -> AsyncStream<Void> { await inner.changes() }
        func perform<T: Sendable>(_ body: @Sendable (any CalendarTransaction) throws -> T) async throws -> T {
            let result = try await inner.perform(body)
            count += 1
            if let change = arrivals.removeValue(forKey: count) { try await inner.perform(change) }
            return result
        }
    }

    /// 别处把整组改了名字。
    private static func rename(_ series: String) -> @Sendable (any CalendarTransaction) throws -> Void {
        { calendar in
            guard let first = try calendar.first(ofSeries: series) else { return }
            var fields = first.fields
            fields.title = "别处改的"
            _ = try calendar.update(first, to: fields, scope: .thisAndFuture)
        }
    }

    private func two() async throws -> (Event, Event) {
        let rule = Recurrence(.daily, end: .count(3))
        _ = await memory.seed(fields("甲", day: 5, rule))
        _ = await memory.seed(fields("乙", day: 12, rule))
        let events = try await all()
        return (events[0], events[3])
    }

    @Test func 刚保存完_同步进来另一组的改动_撤销时不动它() async throws {
        let store = Busy(memory)
        let editor = CalendarEditor(store: store)
        let (mine, other) = try await two()
        await store.arrive(after: 1, Self.rename(other.id.series))
        try await editor.update(mine, to: moved(mine))
        try await editor.undo()
        #expect(try await all().map(\.fields.title) == ["甲", "甲", "甲", "别处改的", "别处改的", "别处改的"])
        #expect(try await all().first?.fields == mine.fields)
    }

    @Test func 刚撤销完_同步进来另一组的改动_核对时不动它() async throws {
        let store = Busy(memory)
        let editor = CalendarEditor(store: store)
        let (mine, other) = try await two()
        try await editor.update(mine, to: moved(mine))
        await store.arrive(after: 1, Self.rename(other.id.series))
        try await editor.undo()
        #expect(try await all().map(\.fields.title) == ["甲", "甲", "甲", "别处改的", "别处改的", "别处改的"])
        #expect(try await all().first?.fields == mine.fields)
    }

    @Test func 刚保存完_同步进来新的一组_撤销时不会删掉它() async throws {
        let store = Busy(memory)
        let editor = CalendarEditor(store: store)
        let (mine, _) = try await two()
        let new = fields("丙", day: 20, Recurrence(.daily, end: .count(2)))
        await store.arrive(after: 1) { _ = try $0.insert(new) }
        try await editor.update(mine, to: moved(mine))
        try await editor.undo()
        #expect(try await all().map(\.fields.title) == ["甲", "甲", "甲", "乙", "乙", "乙", "丙", "丙"])
    }

    @Test func 保存后换了编号_认不出来_就说出来_不留撤销() async throws {
        let store = Busy(memory)
        let editor = CalendarEditor(store: store)
        let wanted = fields("跑步", Recurrence(.daily, end: .count(4)))
        try await editor.create(wanted)
        let third = try await all()[2]
        // 拆出来的后半段，保存后马上换了编号。
        await store.arrive(after: 1) { calendar in
            let later = try calendar.events(in: Self.january, calendar: nil).first { $0.id.series != third.id.series }
            guard let later, let first = try calendar.first(ofSeries: later.id.series) else { return }
            try calendar.remove(series: first.id.series)
            _ = try calendar.insert(first.fields)
        }
        await #expect(throws: CalendarError.savedDifferently) {
            try await editor.update(third, to: moved(third), scope: .thisAndFuture)
        }
        #expect(await editor.history == EditHistory())
        #expect(try await editor.undo() == nil)
        #expect(try await all().count == 4)
    }

    // MARK: app 写不了的规则

    /// 每两周的周一和周日，一周从周日算起。谷歌日历里设了“一周从周日开始”就会这样写。
    private let sundays = Recurrence(.weekly, interval: 2, end: .count(6), weekdays: [.init(1), .init(7)], weekStart: 7)

    @Test func 一周从周日算起的规则_推算得对() async throws {
        _ = await memory.seed(fields("值班", day: 4, sundays))
        // 1 月 4 日是周一。这一周是 3 日到 9 日，下一次轮到的是 17 日到 23 日。
        #expect(days(try await all()) == [4, 17, 18, 31])
        #expect(Recurrence(.weekly, interval: 2, weekdays: [.init(1), .init(3)], weekStart: 7).weekStart == nil)
        #expect(Recurrence(.weekly, weekdays: [.init(1), .init(7)], weekStart: 7).weekStart == nil)
    }

    @Test func 一周从周日算起的规则_写不回去_所以不拆也不直接删() async throws {
        let editor = CalendarEditor(store: memory)
        _ = await memory.seed(fields("值班", day: 4, sundays))
        let before = try await all()
        await #expect(throws: CalendarError.ambiguousRecurrence) {
            try await editor.update(before[1], to: moved(before[1]), scope: .thisAndFuture)
        }
        await #expect(throws: CalendarError.cannotUndo([.rule])) { try await editor.delete(before[1]) }
        #expect(try await all() == before)
        // 整组一起改钟点、只改一次，都不用重写规则，可以撤销。
        for scope in [EditScope.thisAndFuture, .thisOnly] {
            try await editor.update(before[0], to: moved(before[0]), scope: scope)
            try await editor.undo()
            #expect(try await all().map(\.fields) == before.map(\.fields))
        }
        try await editor.delete(before[1], withoutUndo: true)
        #expect(try await all().count == 3)
    }
}
