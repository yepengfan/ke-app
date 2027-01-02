import KeCore
import KeLayout
import Testing

@testable import KeUI

/// 月视图里的每个入口，走的是和周视图同一套规则：该问的先问，不让改的不改，没答应就什么都不动。不开窗口。
@Suite struct AskFirstInMonthTests {
    /// 在月视图里能改一件日程的几种办法。
    nonisolated enum Way: CaseIterable {
        /// 拖到后一天，⌥⌘→，旁白的“推后一天”，细节里的“编辑”。
        case drag, keys, voiceOver, edit
    }

    /// 什么样的重复日程，改以后各次就恢复不了。
    nonisolated enum Untidy: CaseIterable { case movedBefore, removedAfter }

    private let store = InMemoryCalendarStore(
        calendars: [CalendarInfo(id: "work", title: "工作", isDefault: true)], zone: .gmt)
    private let daily = Recurrence(.daily, end: .count(5))

    /// 停在 1 月 4 日周一，看着整个 1 月。
    private func open(_ recurrence: Recurrence? = nil) async throws -> Desk {
        let start = WallTime(day: CalendarDay(year: 2027, month: 1, day: 4), hour: 9, minute: 0)
        let time = EventTime.timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt)
        _ = await store.seed(EventFields(title: "跑步", time: time, calendar: "work", recurrence: recurrence))
        let now = start.date(in: .gmt)
        let desk = Desk(model: CalendarModel(store: store, zone: .gmt, opening: .week, clock: { now }))
        await desk.model.load()
        await desk.model.flip(to: .month)
        try #require(desk.model.page.kind == .month)
        return desk
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }

    private func change(_ item: DayItem, _ way: Way, in desk: Desk) {
        switch way {
        case .drag: desk.drop(item, at: item.start + DayRuler.day..<item.end + DayRuler.day)
        case .keys:
            desk.open = BlockID(event: item.id, day: item.days.lowerBound)
            desk.nudgeOpen(days: 1)
        case .voiceOver: desk.nudge(item, days: 1)
        case .edit:
            desk.edit(item.event)
            var fields = item.event.fields
            fields.title = "慢跑"
            desk.propose(.update(item.event, fields))
        }
    }

    /// 问了改哪些，选“改这次及以后”。
    private func changeFuture(_ item: DayItem, _ way: Way, in desk: Desk) throws {
        change(item, way, in: desk)
        guard case .scope(let change) = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        desk.proceed(change, .thisAndFuture)
    }

    private func untidy(_ kind: Untidy) async throws -> Desk {
        let desk = try await open(daily)
        switch kind {
        case .movedBefore:
            var fields = desk.model.events[0].fields
            fields.time = fields.time.moved(minutes: 45, seenIn: .gmt)
            await desk.model.update(desk.model.events[0], to: fields)
        case .removedAfter: await desk.model.delete(desk.model.events[3])
        }
        try #require(desk.model.history.undo != nil)
        desk.model.notice = nil
        return desk
    }

    // MARK: 改

    @Test(arguments: Way.allCases) func 单件_直接改_能撤销也能重做(_ way: Way) async throws {
        let desk = try await open()
        let before = desk.model.events
        change(desk.items[0], way, in: desk)
        #expect(desk.question == nil)
        try await wait { desk.toast != nil }
        #expect(desk.toast?.next == .undo)
        let after = desk.model.events
        #expect(after != before)
        await desk.undo()
        #expect(desk.model.events == before)
        #expect(desk.toast?.next == .redo)
        await desk.redo()
        #expect(desk.model.events == after)
        #expect(desk.model.page.kind == .month)
    }

    @Test func 到头了_挪不动_细节照样开着_下次拖也不会自己弹出细节() async throws {
        let desk = try await open()
        await desk.model.flip(to: .week)
        let monday = desk.items[0]
        desk.open = BlockID(event: monday.id, day: 0)
        // 已经是最短的了。
        desk.nudge(monday, .bottom, minutes: -45)
        try await wait { desk.target != nil }
        let short = desk.items[0]
        desk.open = BlockID(event: short.id, day: 0)
        desk.nudge(short, .bottom, minutes: -15)
        #expect(desk.open?.event == short.id)
        desk.open = nil
        let turn = desk.target?.turn
        change(short, .drag, in: desk)
        try await wait { desk.target?.turn != turn }
        #expect(desk.items[0].days == 1...1)
        #expect(desk.target?.isOpening == false)
    }

    @Test(arguments: Way.allCases) func 重复的_先问改哪些_取消就放回去(_ way: Way) async throws {
        let desk = try await open(daily)
        let before = desk.items
        change(before[1], way, in: desk)
        guard case .scope = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        #expect(desk.model.events == before.map(\.event))
        desk.cancelQuestion()
        #expect(desk.items == before)
        #expect(desk.toast == nil)
        #expect(desk.model.history == EditHistory())
    }

    @Test(arguments: Way.allCases, Untidy.allCases)
    func 有单独改过或删过的_改以后各次_先说不能撤销_不答应就什么都不动(_ way: Way, _ kind: Untidy) async throws {
        let desk = try await untidy(kind)
        let (before, history) = (desk.items, desk.model.history)
        try changeFuture(before[1], way, in: desk)
        try await wait { desk.question != nil }
        guard case .forGood(_, .thisAndFuture, [.uneven]) = desk.question else {
            Issue.record("没有问能不能接受不能撤销")
            return
        }
        #expect(desk.model.events == before.map(\.event))
        desk.cancelQuestion()
        #expect(desk.items == before)
        #expect(desk.model.history == history)
        #expect(desk.toast == nil)
    }

    @Test(arguments: Way.allCases, Untidy.allCases)
    func 有单独改过或删过的_答应了才改_改完不再说能撤销(_ way: Way, _ kind: Untidy) async throws {
        let desk = try await untidy(kind)
        let (before, item, starts) = (desk.model.events, desk.items[1], desk.items.map { $0.days.lowerBound })
        try changeFuture(item, way, in: desk)
        try await wait { desk.question != nil }
        guard case .forGood(let change, let scope, _) = desk.question else {
            Issue.record("问得不对")
            return
        }
        desk.proceedForGood(change, scope)
        try await wait { desk.toast != nil }
        #expect(desk.toast?.next == nil)
        #expect(desk.model.history == EditHistory())
        #expect(desk.model.events.map(\.fields.title) == before.indices.map { $0 > 0 && way == .edit ? "慢跑" : "跑步" })
        let days = desk.items.map { $0.days.lowerBound }
        #expect(days == starts.enumerated().map { $0 > 0 && way != .edit ? $1 + 1 : $1 })
        // 键盘挪的，细节跟着它到新的那天，中间问过也一样。
        try await wait { desk.target != nil }
        #expect(desk.target?.isOpening == (way == .keys))
    }

    @Test(arguments: Way.allCases) func 从单独改过的那次改以后各次_不让改_说从哪天起可以(_ way: Way) async throws {
        let desk = try await untidy(.movedBefore)
        let (before, history) = (desk.items, desk.model.history)
        try changeFuture(before[0], way, in: desk)
        try await wait { desk.model.notice != nil && desk.held == nil }
        #expect(desk.model.notice == .failed(.update, .hasOwnChanges(next: CalendarDay(year: 2027, month: 1, day: 5))))
        #expect(desk.question == nil)
        #expect(desk.items == before)
        #expect(desk.model.history == history)
    }

    // MARK: 删

    @Test func 删单件_先问_取消就还在_删了能撤销() async throws {
        let desk = try await open()
        let before = desk.model.events
        desk.propose(.delete(before[0]))
        guard case .delete(let event) = desk.question else {
            Issue.record("没有先问")
            return
        }
        desk.cancelQuestion()
        #expect(desk.model.events == before)
        desk.proceed(.delete(event), .thisOnly)
        try await wait { desk.toast != nil }
        #expect(desk.model.events.isEmpty)
        await desk.undo()
        #expect(desk.model.events.map(\.fields) == before.map(\.fields))
    }

    @Test(arguments: Untidy.allCases) func 删以后各次_有单独改过或删过的_再问一次能不能接受不能撤销(_ kind: Untidy) async throws {
        let desk = try await untidy(kind)
        let (before, history) = (desk.model.events, desk.model.history)
        desk.propose(.delete(before[1]))
        guard case .scope(let change) = desk.question else {
            Issue.record("没有问删哪些")
            return
        }
        desk.proceed(change, .thisAndFuture)
        try await wait { desk.question != nil }
        guard case .forGood(.delete, .thisAndFuture, [.uneven]) = desk.question else {
            Issue.record("没有问能不能接受不能撤销")
            return
        }
        desk.cancelQuestion()
        #expect(desk.model.events == before)
        #expect(desk.model.history == history)
        desk.proceedForGood(change, .thisAndFuture)
        try await wait { desk.toast != nil }
        #expect(desk.model.events.map(\.id) == [before[0].id])
        #expect(desk.toast?.next == nil)
        #expect(desk.model.history == EditHistory())
    }

    // MARK: 撤销

    @Test func 撤销恢复不了整组_什么都不改_说清楚() async throws {
        let desk = try await open(daily)
        var fields = desk.model.events[0].fields
        fields.title = "慢跑"
        await desk.model.update(desk.model.events[0], to: fields, scope: .thisAndFuture)
        // 后来单独挪过第一次，挪回来也一样。
        change(desk.items[0], .drag, in: desk)
        guard case .scope(let change) = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        desk.proceed(change, .thisOnly)
        try await wait { desk.toast != nil }
        await desk.undo()
        let before = desk.model.events
        #expect(before.map(\.fields.title) == Array(repeating: "慢跑", count: 5))
        await desk.undo()
        guard case .failed(let action, .cannotRestore) = desk.model.notice else {
            Issue.record("没有说撤销不了")
            return
        }
        #expect(Wording.title(of: action, .cannotRestore) == "这一步撤销不了")
        #expect(desk.model.events == before)
        #expect(desk.model.history.undo == nil)
    }

    @Test func 正在问的时候_菜单里的键不绕过去() async throws {
        let desk = try await open()
        change(desk.items[0], .drag, in: desk)
        try await wait { desk.toast != nil }
        let (before, history) = (desk.model.events, desk.model.history)
        desk.propose(.delete(before[0]))
        desk.openNext(1)
        desk.open = BlockID(event: desk.items[0].id, day: desk.items[0].days.lowerBound)
        desk.nudgeOpen(days: 1)
        await desk.undo()
        guard case .delete = desk.question else {
            Issue.record("问题被换掉了")
            return
        }
        #expect(desk.target?.isOpening != true)
        #expect(desk.model.events == before)
        #expect(desk.model.history == history)
    }
}
