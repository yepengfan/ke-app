import Foundation
import Testing

@testable import KeCore

private let day = DayRuler.day
/// 2026 年 12 月 28 日，周一。
private let monday = CalendarDay(year: 2026, month: 12, day: 28)

private func item(_ start: Int, _ end: Int, isAllDay: Bool = false) -> DayItem {
    let ruler = DayRuler(week: Week(containing: monday), zone: .gmt)
    let time: EventTime =
        isAllDay
        ? .allDay(first: ruler.day(start / day), last: ruler.day(end / day - 1))
        : .timed(ruler.date(start), ruler.date(end), .gmt)
    return ruler.item(Event(id: EventID(series: "a"), fields: EventFields(title: "会", time: time, calendar: "work")))
}

@Suite struct 点在空白处 {
    private let wednesday = 2 * day

    @Test func 空着就是一小时_后面有事就缩短() {
        let noon = wednesday + 720
        #expect(Placement.gap(at: noon, among: []) == noon..<noon + 60)
        #expect(Placement.gap(at: noon, among: [item(noon + 45, noon + 90)]) == noon..<noon + 45)
        // 再挤也有一刻钟。
        #expect(Placement.gap(at: noon, among: [item(noon + 5, noon + 30)]) == noon..<noon + 15)
        // 别的日子和全天的都不占地方。
        #expect(
            Placement.gap(at: noon, among: [item(noon - day, noon - day + 60), item(wednesday, 3 * day, isAllDay: true)]).count
                == 60)
    }

    @Test func 前一件在这半小时里结束_就从那里开始() {
        let ten = wednesday + 600
        #expect(Placement.gap(at: ten, among: [item(ten - 60, ten + 10)]) == ten + 15..<ten + 75)
        #expect(Placement.gap(at: ten, among: [item(ten - 60, ten + 5), item(ten + 15, ten + 60)]) == ten..<ten + 15)
        // 整个半小时都占着：点的是并排的空处，和它重叠。
        #expect(Placement.gap(at: ten, among: [item(ten - 60, ten + 30)]) == ten..<ten + 60)
    }

    @Test func 昨晚还没完的也算_不过零点() {
        #expect(Placement.gap(at: wednesday, among: [item(wednesday - 90, wednesday + 15)]) == wednesday + 15..<wednesday + 75)
        let late = 3 * day - 30
        #expect(Placement.gap(at: late, among: []) == late..<3 * day)
    }

    @Test func 哪些半小时是空的() {
        let ten = wednesday + 600
        #expect(!Placement.isFree(ten, among: [item(ten, ten + 30)]))
        #expect(Placement.isFree(ten, among: [item(ten, ten + 20)]))
        #expect(Placement.isFree(ten, among: [item(wednesday, 3 * day, isAllDay: true)]))
    }

    @Test(arguments: [
        (607, 650, 600, 645), (607, 608, 600, 615), (607, 540, 540, 615), (1435, 3000, 1425, 1440), (5, -300, 0, 15),
    ])
    func 拖出一段_往上往下都行_不出这一天(_ from: Int, _ to: Int, _ start: Int, _ end: Int) {
        #expect(Placement.drawn(from: wednesday + from, to: wednesday + to) == wednesday + start..<wednesday + end)
    }

    @Test func 月里只点了一天_从九点起第一个空着的一小时() {
        let now = wednesday + 620
        #expect(Placement.firstHour(on: 3, among: [], now: now) == 3 * day + 540..<3 * day + 600)
        #expect(Placement.firstHour(on: 3, among: [item(3 * day + 540, 3 * day + 570)], now: now).lowerBound == 3 * day + 570)
        // 今天从下一个整点起。
        #expect(Placement.firstHour(on: 2, among: [], now: now).lowerBound == wednesday + 660)
        #expect(Placement.firstHour(on: 2, among: [], now: wednesday + 1410) == wednesday + 1380..<wednesday + 1440)
        // 一整天都满了，还是九点。
        #expect(Placement.firstHour(on: 3, among: [item(3 * day, 4 * day - 1)], now: now).lowerBound == 3 * day + 540)
    }
}

@Suite struct 拖长短 {
    @Test func 一边动_另一边不动_手抖不算() {
        let ten = item(2 * day + 600, 2 * day + 660)
        #expect(ten.span(dragging: .bottom, minutes: 7, within: 0...6) == 2 * day + 600..<2 * day + 660)
        #expect(ten.span(dragging: .bottom, minutes: 29, within: 0...6) == 2 * day + 600..<2 * day + 690)
        #expect(ten.span(dragging: .top, minutes: -31, within: 0...6) == 2 * day + 570..<2 * day + 660)
        #expect(ten.span(dragging: .whole, days: 1, minutes: 30, within: 0...6) == 3 * day + 630..<3 * day + 690)
    }

    @Test func 最短一刻钟_不出自己那一天() {
        let ten = item(2 * day + 600, 2 * day + 660)
        #expect(ten.span(dragging: .bottom, minutes: -300, within: nil) == 2 * day + 600..<2 * day + 615)
        #expect(ten.span(dragging: .top, minutes: 300, within: nil) == 2 * day + 645..<2 * day + 660)
        #expect(ten.span(dragging: .bottom, minutes: 3000, within: nil).upperBound == 3 * day)
        #expect(ten.span(dragging: .top, minutes: -3000, within: nil).lowerBound == 2 * day)
    }

    /// 跨年晚饭 19:00 到 0:30：尾巴在第二天，拉它不会跳回零点。
    @Test func 跨零点的_头和尾各在自己那天() {
        let dinner = item(3 * day + 1140, 4 * day + 30)
        #expect(dinner.span(dragging: .bottom, minutes: 30, within: nil) == 3 * day + 1140..<4 * day + 60)
        #expect(dinner.span(dragging: .bottom, minutes: -60, within: nil) == 3 * day + 1140..<4 * day - 30)
        #expect(dinner.span(dragging: .top, minutes: -60, within: nil) == 3 * day + 1080..<4 * day + 30)
    }

    @Test func 在一天的时间轴上拖_昨晚开始的也能拖过零点() {
        let dinner = item(3 * day + 1140, 4 * day + 30)
        #expect(dinner.span(draggedOn: 4, minutes: 360) == 4 * day + 60..<4 * day + 390)
        #expect(dinner.span(draggedOn: 4, minutes: -60) == 3 * day + 1080..<3 * day + 1410)
        // 在它开始的那天，不出那天；手抖不算。
        #expect(dinner.span(draggedOn: 3, minutes: 600).lowerBound == 4 * day - 15)
        #expect(dinner.span(draggedOn: 3, minutes: 5) == 3 * day + 1140..<4 * day + 30)
        let ten = item(2 * day + 600, 2 * day + 660)
        #expect(ten.span(draggedOn: 2, minutes: -5000) == 2 * day..<2 * day + 60)
        #expect(ten.span(draggedOn: 2, minutes: 37) == 2 * day + 630..<2 * day + 690)
    }
}

@Suite struct 正在写的那件 {
    private let sketch = Sketch(title: " 看牙 ", day: monday, span: 600..<660)

    @Test func 拖到边上就停_不出这一天() {
        #expect(sketch.dragged(.whole, minutes: 40).span == 645..<705)
        #expect(sketch.dragged(.whole, minutes: 5000).span == 1380..<1440)
        #expect(sketch.dragged(.whole, minutes: -5000).span == 0..<60)
        #expect(sketch.dragged(.whole, days: 2, minutes: 0).day == monday.adding(days: 2))
        #expect(sketch.dragged(.bottom, minutes: 5000).span == 600..<1440)
        #expect(sketch.dragged(.top, minutes: 50).span == 645..<660)
        #expect(sketch.spanning(0..<15).title == sketch.title)
    }

    @Test func 存成什么样_名字去掉两头的空() {
        let fields = sketch.fields(calendar: "me", zone: .gmt)
        #expect(fields.title == "看牙" && fields.calendar == "me" && sketch.isNamed)
        #expect(!Sketch(title: "  ", day: monday, span: 0..<60).isNamed)
        let late = Sketch(day: monday, span: 1380..<1440).time(in: .gmt).interval(in: .gmt)
        #expect(late.end == monday.adding(days: 1).start(in: .gmt))
    }

    /// 换了时区，钟面上的几点不变。记下来再读回来，一样。
    @Test func 钟面上的时间不跟着时区走() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        for zone in [TimeZone.gmt, tokyo] {
            #expect(WallTime(sketch.time(in: zone).interval(in: zone).start, in: zone).hour == 10)
        }
        #expect(try JSONDecoder().decode(Sketch.self, from: JSONEncoder().encode(sketch)) == sketch)
    }

    @Test func 夏令时少掉的那一小时_往后让_还是一小时() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        // 2027 年 3 月 14 日，2:00 直接跳到 3:00。
        let day = CalendarDay(year: 2027, month: 3, day: 14)
        for (slot, start) in [(120, 180), (150, 210)] {
            let time = Sketch(day: day, span: slot..<slot + 60).time(in: newYork).interval(in: newYork)
            #expect(time.duration == 3600)
            #expect(WallTime(time.start, in: newYork) == WallTime(day: day, hour: start / 60, minute: start % 60))
        }
        // 11 月 7 日，1:00 到 2:00 有两遍，取第一遍。
        let back = CalendarDay(year: 2027, month: 11, day: 7)
        let time = Sketch(day: back, span: 30..<90).time(in: newYork).interval(in: newYork)
        #expect(time.duration == 3600)
    }
}

@Suite struct 月里写名字 {
    private let now = WallTime(day: monday.adding(days: 2), hour: 10, minute: 20).date(in: .gmt)

    private func hear(_ text: String, _ day: CalendarDay) -> SpokenEvent? {
        Sentence.hear(named: text, on: day, now: now, zone: .gmt)
    }

    @Test func 名字里写了几点就按写的_总在那一天() throws {
        let wednesday = monday.adding(days: 2)
        let dentist = try #require(hear("下午 3 点 看牙", wednesday))
        #expect((dentist.title, dentist.day, dentist.start) == ("看牙", wednesday, 900))
        // 今天已经过去的钟点，也不会算到明天。
        #expect(hear("早上 8 点 晨跑", wednesday)?.day == wednesday)
        #expect(hear("全天 搬家", monday)?.isAllDay == true)
        #expect(hear("下午 3 点 看牙", monday)?.day == monday)
        #expect(hear("看牙", monday) == nil && hear("", monday) == nil)
    }
}
