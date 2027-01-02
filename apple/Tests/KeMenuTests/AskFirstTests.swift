import KeCore
import SwiftUI
import Testing

@testable import KeUI

/// 动手之前该说的都说了，没答应就什么都不动。不开窗口。
@Suite struct AskFirstTests {
    private let store = InMemoryCalendarStore(
        calendars: [CalendarInfo(id: "work", title: "工作", isDefault: true)], zone: .gmt)

    private func open(_ recurrence: Recurrence? = nil) async throws -> Desk {
        let start = WallTime(day: CalendarDay(year: 2027, month: 1, day: 4), hour: 9, minute: 0)
        let time = EventTime.timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt)
        _ = await store.seed(EventFields(title: "跑步", time: time, calendar: "work", recurrence: recurrence))
        let now = start.date(in: .gmt)
        let desk = Desk(model: CalendarModel(store: store, zone: .gmt, opening: .week, clock: { now }))
        await desk.model.load()
        return desk
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }

    @Test func 单件_先说有的内容补不回来_答应了才删() async throws {
        let desk = try await open()
        desk.propose(.delete(desk.model.events[0]))
        guard case .delete(let event) = desk.question else {
            Issue.record("没有先问")
            return
        }
        desk.cancelQuestion()
        #expect(desk.model.events.count == 1)
        desk.proceed(.delete(event), .thisOnly)
        try await wait { desk.toast != nil }
        #expect(desk.model.events.isEmpty)
        #expect(desk.toast?.next == .undo)
    }

    @Test func 后面有一次加了参会人_删的时候改问能不能接受不能撤销() async throws {
        let desk = try await open(Recurrence(.daily, end: .count(5)))
        let friends = [Attendee(name: "我", isMe: true, isOrganizer: true), Attendee(name: "阿哲")]
        await store.invite(friends, to: desk.model.events[3])
        await desk.model.load()
        desk.proceed(.delete(desk.model.events[1]), .thisAndFuture)
        try await wait { desk.question != nil }
        guard case .forGood(let change, let scope, [.attendees, .uneven]) = desk.question else {
            Issue.record("问得不对")
            return
        }
        #expect(desk.model.notice == nil)
        #expect(desk.model.events.count == 5)
        desk.proceedForGood(change, scope)
        try await wait { desk.toast != nil }
        #expect(desk.model.events.count == 1)
        #expect(desk.toast?.next == nil)
    }

    /// 每天一次，共 5 次，第一次单独挪过。
    private func untidy() async throws -> Desk {
        let desk = try await open(Recurrence(.daily, end: .count(5)))
        var fields = desk.model.events[0].fields
        fields.time = fields.time.moved(minutes: 45, seenIn: .gmt)
        await desk.model.update(desk.model.events[0], to: fields)
        #expect(desk.model.history.undo != nil)
        return desk
    }

    @Test func 前面有一次单独改过_拖动以后各次_先问_不答应就放回去() async throws {
        let desk = try await untidy()
        let before = desk.model.events
        let item = desk.items[1]
        desk.drop(item, at: item.start + 60..<item.end + 60)
        guard case .scope(let change) = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        desk.proceed(change, .thisAndFuture)
        try await wait { desk.question != nil }
        guard case .forGood(_, .thisAndFuture, [.uneven]) = desk.question else {
            Issue.record("没有问能不能接受不能撤销")
            return
        }
        // 问的时候，拖着的那件停在新位置上。
        #expect(desk.item(item.id)?.start == item.start + 60)
        desk.cancelQuestion()
        #expect(desk.item(item.id)?.start == item.start)
        #expect(desk.model.events == before)
        #expect(desk.model.history.undo != nil)
    }

    @Test func 前面有一次单独改过_答应了就改_提示里没有撤销_之前的也不能再撤销() async throws {
        let desk = try await untidy()
        let event = desk.model.events[1]
        var fields = event.fields
        fields.title = "慢跑"
        desk.proceed(.update(event, fields), .thisAndFuture)
        try await wait { desk.question != nil }
        guard case .forGood(let change, let scope, [.uneven]) = desk.question else {
            Issue.record("问得不对")
            return
        }
        desk.proceedForGood(change, scope)
        try await wait { desk.toast != nil }
        #expect(desk.model.events.map(\.fields.title) == ["跑步", "慢跑", "慢跑", "慢跑", "慢跑"])
        #expect(desk.toast?.next == nil)
        #expect(desk.model.history == EditHistory())
        #expect(desk.model.notice == nil)
    }

    @Test func 从单独改过的那次开始改以后各次_不让改_说从哪天起可以() async throws {
        let desk = try await untidy()
        let before = desk.model.events
        var fields = before[0].fields
        fields.title = "慢跑"
        desk.model.notice = nil
        desk.proceed(.update(before[0], fields), .thisAndFuture)
        try await wait { desk.model.notice != nil && desk.question == nil }
        let next = CalendarDay(year: 2027, month: 1, day: 5)
        #expect(desk.model.notice == .failed(.update, .hasOwnChanges(next: next)))
        #expect(Wording.reason(.hasOwnChanges(next: next), of: .update, today: desk.model.today).contains("1 月 5 日"))
        #expect(desk.model.events == before)
    }

    @Test func 整组都整齐_改以后各次不用多问_提示里能撤销() async throws {
        let desk = try await open(Recurrence(.daily, end: .count(5)))
        let event = desk.model.events[4]
        var fields = event.fields
        fields.title = "慢跑"
        desk.proceed(.update(event, fields), .thisAndFuture)
        try await wait { desk.toast != nil || desk.question != nil }
        #expect(desk.question == nil)
        #expect(desk.toast?.next == .undo)
    }

    /// 删这次及以后，返回动手之前说的话。
    private func asked(_ desk: Desk, deleting event: Event) async throws -> String {
        let before = desk.model.events
        desk.proceed(.delete(event), .thisAndFuture)
        try await wait { desk.question != nil || desk.toast != nil }
        #expect(desk.model.events == before)
        guard case .forGood(let change, _, let reasons) = desk.question else {
            Issue.record("没有先问")
            return ""
        }
        return Wording.forGood(change.event, reasons)
    }

    @Test(arguments: [nil, 1, 5]) func 连带删掉后面拆开的那段_有没有参会人都要说(_ guest: Int?) async throws {
        let desk = try await open(Recurrence(.daily, end: .count(7)))
        let later = desk.model.events[4]
        var fields = later.fields
        fields.title = "慢跑"
        await desk.model.update(later, to: fields, scope: .thisAndFuture)
        fields = desk.model.events[4].fields
        fields.time = fields.time.moved(minutes: 45, seenIn: .gmt)
        await desk.model.update(desk.model.events[4], to: fields)
        if let guest {
            let friends = [Attendee(name: "我", isMe: true, isOrganizer: true), Attendee(name: "阿哲")]
            await store.invite(friends, to: desk.model.events[guest])
            await desk.model.load()
        }
        let said = try await asked(desk, deleting: desk.model.events[1])
        #expect(said.contains("后面以前拆开过，也会一起删。其中单独改过的一次会留下来"))
        #expect(said.contains("参会人") == (guest != nil))
        #expect(said.contains("之前的改动也不能再撤销"))
    }

    @Test func 没动过的重复日程_规则写不回去_不说成单独改过() async throws {
        let sundays = Recurrence(.weekly, interval: 2, end: .count(6), weekdays: [.init(1), .init(7)], weekStart: 7)
        let desk = try await open(sundays)
        let said = try await asked(desk, deleting: desk.model.events[0])
        #expect(!said.contains("单独改过"))
        #expect(said.contains("重复规则"))
    }
}
