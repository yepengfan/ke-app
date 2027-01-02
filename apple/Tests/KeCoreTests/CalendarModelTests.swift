import Foundation
import Testing

@testable import KeCore

@MainActor
@Suite struct 一周的状态 {
    /// 2027 年 1 月 5 日，周二，上午 10:20。
    nonisolated private static let now = WallTime(day: CalendarDay(year: 2027, month: 1, day: 5), hour: 10, minute: 20)
        .date(in: .gmt)

    private func open(
        _ sample: SampleWeek = .busy, access: CalendarAccess = .full, answer: CalendarAccess = .full
    ) async -> (CalendarModel, InMemoryCalendarStore) {
        let store = await InMemoryCalendarStore.sample(sample, now: Self.now, zone: .gmt, access: access, answer: answer)
        let model = CalendarModel(store: store, zone: .gmt, opening: .week, clock: { Self.now })
        await model.load()
        return (model, store)
    }

    private func find(_ title: String, _ model: CalendarModel) throws -> Event {
        try #require(model.events.first { $0.fields.title == title })
    }

    @Test func 打开就是这一周_换周时别的周也读得到() async throws {
        let (model, _) = await open(.trial)
        #expect(model.page.first == CalendarDay(year: 2027, month: 1, day: 4))
        #expect(model.events.contains { $0.fields.title == "送机" })
        #expect(model.events.count { $0.fields.title == "晨跑" } == 2)
        await model.step(1)
        #expect(model.events.count { $0.fields.title == "晨跑" } == 2)
        #expect(model.events.contains { $0.fields.title == "启动会" })
        #expect(model.ahead.contains { $0.title == "牙医复诊" })
        await model.showToday()
        #expect(model.isHome)
    }

    @Test func 连按两次下一周_不等前一次读完() async {
        let (model, _) = await open(.empty)
        async let first: Void = model.step(1)
        async let second: Void = model.step(1)
        _ = await (first, second)
        #expect(model.page.first == CalendarDay(year: 2027, month: 1, day: 18))
    }

    @Test func 读失败时留在原来那一周() async {
        let (model, store) = await open()
        let before = model.events
        await store.failNextRead(.saveFailed("读不到"))
        await model.step(4)
        #expect(model.notice == .failed(.load, .saveFailed("读不到")))
        #expect(model.isHome && model.events == before)
        await model.step(1)
        #expect(model.page.first == CalendarDay(year: 2027, month: 1, day: 11))
    }

    /// 旁边的一页手头就有，不等读完就换过去，读不到也照样看得见。
    @Test func 翻到旁边_马上就有内容() async {
        let (model, store) = await open(.trial)
        let next = model.items(on: model.page.adding(1))
        #expect(next.contains { $0.title == "启动会" && $0.start == 600 })
        await store.failNextRead(.saveFailed("读不到"))
        await model.step(1)
        #expect(model.page.first == CalendarDay(year: 2027, month: 1, day: 11))
        #expect(model.items == next)
        #expect(model.items(on: model.page.adding(4)).isEmpty)
    }

    @Test func 过了零点_看着这一周的跟着换_翻到别处的不动() async {
        let sunday = WallTime(day: CalendarDay(year: 2027, month: 1, day: 10), hour: 23, minute: 59)
        for moved in [false, true] {
            let hand = Hand(sunday.date(in: .gmt))
            let store = await InMemoryCalendarStore.sample(.trial, now: hand.date, zone: .gmt)
            let model = CalendarModel(store: store, zone: .gmt, opening: .week, clock: { hand.date })
            await model.load()
            if moved { await model.step(2) }
            let page = model.page
            hand.date += 60
            await model.clockChanged()
            #expect(model.today == CalendarDay(year: 2027, month: 1, day: 11))
            #expect(model.page == (moved ? page : page.adding(1)))
            #expect(model.ahead.contains { $0.title == "启动会" })
        }
    }

    @Test func 说得出哪些日程不能动() async throws {
        let (model, _) = await open(.trial)
        #expect(model.whyFixed(try find("元旦", model)) == .calendarReadOnly)
        #expect(model.whyFixed(try find("跨组同步", model)) == .invitation)
        #expect(model.whyFixed(try find("羽毛球", model)) == nil)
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
        let event = try #require(Sentence.hear("今天 15 点 买菜", now: Self.now, zone: .gmt).event)
        let calendar = try #require(model.newEventCalendar)
        let added = try #require(await model.create(event.fields(calendar: calendar.id, zone: .gmt)))
        #expect(model.notice == .done(EditLabel(kind: .create, title: "买菜")))
        var fields = added.fields
        fields.time = fields.time.moved(days: 1, minutes: 15, seenIn: .gmt)
        guard case .done(let moved) = await model.update(added, to: fields) else {
            Issue.record("没改成")
            return
        }
        #expect(model.events.contains(moved))
        #expect(model.ruler.item(moved).start == 2 * DayRuler.day + 15 * 60 + 15)
        #expect(await model.delete(moved) == .done(moved))
        #expect(!model.events.contains { $0.fields.title == "买菜" })
        await model.undo()
        #expect(model.notice == .undone(EditLabel(kind: .delete, title: "买菜")))
        await model.undo()
        #expect(model.events.contains { $0.fields == added.fields })
        await model.undo()
        #expect(model.events == before)
        #expect(model.history.undo == nil)
        #expect(model.history.redo?.kind == .create)
    }

    @Test func 权限收回_改动失败要说_页面换成没有权限() async throws {
        let (model, store) = await open()
        let event = try find("羽毛球", model)
        await store.setAccess(.denied)
        #expect(await model.delete(event) == .failed)
        #expect(model.notice == .failed(.delete, .noAccess(.denied)))
        #expect(model.access == .denied)
        #expect(model.events.isEmpty)
    }

    @Test func 改动失败时日程还在() async throws {
        let (model, _) = await open()
        let event = try find("羽毛球", model)
        var gone = event.fields
        gone.calendar = "没有"
        #expect(await model.update(event, to: gone) == .failed)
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
        let model = CalendarModel(store: store, zone: .gmt, clock: { Self.now })
        await model.load()
        #expect(model.newEventCalendar == nil)
    }
}

@MainActor
@Suite struct 一月的状态 {
    private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDay { CalendarDay(year: year, month: month, day: day) }

    /// 2026 年 12 月 30 日，周三，10:20。
    private func open(_ sample: SampleWeek = .calm, at hand: Hand? = nil) async -> (CalendarModel, InMemoryCalendarStore, Hand) {
        let hand = hand ?? Hand(WallTime(day: day(2026, 12, 30), hour: 10, minute: 20).date(in: .gmt))
        let store = await InMemoryCalendarStore.sample(sample, now: hand.date, zone: .gmt)
        let model = CalendarModel(store: store, zone: .gmt, opening: .week, clock: { hand.date })
        await model.load()
        return (model, store, hand)
    }

    @Test func 几周和哪几天() {
        let december = Month(containing: day(2026, 12, 30))
        #expect(december.weeks.map(\.monday) == (0..<5).map { day(2026, 11, 30).adding(days: $0 * 7) })
        #expect(Month(containing: day(2027, 2, 9)).weeks.count == 4)
        #expect(Month(containing: day(2026, 8, 9)).weeks.count == 6)
        #expect(december.adding(months: 1).first == day(2027, 1, 1) && december.adding(months: -13).first == day(2025, 11, 1))
        #expect(december.months(to: Month(containing: day(2028, 2, 1))) == 14)
        let page = Page(.month, containing: day(2026, 12, 30))
        #expect(page.days == 0...34)
        #expect(page.shows(day(2027, 1, 3)) && !page.has(day(2027, 1, 3)) && !page.shows(day(2027, 1, 4)))
        #expect(page.shows(day(2026, 11, 30)) && !page.shows(day(2026, 11, 29)))
    }

    @Test func 日周月来回切_还是那天() async {
        let (model, _, _) = await open()
        #expect(model.page.kind == .week && model.isHome)
        await model.flip(to: .month)
        #expect(model.page == Page(.month, containing: day(2026, 12, 30)) && model.chosen == model.today && model.picked == nil)
        #expect(model.events.contains { $0.fields.title == "去深圳出差" })
        model.pick(day(2026, 12, 9))
        await model.flip(to: .week)
        #expect(model.page.first == day(2026, 12, 7) && model.chosen == day(2026, 12, 9))
        await model.flip(to: .month)
        #expect(model.page.first == day(2026, 12, 1) && model.chosen == day(2026, 12, 9))
        await model.flip(to: .day)
        #expect(model.page == .day(day(2026, 12, 9)) && model.chosen == day(2026, 12, 9) && !model.isHome)
        #expect(model.page.days == 2...2 && model.items.allSatisfy { $0.days.contains(2) })
        await model.showToday()
        #expect(model.page == .day(model.today) && model.isHome && model.picked == nil)
        #expect(model.items.map(\.title) == ["站会", "版本评审", "和阿哲一对一", "准备评审材料", "羽毛球"])
    }

    @Test func 翻页停在同一个星期几_同一个几号() async {
        let (model, _, _) = await open()
        await model.step(1)
        #expect(model.chosen == day(2027, 1, 6))
        await model.step(-1)
        #expect(model.chosen == model.today && model.picked == nil)
        await model.flip(to: .day)
        await model.step(1)
        #expect(model.page == .day(day(2026, 12, 31)))
        // 31 日翻到没有 31 日的月，是那个月的最后一天。
        await model.flip(to: .month)
        await model.step(2)
        #expect(model.page.first == day(2027, 2, 1) && model.chosen == day(2027, 2, 28))
        await model.step(-3)
        #expect(model.page.first == day(2026, 11, 1) && model.chosen == day(2026, 11, 28))
    }

    /// 1 月 1 日就在今天这一周里：去了再回来，不能变成 12 月。
    @Test func 看着一月一号_切到周再回来还是那个月() async {
        let (model, _, _) = await open()
        await model.flip(to: .month)
        await model.go(to: day(2027, 1, 30))
        model.pick(day(2027, 1, 1))
        #expect(model.chosen == day(2027, 1, 1) && !model.isHome)
        await model.flip(to: .week)
        #expect(model.isHome && model.chosen == day(2027, 1, 1))
        await model.flip(to: .month)
        #expect(model.page.first == day(2027, 1, 1) && model.chosen == day(2027, 1, 1))
        await model.showToday()
        #expect(model.isHome && model.chosen == model.today)
    }

    @Test func 选到画面外的日子就翻过去() async {
        let (model, _, _) = await open()
        await model.flip(to: .month)
        model.pick(day(2027, 1, 2))
        #expect(model.isHome && model.chosen == day(2027, 1, 2))
        await model.go(to: day(2027, 1, 4))
        #expect(model.page.first == day(2027, 1, 1) && model.chosen == day(2027, 1, 4))
        // 选着补在月尾的那几天再翻页，也是翻一个月。
        await model.step(-1)
        model.pick(day(2027, 1, 2))
        await model.step(1)
        #expect(model.page.first == day(2027, 1, 1) && model.chosen == day(2027, 1, 2))
    }

    @Test func 读失败时留在原来那一页和那一天() async {
        let (model, store, _) = await open()
        model.pick(day(2026, 12, 31))
        await store.failNextRead(.saveFailed("读不到"))
        await model.flip(to: .month)
        #expect(model.page.kind == .week && model.chosen == day(2026, 12, 31))
        await model.flip(to: .month)
        #expect(model.page.kind == .month && model.chosen == day(2026, 12, 31))
    }

    @Test func 过了零点_看着这个月的跟着换() async {
        for picked in [nil, day(2026, 12, 31), day(2026, 12, 9)] {
            let (model, _, hand) = await open(at: Hand(WallTime(day: day(2026, 12, 31), hour: 23, minute: 59).date(in: .gmt)))
            await model.flip(to: .month)
            model.pick(picked)
            hand.date += 60
            await model.clockChanged()
            #expect(model.today == day(2027, 1, 1))
            #expect(model.page.first == day(2027, 1, 1) && model.isHome && model.chosen == model.today)
        }
    }

    @Test func 当天过了零点_跟着到新的一天_翻到别处和正在写的不动() async {
        for (moved, held) in [(0, false), (1, false), (0, true)] {
            let hand = Hand(WallTime(day: day(2026, 12, 30), hour: 23, minute: 59).date(in: .gmt))
            let store = await InMemoryCalendarStore.sample(.calm, now: hand.date, zone: .gmt)
            let model = CalendarModel(store: store, zone: .gmt, clock: { hand.date })
            await model.load()
            #expect(model.page == .day(day(2026, 12, 30)))
            await model.step(moved)
            model.isPageHeld = { held }
            hand.date += 60
            await model.clockChanged()
            #expect(model.today == day(2026, 12, 31))
            #expect(model.page == .day(day(2026, 12, held ? 30 : 31)))
            #expect(model.isHome == !held && model.chosen == model.page.first)
        }
    }

    @Test func 换时区_当天重新算_今天也跟着变() async throws {
        let hand = Hand(WallTime(day: day(2026, 12, 30), hour: 20, minute: 0).date(in: .gmt))
        let store = InMemoryCalendarStore(calendars: [CalendarInfo(id: "work", title: "工作")], zone: .gmt)
        let nine = WallTime(day: day(2026, 12, 30), hour: 21, minute: 0).date(in: .gmt)
        _ = await store.seed(EventFields(title: "电话", time: .timed(nine, nine + 3600, .gmt), calendar: "work"))
        let model = CalendarModel(store: store, zone: .gmt, clock: { hand.date })
        await model.load()
        #expect(model.items.map(\.start) == [2 * DayRuler.day + 21 * 60])
        let shanghai = try #require(TimeZone(identifier: "Asia/Shanghai"))
        await model.zoneChanged(to: shanghai)
        #expect(model.page == .day(day(2026, 12, 31)) && model.isHome)
        #expect(model.items.map(\.start) == [3 * DayRuler.day + 5 * 60])
    }

    @Test func 月视图往后找半年_和翻到哪里无关() async {
        let (model, _, _) = await open()
        await model.flip(to: .month)
        await model.step(-2)
        let ahead = FarAhead(model.ahead, now: model.homeRuler.minutes(model.now))
        #expect(ahead.items.map(\.title) == ["苏州两日"])
    }

    @Test(arguments: SampleWeek.allCases) func 示例里每一件都落在日历上(_ sample: SampleWeek) async {
        let (model, _, _) = await open(sample)
        await model.flip(to: .month)
        let shown = model.page.days.flatMap { day in model.items.on(day).map(\.id) }
        #expect(Set(shown) == Set(model.items.map(\.id)))
        if sample == .crowded { #expect(model.items.count >= 400) }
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

    @Test func 全天改成有时间_从早上九点起一小时_改回来还是那几天() {
        let time = EventTime.allDay(first: day, last: day.adding(days: 2))
        var draft = EventDraft(event(time), zone: shanghai)
        draft.isAllDay = false
        let nine = WallTime(day: day, hour: 9, minute: 0)
        #expect(draft.fields.time == .timed(nine.date(in: shanghai), nine.adding(minutes: 60).date(in: shanghai), shanghai))
        // 有时间的，来回切一次，几点不变。
        var timed = EventDraft(event(draft.fields.time), zone: shanghai)
        timed.isAllDay = true
        #expect(timed.fields.time == .allDay(first: day, last: day))
        timed.isAllDay = false
        #expect(timed.fields.time == draft.fields.time)
    }

    @Test func 地点和备注_没动过就原样留着_清空就没有了() {
        var fields = event(.allDay(first: day, last: day)).fields
        fields.place = Place("江湾 ", latitude: 31.3, longitude: 121.5)
        fields.notes = "第一行\n\n"
        var draft = EventDraft(Event(id: EventID(series: "a"), fields: fields), zone: shanghai)
        #expect(draft.fields == fields)
        draft.place = " 二楼 "
        draft.notes = ""
        #expect(draft.fields.place == Place("二楼"))
        #expect(draft.fields.notes == nil)
        draft.place = " "
        #expect(draft.fields.place == nil)
    }

    @Test func 结束早于开始_或没有名字_不能存() {
        let nine = WallTime(day: day, hour: 9, minute: 0)
        var draft = EventDraft(event(.floating(start: nine, end: nine.adding(minutes: 45))), zone: shanghai)
        #expect(draft.canSave)
        draft.end = draft.start.addingTimeInterval(-60)
        #expect(!draft.canSave)
        draft.end = draft.start
        draft.title = " "
        #expect(!draft.canSave)
    }
}

/// 能拨的钟。
private final class Hand: @unchecked Sendable {
    var date: Date
    init(_ date: Date) { self.date = date }
}
