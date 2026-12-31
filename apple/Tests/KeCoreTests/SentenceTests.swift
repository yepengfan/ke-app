import Foundation
import Testing

@testable import KeCore

/// 现在是 2026 年 12 月 30 日，周三，10:20。
@Suite struct 一句话新建 {
    private func hear(_ text: String, _ clock: String = "2026-12-30T10:20") throws -> Heard {
        let now = try #require(SampleOptions.wall(clock))
        return Sentence.hear(text, now: now.date(in: .gmt), zone: .gmt)
    }
    /// “12-31 16:00+60 看牙”。
    private func say(_ text: String, _ clock: String = "2026-12-30T10:20") throws -> String {
        guard case .event(let event, let isPast, let isTomorrow) = try hear(text, clock) else {
            return "\(try hear(text, clock))"
        }
        let day = "\(event.day.month)-\(event.day.day)"
        let time =
            event.isAllDay
            ? "全天" : "\(event.start / 60):\(String(format: "%02d", event.start % 60))+\(event.length)"
        return [
            day, time, event.title, event.place.isEmpty ? nil : "@" + event.place, isPast ? "已过" : nil, isTomorrow ? "按明天" : nil,
        ]
        .compactMap { $0 }.joined(separator: " ")
    }

    @Test(arguments: [
        ("明天下午 4 点 看牙", "12-31 16:00+60 看牙"), ("明天下午3点看牙", "12-31 15:00+60 看牙"), ("周四晚上 11 点 看烟花", "12-31 23:00+60 看烟花"),
        ("15:30 买菜", "12-30 15:30+60 买菜"), ("后天全天 搬家", "1-1 全天 搬家"), ("今晚八点半 看电影 @大光明", "12-30 20:30+60 看电影 @大光明"),
        ("明早九点 站会 半小时", "12-31 9:00+30 站会"), ("明天 9 点 开会 一个半小时", "12-31 9:00+90 开会"),
        ("明天 9 点 开会 120 分钟", "12-31 9:00+120 开会"), ("明天 10 点一刻 对稿 1.5 小时", "12-31 10:15+90 对稿"),
        ("今天 3 点到 4 点半 面试", "12-30 15:00+90 面试"), ("3 点到下午 5 点 面试", "12-30 15:00+120 面试"),
        ("今晚 23:30 到 0:30 跨年", "12-30 23:30+60 跨年"), ("晚上十一点半到 1 点 跨年", "12-30 23:30+90 跨年"),
        ("中午 12 点 吃饭", "12-30 12:00+60 吃饭"), ("晚上 12 点 放烟花", "12-30 24:00+60 放烟花"), ("凌晨 12 点半 下雪", "12-31 0:30+60 下雪 按明天"),
        ("10 点 夜宵", "12-30 22:00+60 夜宵"), ("上午 9 点 站会", "12-31 9:00+60 站会 按明天"), ("昨天下午 3 点 补记", "12-29 15:00+60 补记 已过"),
        ("明天去 5 号线 2 号楼 下午 3 点", "12-31 15:00+60 去 5 号线 2 号楼"), ("后天全天 苏州两日游", "1-1 全天 苏州两日游"),
    ])
    func 听得懂(_ text: String, _ expected: String) throws { #expect(try say(text) == expected) }

    @Test(arguments: [
        ("下周三 14:00 复查", "1-6 14:00+60 复查"), ("下下周一上午 10 点 启动", "1-11 10:00+60 启动"), ("周一 14:00 例会", "1-4 14:00+60 例会"),
        ("这周一 14:00 例会", "12-28 14:00+60 例会 已过"), ("上周五全天 出差", "12-25 全天 出差 已过"), ("周末 10 点 爬山", "1-2 10:00+60 爬山"),
        ("1 月 3 日 15:00 读书会", "1-3 15:00+60 读书会"), ("十二月三十一日全天 盘点", "12-31 全天 盘点"),
        ("12 月 28 日 14:00 补记", "12-28 14:00+60 补记 已过"),
        ("3 号 15:00 读书会", "1-3 15:00+60 读书会"), ("31 号 15:00 对账", "12-31 15:00+60 对账"), ("下个月 5 号 9:30 体检", "1-5 9:30+60 体检"),
        ("1 月 4 日周一 9:30 例会", "1-4 9:30+60 例会"),
    ])
    func 说到别的周也行(_ text: String, _ expected: String) throws { #expect(try say(text) == expected) }

    @Test func 没写年份的取最近的_闰日往后找() throws {
        #expect(try hear("6 月 1 日全天 儿童节").event?.day == CalendarDay(year: 2027, month: 6, day: 1))
        #expect(try hear("2 月 29 日全天 闰日").event?.day == CalendarDay(year: 2028, month: 2, day: 29))
        #expect(try hear("2028 年 3 月 5 日全天 远的").event?.day == CalendarDay(year: 2028, month: 3, day: 5))
        #expect(try hear("12 月 30 日全天 刚过", "2027-01-02T09:00").event?.day == CalendarDay(year: 2026, month: 12, day: 30))
        #expect(try hear("31 号全天 对账", "2027-01-31T09:00").event?.day == CalendarDay(year: 2027, month: 1, day: 31))
        #expect(try hear("31 号全天 对账", "2027-02-01T09:00").event?.day == CalendarDay(year: 2027, month: 3, day: 31))
    }

    @Test(arguments: [
        ("看牙", Doubt.missingTime), ("明天看牙", .missingClock(CalendarDay(year: 2026, month: 12, day: 31))),
        ("每周三 10 点 例会", .repeating),
        ("下周 10 点 复查", .missingWeekday("下周")), ("2 月 30 日全天 没有这天", .noSuchDate(month: 2, day: 30)), ("明天周五 10 点 开会", .twoDates),
        ("1 月 4 日周二 10 点 开会", .twoDates), ("明天 10 点 开会 0 分钟", .unclearLength), ("明天 25:00 开会", .noSuchClock(hour: 25, minute: 0)),
        ("明天 10 点 11 点 开会", .manyClocks), ("明天全天 10 点 开会", .allDayWithClock), ("全天 搬家", .allDayWithoutDay),
        ("明天下午 3 点", .missingTitle(day: CalendarDay(year: 2026, month: 12, day: 31), start: 900)),
        ("明天 14:00 到 13:00 开会", .backwards),
    ])
    func 听不懂就说原因(_ text: String, _ doubt: Doubt) throws { #expect(try hear(text) == .unclear(doubt)) }

    /// 在月历里选中了 1 月 14 日。
    @Test(arguments: [
        ("下午 3 点 看牙", "1-14 15:00"), ("10 点 夜宵", "1-14 10:00"), ("全天 搬家", "1-14 全天"), ("明天下午 3 点 看牙", "12-31 15:00"),
        ("5 号 15:00 对账", "1-5 15:00"), ("1 月 20 日 15:00 对账", "1-20 15:00"), ("周五 15:00 例会", "1-1 15:00"),
    ])
    func 没说哪天_就是选中的那天(_ text: String, _ expected: String) throws {
        let now = try #require(SampleOptions.wall("2026-12-30T10:20")).date(in: .gmt)
        let picked = CalendarDay(year: 2027, month: 1, day: 14)
        let event = try #require(Sentence.hear(text, now: now, zone: .gmt, picked: picked).event)
        let clock = event.isAllDay ? "全天" : "\(event.start / 60):" + String(format: "%02d", event.start % 60)
        #expect("\(event.day.month)-\(event.day.day) \(clock)" == expected)
        // 选的就是今天，和没选一样。
        #expect(
            Sentence.hear(text, now: now, zone: .gmt, picked: CalendarDay(now, in: .gmt))
                == Sentence.hear(text, now: now, zone: .gmt))
    }

    @Test func 空的什么都不说() throws { #expect(try hear("  ") == .nothing) }

    @Test func 写成日程() throws {
        let shanghai = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let event = SpokenEvent(
            title: "看牙", place: "仁和口腔", day: CalendarDay(year: 2026, month: 12, day: 31), start: 1440, length: 60)
        let start = WallTime(day: CalendarDay(year: 2027, month: 1, day: 1), hour: 0, minute: 0).date(in: shanghai)
        let fields = event.fields(calendar: "me", zone: shanghai)
        #expect(fields.time == .timed(start, start.addingTimeInterval(3600), shanghai))
        #expect(fields.place == Place("仁和口腔"))
    }
}
