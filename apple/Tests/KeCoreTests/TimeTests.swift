import Foundation
import Testing

@testable import KeCore

private func zone(_ id: String) throws -> TimeZone { try #require(TimeZone(identifier: id)) }
private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDay { CalendarDay(year: year, month: month, day: day) }
private func wall(_ value: CalendarDay, _ hour: Int, _ minute: Int = 0) -> WallTime {
    WallTime(day: value, hour: hour, minute: minute)
}

@Suite struct 日期和一周 {
    @Test func 一周从周一开始_跨年也对() {
        let week = Week(containing: day(2027, 1, 3))
        #expect(week.monday == day(2026, 12, 28))
        #expect(week.days.last == day(2027, 1, 3))
        #expect(week.days.map(\.weekday) == Array(1...7))
        #expect(week.adding(weeks: 1).monday == day(2027, 1, 4))
        #expect(week.adding(weeks: -53).monday == day(2025, 12, 22))
    }

    @Test func 同一刻在不同时区是不同的一周() throws {
        // 上海周一 0:30，纽约还是周日。
        let moment = wall(day(2027, 1, 4), 0, 30).date(in: try zone("Asia/Shanghai"))
        #expect(Week(containing: moment, in: try zone("Asia/Shanghai")).monday == day(2027, 1, 4))
        #expect(Week(containing: moment, in: try zone("America/New_York")).monday == day(2026, 12, 28))
    }

    @Test func 夏令时那一周不是_168_小时() throws {
        let newYork = try zone("America/New_York")
        #expect(Week(containing: day(2027, 3, 14)).interval(in: newYork).duration / 3600 == 167)
        #expect(Week(containing: day(2027, 11, 7)).interval(in: newYork).duration / 3600 == 169)
        #expect(Week(containing: day(2027, 6, 1)).interval(in: newYork).duration / 3600 == 168)
    }

    @Test func 零点不存在的那天从一点开始() throws {
        // 开罗 2027 年 4 月 30 日 0:00 拨快到 1:00。
        let cairo = try zone("Africa/Cairo")
        let start = day(2027, 4, 30).start(in: cairo)
        #expect(WallTime(start, in: cairo) == wall(day(2027, 4, 30), 1))
        #expect(day(2027, 4, 29).start(in: cairo) < start)
    }

    @Test func 日期加减跨月跨年跨闰日() {
        #expect(day(2026, 12, 31).adding(days: 1) == day(2027, 1, 1))
        #expect(day(2028, 2, 28).adding(days: 1) == day(2028, 2, 29))
        #expect(day(2027, 1, 1).days(to: day(2028, 1, 1)) == 365)
        #expect(day(2028, 1, 1).days(to: day(2027, 12, 31)) == -1)
    }
}

@Suite struct 拖动 {
    @Test func 挪到夏令时切换当天_时长不变() throws {
        let newYork = try zone("America/New_York")
        let time = EventTime.timed(
            wall(day(2027, 3, 13), 1).date(in: newYork), wall(day(2027, 3, 13), 4).date(in: newYork), newYork)
        let moved = time.moved(days: 1, seenIn: newYork).interval(in: newYork)
        #expect(moved.duration == 3 * 3600)
        #expect(WallTime(moved.start, in: newYork) == wall(day(2027, 3, 14), 1))
        #expect(WallTime(moved.end, in: newYork) == wall(day(2027, 3, 14), 5))
    }

    @Test func 挪到不存在的钟点_顺延() throws {
        let newYork = try zone("America/New_York")
        let time = EventTime.timed(
            wall(day(2027, 3, 13), 2, 30).date(in: newYork), wall(day(2027, 3, 13), 3).date(in: newYork), newYork)
        let moved = time.moved(days: 1, seenIn: newYork).interval(in: newYork)
        #expect(WallTime(moved.start, in: newYork) == wall(day(2027, 3, 14), 3, 30))
        #expect(moved.duration == 1800)
    }

    @Test func 重复的钟点取第一次() throws {
        let newYork = try zone("America/New_York")
        let first = wall(day(2027, 11, 7), 1, 30).date(in: newYork)
        #expect(newYork.isDaylightSavingTime(for: first))
    }

    @Test func 跨零点_跨年_浮动_全天() {
        let floating = EventTime.floating(start: wall(day(2027, 12, 31), 23), end: wall(day(2028, 1, 1), 1))
        #expect(
            floating.moved(days: 1, minutes: 90, seenIn: .gmt)
                == .floating(start: wall(day(2028, 1, 2), 0, 30), end: wall(day(2028, 1, 2), 2, 30)))
        let allDay = EventTime.allDay(first: day(2027, 12, 31), last: day(2028, 1, 1))
        #expect(allDay.moved(days: -1, minutes: 90, seenIn: .gmt) == .allDay(first: day(2027, 12, 30), last: day(2027, 12, 31)))
    }

    @Test func 拉长和缩短_不会早于开始() {
        let time = EventTime.floating(start: wall(day(2027, 1, 5), 9), end: wall(day(2027, 1, 5), 10))
        #expect(
            time.resized(minutes: 30, seenIn: .gmt)
                == .floating(start: wall(day(2027, 1, 5), 9), end: wall(day(2027, 1, 5), 10, 30)))
        #expect(
            time.resized(minutes: -90, seenIn: .gmt)
                == .floating(start: wall(day(2027, 1, 5), 9), end: wall(day(2027, 1, 5), 9)))
        #expect(
            EventTime.allDay(first: day(2027, 1, 5), last: day(2027, 1, 6)).resized(days: -3, seenIn: .gmt)
                == .allDay(first: day(2027, 1, 5), last: day(2027, 1, 5)))
    }
}

@Suite struct 规则跟着挪 {
    @Test func 每周() {
        let rule = Recurrence(.weekly, weekdays: [.init(1), .init(3)])
        #expect(rule.shifted(from: day(2027, 1, 6), to: day(2027, 1, 7))?.weekdays == [.init(1), .init(4)])
        // 周三挪到周一，周一已经有了，不替用户决定。
        #expect(rule.shifted(from: day(2027, 1, 6), to: day(2027, 1, 4)) == nil)
        // 挪整整一周，星期几不变。
        #expect(rule.shifted(from: day(2027, 1, 6), to: day(2027, 1, 13)) == rule)
        #expect(Recurrence(.weekly).shifted(from: day(2027, 1, 6), to: day(2027, 1, 7)) == Recurrence(.weekly))
    }

    @Test func 每月_月底和普通日子之间来回挪() {
        let plain = Recurrence(.monthly)
        let last = Recurrence(.monthly, daysOfMonth: [28, 29, 30, 31], positions: [-1])
        #expect(plain.shifted(from: day(2027, 1, 15), to: day(2027, 1, 31)) == last)
        #expect(last.shifted(from: day(2027, 1, 31), to: day(2027, 1, 15)) == plain)
    }

    @Test func 每月和每年() {
        #expect(
            Recurrence(.monthly, daysOfMonth: [31]).shifted(from: day(2027, 1, 31), to: day(2027, 1, 30))
                == Recurrence(.monthly, daysOfMonth: [30]))
        #expect(
            Recurrence(.monthly, weekdays: [.init(2, ordinal: 2)]).shifted(from: day(2027, 1, 12), to: day(2027, 1, 20))
                == Recurrence(.monthly, weekdays: [.init(3, ordinal: 3)]))
        #expect(
            Recurrence(.monthly, weekdays: [.init(5, ordinal: -1)]).shifted(from: day(2027, 1, 29), to: day(2027, 1, 28))
                == Recurrence(.monthly, weekdays: [.init(4, ordinal: -1)]))
        // 挪到倒数第二周，“最后一个”就说不通了。
        #expect(
            Recurrence(.monthly, weekdays: [.init(5, ordinal: -1)]).shifted(from: day(2027, 1, 29), to: day(2027, 1, 20)) == nil)
        #expect(
            Recurrence(.yearly, daysOfMonth: [31], months: [1]).shifted(from: day(2027, 1, 31), to: day(2027, 2, 1))
                == Recurrence(.yearly, daysOfMonth: [1], months: [2]))
        let workdays: [Recurrence.Weekday] = [.init(1), .init(2), .init(3), .init(4), .init(5)]
        #expect(
            Recurrence(.monthly, weekdays: workdays, positions: [-1])
                .shifted(from: day(2027, 1, 29), to: day(2027, 1, 28)) == nil)
    }
}

@Suite struct 一周的排布 {
    private func event(_ title: String, _ from: WallTime, _ to: WallTime) -> Event {
        Event(
            id: EventID(series: title),
            fields: EventFields(title: title, time: .floating(start: from, end: to), calendar: "work"))
    }
    private func allDay(_ title: String, _ from: CalendarDay, _ to: CalendarDay) -> Event {
        Event(
            id: EventID(series: title), fields: EventFields(title: title, time: .allDay(first: from, last: to), calendar: "work"))
    }

    @Test func 重叠的分列_不重叠的占满() throws {
        let monday = day(2027, 1, 4)
        let agenda = WeekAgenda(
            week: Week(containing: monday),
            events: [
                event("甲", wall(monday, 9), wall(monday, 11)), event("乙", wall(monday, 10), wall(monday, 12)),
                event("丙", wall(monday, 11), wall(monday, 13)), event("丁", wall(monday, 13), wall(monday, 14)),
            ], zone: .gmt)
        let blocks = try #require(agenda.blocks[monday])
        #expect(blocks.map { "\($0.event.fields.title)\($0.column)/\($0.columns)" } == ["甲0/2", "乙1/2", "丙0/2", "丁0/1"])
    }

    @Test func 跨零点的分成两段() throws {
        let sunday = day(2027, 1, 10)
        let late = event("跨年晚饭", wall(sunday.adding(days: -1), 22), wall(sunday, 1))
        let agenda = WeekAgenda(week: Week(containing: sunday), events: [late], zone: .gmt)
        let before = try #require(agenda.blocks[sunday.adding(days: -1)]?.first)
        let after = try #require(agenda.blocks[sunday]?.first)
        #expect(before.continuesAfter && !before.continuesBefore && after.continuesBefore && !after.continuesAfter)
        #expect(before.end == after.start)
        #expect(after.end == wall(sunday, 1).date(in: .gmt))
    }

    @Test func 全天的排成横条_跨周的只画这周的部分() {
        let monday = day(2027, 1, 4)
        let agenda = WeekAgenda(
            week: Week(containing: monday),
            events: [
                allDay("上周开始", day(2027, 1, 1), day(2027, 1, 5)), allDay("中间", day(2027, 1, 5), day(2027, 1, 6)),
                allDay("到下周", day(2027, 1, 6), day(2027, 1, 20)), allDay("下周", day(2027, 1, 11), day(2027, 1, 11)),
            ], zone: .gmt)
        #expect(agenda.bars.map(\.days) == [0...1, 1...2, 2...6])
        #expect(agenda.bars.map(\.row) == [0, 1, 0])
        #expect(agenda.bars.map(\.continuesBefore) == [true, false, false])
        #expect(agenda.bars.map(\.continuesAfter) == [false, false, true])
        let isEmpty = agenda.blocks.values.allSatisfy { $0.isEmpty }
        #expect(isEmpty)
    }
}

/// 结果都对着日历人工核过，不靠推算自己证明自己。
@Suite struct 重复规则推算 {
    private func dates(_ rule: Recurrence, from start: CalendarDay, until end: CalendarDay) -> [String] {
        let first = EventTime.floating(start: wall(start, 9), end: wall(start, 10))
        return RecurrenceExpander.times(of: first, rule, before: end.start(in: .gmt), seenIn: .gmt)
            .map { "\($0.ownStart.day.month)/\($0.ownStart.day.day)" }
    }

    @Test func 每月最后一个工作日() {
        let workdays: [Recurrence.Weekday] = [.init(1), .init(2), .init(3), .init(4), .init(5)]
        let rule = Recurrence(.monthly, end: .count(4), weekdays: workdays, positions: [-1])
        #expect(dates(rule, from: day(2027, 1, 29), until: day(2028, 1, 1)) == ["1/29", "2/26", "3/31", "4/30"])
    }

    @Test func 每月的每个周五() {
        let rule = Recurrence(.monthly, weekdays: [.init(5)])
        let expected = ["1/1", "1/8", "1/15", "1/22", "1/29", "2/5", "2/12", "2/19", "2/26"]
        #expect(dates(rule, from: day(2027, 1, 1), until: day(2027, 3, 1)) == expected)
    }

    @Test func 每年一月和三月的每个周五() {
        let rule = Recurrence(.yearly, weekdays: [.init(5)], months: [1, 3])
        let expected = ["1/1", "1/8", "1/15", "1/22", "1/29", "3/5", "3/12", "3/19", "3/26"]
        #expect(dates(rule, from: day(2027, 1, 1), until: day(2027, 12, 31)) == expected)
    }

    @Test func 每月底_和每年闰日() {
        let last = Recurrence(.monthly).fitted(to: day(2027, 1, 31))
        #expect(dates(last, from: day(2027, 1, 31), until: day(2027, 5, 1)) == ["1/31", "2/28", "3/31", "4/30"])
        #expect(dates(Recurrence(.yearly), from: day(2028, 2, 29), until: day(2033, 1, 1)) == ["2/29", "2/29"])
    }

    @Test func 到某一刻为止_那一刻也算() {
        let rule = Recurrence(.daily, end: .until(wall(day(2027, 1, 3), 9).date(in: .gmt)))
        #expect(dates(rule, from: day(2027, 1, 1), until: day(2027, 2, 1)) == ["1/1", "1/2", "1/3"])
    }
}
