import Foundation
import Testing

@testable import KeCore

private func memory(access: CalendarAccess = .full, answer: CalendarAccess = .full) -> InMemoryCalendarStore {
    InMemoryCalendarStore(
        calendars: [CalendarInfo(id: "work", title: "工作", isDefault: true)], zone: .gmt, access: access, answer: answer)
}

private func fields(_ title: String = "会", day: Int = 5, recurrence: Recurrence? = nil) -> EventFields {
    let start = WallTime(day: CalendarDay(year: 2027, month: 1, day: day), hour: 9, minute: 0)
    return EventFields(
        title: title, time: .timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt), calendar: "work",
        recurrence: recurrence)
}

private let january = DateInterval(
    start: CalendarDay(year: 2027, month: 1, day: 1).start(in: .gmt),
    end: CalendarDay(year: 2027, month: 2, day: 1).start(in: .gmt))

@Suite struct 权限 {
    @Test(arguments: [CalendarAccess.notDetermined, .denied, .restricted, .writeOnly])
    func 没有完整权限时读写都说清楚(_ access: CalendarAccess) async {
        let store = memory(access: access)
        await #expect(throws: CalendarError.noAccess(access)) { try await store.events(in: january) }
        // 只写权限读不到、也撤销不了，所以不写。
        await #expect(throws: CalendarError.noAccess(access)) { try await CalendarEditor(store: store).create(fields()) }
    }

    @Test func 只在没问过或只写时才会再问() async {
        #expect(await memory(access: .notDetermined, answer: .denied).requestAccess() == .denied)
        #expect(await memory(access: .notDetermined).requestAccess() == .full)
        #expect(await memory(access: .writeOnly).requestAccess() == .full)
        #expect(await memory(access: .denied).requestAccess() == .denied)
    }

    @Test func 权限收回后撤销失败_恢复后还能撤销() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        let event = try await editor.create(fields())
        try await editor.delete(event)
        await store.setAccess(.denied)
        let label = EditLabel(kind: .delete, title: "会")
        await #expect(throws: UndoError(label: label, isRedo: false, reason: .noAccess(.denied))) { try await editor.undo() }
        await store.setAccess(.full)
        #expect(try await editor.undo() == label)
        #expect(try await store.events(in: january).map(\.fields) == [fields()])
    }
}

@Suite struct 撤销失败 {
    @Test func 保存失败时日历不变_这一步还能再撤销() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        let event = try await editor.create(fields())
        var changed = fields()
        changed.title = "新"
        let new = changed
        await store.failNextSave(.saveFailed("磁盘满了"))
        await #expect(throws: CalendarError.saveFailed("磁盘满了")) { try await editor.update(event, to: new) }
        #expect(await editor.history.undo?.kind == .create)
        try await editor.update(event, to: new)
        await store.failNextSave(.saveFailed("磁盘满了"))
        await #expect(throws: UndoError.self) { try await editor.undo() }
        #expect(try await store.events(in: january).map(\.fields.title) == ["新"])
        try await editor.undo()
        #expect(try await store.events(in: january).map(\.fields.title) == ["会"])
    }

    @Test func 日历没了_删掉的日程恢复不了_要说出来() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        let event = try await editor.create(fields())
        try await editor.delete(event)
        await store.removeCalendar("work")
        let error = await #expect(throws: UndoError.self) { try await editor.undo() }
        #expect(error?.reason == .calendarNotFound)
        #expect(await editor.history.undo?.kind == .delete)
    }

    @Test func 撤销后存下来的不对_要说出来_之前的也不能再撤销() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        let event = try await editor.create(fields("甲"))
        try await editor.delete(event)
        await store.spoilNextSaves(1)
        let error = await #expect(throws: UndoError.self) { try await editor.undo() }
        #expect(error?.reason == .savedDifferently)
        #expect(await editor.history == EditHistory())
    }

    @Test func 存下来的不对_要说出来_还能撤销() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        await store.spoilNextSaves(1)
        await #expect(throws: CalendarError.savedDifferently) { try await editor.create(fields("甲")) }
        try await editor.undo()
        #expect(try await store.events(in: january).isEmpty)
        try await editor.create(fields("乙"))
        await store.spoilNextSaves(99)
        await #expect(throws: UndoError.self) {
            try await editor.undo()
            try await editor.redo()
        }
    }

    @Test func 连按撤销按顺序来() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        for day in 4...9 { try await editor.create(fields("第 \(day) 天", day: day)) }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 { group.addTask { _ = try? await editor.undo() } }
        }
        #expect(try await store.events(in: january).map(\.fields.title).sorted() == ["第 4 天", "第 5 天"])
        #expect(await editor.history.redo?.title == "第 6 天")
    }

    @Test func 新的改动会清掉重做() async throws {
        let editor = CalendarEditor(store: memory())
        try await editor.create(fields("甲"))
        try await editor.undo()
        #expect(await editor.history.redo != nil)
        try await editor.create(fields("乙"))
        #expect(await editor.history.redo == nil)
        #expect(try await editor.redo() == nil)
    }
}

@Suite struct 参会人 {
    private let mine = [Attendee(name: "我", isMe: true, isOrganizer: true), Attendee(name: "阿哲", status: .accepted)]
    private let theirs = [Attendee(name: "阿哲", isOrganizer: true), Attendee(name: "我", status: .pending, isMe: true)]

    @Test func 能读到_自己组织的能改时间_参会人不变() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        _ = await store.seed(fields(), attendees: mine)
        let event = try #require(try await store.events(in: january).first)
        #expect(event.attendees == mine)
        var changed = event.fields
        changed.time = changed.time.moved(days: 1, seenIn: .gmt)
        #expect(try await editor.update(event, to: changed).attendees == mine)
        try await editor.undo()
        #expect(try await store.events(in: january) == [event])
    }

    @Test func 别人的邀请不能改_有参会人的不能拆_没问过用户不能删() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        _ = await store.seed(fields("邀请"), attendees: theirs)
        _ = await store.seed(fields("例会", day: 6, recurrence: Recurrence(.daily, end: .count(3))), attendees: mine)
        let events = try await store.events(in: january).sorted(by: Event.inOrder(in: .gmt))
        var changed = events[0].fields
        changed.title = "新"
        let invitation = changed
        await #expect(throws: CalendarError.invitation) { try await editor.update(events[0], to: invitation) }
        for event in events {
            await #expect(throws: CalendarError.cannotUndo([.attendees])) { try await editor.delete(event) }
        }
        changed = events[2].fields
        changed.title = "新"
        let series = changed
        await #expect(throws: CalendarError.hasAttendees) {
            try await editor.update(events[2], to: series, scope: .thisAndFuture)
        }
        #expect(Set(try await store.events(in: january)) == Set(events))
    }

    @Test func 问过用户就能删_这一步和之前的都不再能撤销() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        _ = await store.seed(fields("开会"), attendees: mine)
        _ = await store.seed(fields("邀请", day: 7), attendees: theirs)
        let first = try await editor.create(fields("先建", day: 8))
        try await editor.create(fields("后建", day: 9))
        try await editor.undo()
        #expect(await editor.history.redo != nil)
        for title in ["开会", "邀请"] {
            let event = try #require(try await store.events(in: january).first { $0.fields.title == title })
            try await editor.delete(event, withoutUndo: true)
        }
        #expect(await editor.history == EditHistory())
        #expect(try await editor.undo() == nil)
        #expect(try await editor.redo() == nil)
        #expect(try await store.events(in: january) == [first])
        // 之后的改动照常能撤销。
        try await editor.delete(first)
        try await editor.undo()
        #expect(try await store.events(in: january).map(\.fields) == [first.fields])
    }

    @Test(arguments: [(EditScope.thisOnly, [6, 8]), (.thisAndFuture, [6])])
    func 重复的_只删这次或以后(_ scope: EditScope, _ left: [Int]) async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        _ = await store.seed(fields("例会", day: 6, recurrence: Recurrence(.daily, end: .count(3))), attendees: mine)
        let events = try await store.events(in: january).sorted(by: Event.inOrder(in: .gmt))
        try await editor.delete(events[1], scope: scope, withoutUndo: true)
        let now = try await store.events(in: january).sorted(by: Event.inOrder(in: .gmt))
        #expect(now.map { CalendarDay($0.fields.time.interval(in: .gmt).start, in: .gmt).day } == left)
        #expect(now.allSatisfy { $0.attendees == mine })
        #expect(await editor.history.undo == nil)
    }

    @Test func 没删成的_之前的记录还在() async throws {
        let store = memory()
        let editor = CalendarEditor(store: store)
        _ = await store.seed(fields("开会"), attendees: mine)
        let event = try #require(try await store.events(in: january).first)
        try await editor.create(fields("先建", day: 8))
        await store.failNextSave(.saveFailed("满了"))
        await #expect(throws: CalendarError.saveFailed("满了")) { try await editor.delete(event, withoutUndo: true) }
        #expect(await editor.history.undo?.title == "先建")
        try await editor.undo()
        #expect(try await store.events(in: january) == [event])
    }
}

@Suite struct 启动参数 {
    @Test func Mac_开发版不点名日历就只用虚构数据() {
        #expect(LaunchChoice(arguments: ["Ke"], isGuarded: true) == .sample(SampleOptions()))
        #expect(LaunchChoice(arguments: ["Ke", "--only-calendar="], isGuarded: true) == .sample(SampleOptions()))
        #expect(LaunchChoice(arguments: ["Ke", "--only-calendar=刻 测试"], isGuarded: true) == .system(only: "刻 测试"))
        #expect(
            LaunchChoice(arguments: ["Ke", "--only-calendar=刻 测试", "--sample-data"], isGuarded: true) == .sample(SampleOptions()))
    }

    @Test func 其他情况默认用系统日历() {
        #expect(LaunchChoice(arguments: ["Ke"], isGuarded: false) == .system(only: nil))
        #expect(LaunchChoice(arguments: ["Ke", "--sample-data"], isGuarded: false) == .sample(SampleOptions()))
        var options = SampleOptions()
        options.access = .denied
        options.week = .busy
        options.now = WallTime(day: CalendarDay(year: 2026, month: 12, day: 30), hour: 10, minute: 20)
        options.view = .week
        options.isLocked = true
        options.isDark = true
        let arguments = [
            "Ke", "--sample-data", "--sample-access=denied", "--sample-week=busy", "--sample-now=2026-12-30T10:20",
            "--sample-view=week", "--sample-locked", "--sample-look=dark",
        ]
        #expect(LaunchChoice(arguments: arguments, isGuarded: false) == .sample(options))
    }
}
