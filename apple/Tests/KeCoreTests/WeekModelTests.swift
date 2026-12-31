import Foundation
import Testing

@testable import KeCore

@MainActor
@Suite struct 一周的状态 {
    /// 2027 年 1 月 5 日，周二，上午 10:20。
    nonisolated private static let now = WallTime(day: CalendarDay(year: 2027, month: 1, day: 5), hour: 10, minute: 20)
        .date(in: .gmt)

    private func open(
        access: CalendarAccess = .full, answer: CalendarAccess = .full
    ) async -> (WeekModel, InMemoryCalendarStore) {
        let store = await InMemoryCalendarStore.sample(now: Self.now, zone: .gmt, access: access, answer: answer)
        let model = WeekModel(store: store, zone: .gmt) { Self.now }
        await model.load()
        return (model, store)
    }

    private func find(_ title: String, _ model: WeekModel) throws -> Event {
        try #require(model.events.first { $0.fields.title == title })
    }

    @Test func 打开就是这一周() async throws {
        let (model, _) = await open()
        #expect(model.week.monday == CalendarDay(year: 2027, month: 1, day: 4))
        #expect(model.events(on: model.today).map(\.fields.title) == ["小林来上海", "站会", "牙医复诊", "写年终总结", "和法务对条款"])
        #expect(model.events(on: model.week.days[4]).map(\.fields.title) == ["元旦", "跨年晚饭", "站会"])
        #expect(model.agenda.bars.count == 2)
        await model.show(model.week.adding(weeks: 1))
        #expect(model.events.map(\.fields.title) == Array(repeating: "站会", count: 5))
    }

    @Test func 第一次打开_允许后才有内容() async {
        let (model, _) = await open(access: .notDetermined)
        #expect(model.access == .notDetermined)
        #expect(model.events.isEmpty)
        #expect(model.notice == nil)
        await model.requestAccess()
        #expect(model.access == .full)
        #expect(!model.events.isEmpty)
    }

    @Test func 拒绝后没有内容_也不报错() async {
        let (model, _) = await open(access: .notDetermined, answer: .denied)
        await model.requestAccess()
        #expect(model.access == .denied)
        #expect(model.events.isEmpty)
        #expect(model.notice == nil)
    }

    @Test func 新建_挪动_删除_逐步撤销() async throws {
        let (model, _) = await open()
        let before = model.events
        var draft = try #require(model.draft())
        #expect(draft.start == WallTime(day: model.today, hour: 11, minute: 0).date(in: .gmt))
        #expect(!draft.canSave)
        draft.title = " 买菜 "
        #expect(draft.canSave)
        #expect(await model.create(draft.fields))
        #expect(model.notice == .done(EditLabel(kind: .create, title: "买菜")))
        #expect(await model.move(try find("买菜", model), days: 1, minutes: 15))
        #expect(model.events(on: model.week.days[2]).contains { $0.fields.title == "买菜" })
        #expect(await model.delete(try find("买菜", model)))
        #expect(!model.events.contains { $0.fields.title == "买菜" })
        await model.undo()
        #expect(model.notice == .undone(EditLabel(kind: .delete, title: "买菜")))
        await model.undo()
        #expect(model.events(on: model.today).contains { $0.fields.title == "买菜" })
        await model.undo()
        #expect(model.events == before)
        #expect(model.history.undo == nil)
        #expect(model.history.redo?.kind == .create)
    }

    @Test func 权限收回_改动失败要说_页面换成没有权限() async throws {
        let (model, store) = await open()
        let event = try find("羽毛球", model)
        await store.setAccess(.denied)
        #expect(await model.delete(event) == false)
        #expect(model.notice == .failed(.delete, .noAccess(.denied)))
        #expect(model.access == .denied)
        #expect(model.events.isEmpty)
    }

    @Test func 改动失败时日程还在() async throws {
        let (model, _) = await open()
        let event = try find("羽毛球", model)
        var gone = event.fields
        gone.calendar = "没有"
        #expect(await model.update(event, to: gone) == false)
        #expect(model.notice == .failed(.update, .calendarNotFound))
        #expect(model.events.contains(event))
    }

    @Test func 别处一改就刷新() async throws {
        let (model, store) = await open()
        let task = Task { await model.run() }
        defer { task.cancel() }
        var fields = try find("羽毛球", model).fields
        fields.title = "别处加的"
        let added = fields
        // run 要先订阅好变化。
        while !model.events.contains(where: { $0.fields.title == "别处加的" }) {
            try await store.perform { _ = try $0.insert(added) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func 没有能写的日历时不能新建() async {
        let store = InMemoryCalendarStore(calendars: [CalendarInfo(id: "a", title: "订阅", isWritable: false)], zone: .gmt)
        let model = WeekModel(store: store, zone: .gmt) { Self.now }
        await model.load()
        #expect(model.draft() == nil)
    }
}

@Suite struct 草稿 {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai") ?? .gmt
    private let day = CalendarDay(year: 2027, month: 1, day: 5)

    private func event(_ time: EventTime) -> Event {
        Event(id: EventID(series: "a"), fields: EventFields(title: "会", time: time, calendar: "work", notes: "备注"))
    }

    @Test func 什么都不改就和原来一样() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let nine = WallTime(day: day, hour: 9, minute: 0)
        let times: [EventTime] = [
            .timed(nine.date(in: tokyo), nine.adding(minutes: 45).date(in: tokyo), tokyo),
            .floating(start: nine, end: nine.adding(minutes: 45)), .allDay(first: day, last: day.adding(days: 2)),
        ]
        for time in times { #expect(EventDraft(event(time), zone: shanghai).fields == event(time).fields) }
    }

    @Test func 改开始时_结束跟着走() {
        let nine = WallTime(day: day, hour: 9, minute: 0)
        var draft = EventDraft(event(.floating(start: nine, end: nine.adding(minutes: 45))), zone: shanghai)
        draft.setStart(nine.adding(days: 1, minutes: 30).date(in: shanghai))
        #expect(
            draft.fields.time == .floating(start: nine.adding(days: 1, minutes: 30), end: nine.adding(days: 1, minutes: 75)))
        var allDay = EventDraft(event(.allDay(first: day, last: day.adding(days: 2))), zone: shanghai)
        allDay.setStart(day.adding(days: 1).start(in: shanghai))
        #expect(allDay.fields.time == .allDay(first: day.adding(days: 1), last: day.adding(days: 3)))
    }

    @Test func 结束早于开始不能存() {
        var draft = EventDraft(newIn: "work", on: day, now: day.start(in: shanghai), zone: shanghai)
        draft.title = "会"
        #expect(draft.canSave)
        draft.end = draft.start.addingTimeInterval(-60)
        #expect(!draft.canSave)
    }

    @Test func 深夜新建不会跑到第二天() {
        let late = WallTime(day: day, hour: 23, minute: 30).date(in: shanghai)
        #expect(CalendarDay(EventDraft(newIn: "work", on: day, now: late, zone: shanghai).start, in: shanghai) == day)
    }
}
