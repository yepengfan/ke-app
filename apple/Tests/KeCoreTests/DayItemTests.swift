import Foundation
import Testing

@testable import KeCore

private let day = DayRuler.day
/// 2026 年 12 月 28 日，周一。
private let monday = CalendarDay(year: 2026, month: 12, day: 28)

@Suite struct 一周的尺子 {
    private func item(_ start: Int, _ end: Int, isAllDay: Bool = false) -> DayItem {
        let ruler = DayRuler(week: Week(containing: monday), zone: .gmt)
        let time: EventTime =
            isAllDay
            ? .allDay(first: ruler.day(start / day), last: ruler.day(end / day - 1))
            : .timed(ruler.date(start), ruler.date(end), .gmt)
        return ruler.item(Event(id: EventID(series: "a"), fields: EventFields(title: "会", time: time, calendar: "work")))
    }

    @Test func 换成分钟再换回来() {
        let one = item(2 * day + 620, 2 * day + 700)
        #expect((one.start, one.end) == (2 * day + 620, 2 * day + 700))
        #expect(item(4 * day, 6 * day, isAllDay: true).days == 4...5)
        #expect(item(3 * day + 1140, 4 * day).days == 3...3)
        #expect(item(3 * day + 1140, 4 * day + 30).days == 3...4)
        #expect(item(-90, 60).days == -1...0)
    }

    @Test func 超过一天的画成横条() {
        #expect(!item(0, day - 1).isStrip)
        #expect(item(600, day + 600).isStrip && !item(600, day + 600).isAllDay)
    }

    @Test func 夏令时那天也按钟面算() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        // 2026 年 11 月 1 日周日，2:00 往回拨到 1:00。
        let ruler = DayRuler(week: Week(containing: CalendarDay(year: 2026, month: 11, day: 1)), zone: zone)
        let first = ruler.date(6 * day + 90)
        let time = EventTime.timed(first, first.addingTimeInterval(3600), zone)
        let one = ruler.item(Event(id: EventID(series: "a"), fields: EventFields(title: "会", time: time, calendar: "work")))
        #expect((one.start, one.end) == (6 * day + 90, 6 * day + 90))
        #expect(ruler.minutes(ruler.date(6 * day + 600)) == 6 * day + 600)
    }

    @Test(arguments: [(0, 0), (7, 0), (8, 15), (22, 15), (23, 30), (-7, 0), (-8, -15), (-75, -75)])
    func 拖动对齐到一刻钟(_ minutes: Int, _ moved: Int) {
        #expect(item(2 * day + 600, 2 * day + 660).start(movedBy: 0, minutes: minutes, within: 0...6) == 2 * day + 600 + moved)
    }

    @Test func 拖动的边界() {
        let ten = item(2 * day + 600, 2 * day + 660)
        let odd = item(2 * day + 605, 2 * day + 640)
        #expect(odd.start(movedBy: 1, minutes: 3, within: 0...6) == 3 * day + 605)
        #expect(odd.start(movedBy: 0, minutes: 15, within: 0...6) == 2 * day + 615)
        #expect(ten.start(movedBy: -9, minutes: -9999, within: 0...6) == 0)
        #expect(ten.start(movedBy: 9, minutes: 9999, within: 0...6) == 7 * day - 15)
        #expect(ten.start(movedBy: 0, minutes: -700, within: 0...6) == 2 * day)
        #expect(ten.start(movedBy: 0, minutes: 900, within: 0...6) == 3 * day - 15)
        let two = item(4 * day, 6 * day, isAllDay: true)
        #expect(two.start(movedBy: -9, within: 0...6) == -day)
        #expect(two.start(movedBy: 9, within: 0...6) == 6 * day)
        // 上周日晚上开始的，只动几分钟时不会跳到这一周。
        #expect(item(-90, 60).start(movedBy: 0, minutes: 30, within: 0...6) == -60)
        #expect(item(-90, 60).start(movedBy: 1, within: 0...6) == day - 90)
        // 月视图里挪到哪天都行，几点不变。
        #expect(odd.start(movedBy: 20, within: nil) == 22 * day + 605)
        #expect(odd.start(movedBy: -20, within: nil) == -18 * day + 605)
        #expect(two.start(movedBy: -20, within: nil) == -16 * day)
    }

    @Test func 某一天有什么_横条在前_跨夜的只算开始那天() {
        let (trip, night) = (item(4 * day, 6 * day, isAllDay: true), item(5 * day + 1140, 6 * day + 30))
        let (early, last) = (item(5 * day + 480, 5 * day + 540), item(-90, 60))
        let all = [night, early, trip, last]
        #expect(all.on(5) == [trip, early, night])
        #expect(all.on(6) == [])
        #expect(all.on(4) == [trip])
        #expect(all.on(0) == [last])
    }
}

@Suite struct 接下来 {
    private func item(
        _ title: String, _ start: Int, _ length: Int, _ availability: Availability = .busy, attendees: [Attendee] = []
    ) -> DayItem {
        let ruler = DayRuler(week: Week(containing: monday), zone: .gmt)
        let time = EventTime.timed(ruler.date(start), ruler.date(start + length), .gmt)
        return ruler.item(
            Event(
                id: EventID(series: title),
                fields: EventFields(title: title, time: time, calendar: "work", availability: availability),
                attendees: attendees))
    }
    private let now = 2 * day + 620

    @Test func 同时开始的一起说_已经开始的不算() {
        let all = [item("版本评审", now - 20, 60), item("甲", now + 40, 30), item("乙", now + 40, 60), item("羽毛球", now + 400, 60)]
        #expect(NextUp(all, now: now).items.map(\.title) == ["甲", "乙"])
        #expect(NextUp(all, now: now + 40).items.map(\.title) == ["羽毛球"])
        #expect(NextUp(all, now: now + 400).items.isEmpty)
    }

    @Test func 撞着的和撞到几点() {
        let all = [item("甲", now - 60, 100), item("乙", now - 5, 60), item("丙", now, 200), item("出差", now - 600, 2 * day)]
        let clash = NextUp(all, now: now).clash
        #expect(clash?.items.map(\.title) == ["甲", "乙", "丙"])
        #expect(clash?.until == now + 55)
        #expect(NextUp(all, now: now + 55).clash == nil)
    }

    @Test func 不去的和空闲的不算() {
        let me = Attendee(name: "我", status: .declined, isMe: true)
        let all = [item("空闲", now + 5, 30, .free), item("不去", now + 10, 30, attendees: [me]), item("要去", now + 20, 30)]
        #expect(NextUp(all, now: now).items.map(\.title) == ["要去"])
    }

    @Test func 远一点的先说跨天的_没有就说下一件() {
        let me = Attendee(name: "我", status: .declined, isMe: true)
        let soon = [item("站会", now + 30, 30), item("版本评审", now - 20, 60)]
        let far = [
            item("正在出差", now - 600, 2 * day), item("不去的", 4 * day, 2 * day, attendees: [me]),
            item("苏州两日", 5 * day, 2 * day, .free),
            item("大理", 20 * day, 5 * day),
        ]
        #expect(FarAhead(soon + far, now: now).items.map(\.title) == ["苏州两日"])
        #expect(FarAhead(soon, now: now).items.map(\.title) == ["站会"])
        #expect(FarAhead([], now: now).items.isEmpty)
    }
}
