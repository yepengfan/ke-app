import Foundation
import KeCore
import Testing

@testable import KeLayout

@MainActor
@Suite struct 说人话 {
    private let today = CalendarDay(year: 2026, month: 12, day: 30)

    @Test func 时间() {
        #expect(Say.clock(-90) == "22:30")
        #expect(Say.clock(2 * WeekRuler.day + 545) == "9:05")
        #expect([40, 60, 95].map(Say.span) == ["40 分钟", "1 小时", "1 小时 35 分钟"])
        #expect(
            Say.when(Paper.item("会", 3 * Paper.day + 1140, 4 * Paper.day + 30), in: Paper.ruler) == "12 月 31 日 周四，19:00 到 次日 0:30"
        )
        #expect(Say.when(Paper.item("会", 1140, Paper.day), in: Paper.ruler) == "12 月 28 日 周一，19:00 到 0:00")
        #expect(Say.when(Paper.item("提醒", 540, 540), in: Paper.ruler) == "12 月 28 日 周一，9:00")
        #expect(Say.when(Paper.allDay("苏州", 4, 5), in: Paper.ruler) == "1 月 1 日 到 1 月 2 日，共 2 天")
        #expect(
            Say.when(Paper.item("杭州", 5 * Paper.day + 1080, 7 * Paper.day + 720), in: Paper.ruler)
                == "1 月 2 日 周六 18:00 到 1 月 4 日 周一 12:00")
    }

    @Test func 离今天多远() {
        #expect(
            [0, 1, 2, 4, 5, 11, 12].map { Say.near(today.adding(days: $0), today: today) } == [
                "今天", "明天", "后天", "周日", "下周一", "下周日", "1 月 11 日",
            ])
        #expect(Say.date(today.adding(days: 300), today: today) == "2027 年 10 月 26 日")
        #expect(Say.date(today.adding(days: 3), today: today) == "1 月 2 日")
    }

    @Test func 一周() {
        let week = Week(containing: today)
        #expect([-2, -1, 0, 1, 3].map { Say.week(week.adding(weeks: $0), today: today) } == ["2 周前", "上周", "这周", "下周", "3 周后"])
        #expect(Say.dates(week) == "12 月 28 日到 1 月 3 日")
        #expect(Say.dates(week.adding(weeks: 1)) == "1 月 4 日到 10 日")
        #expect(Say.months(week) == "2026 年 12 月到 2027 年 1 月")
        #expect(Say.months(week.adding(weeks: 1)) == "2027 年 1 月")
        #expect(Say.months(Week(containing: CalendarDay(year: 2027, month: 3, day: 31))) == "2027 年 3 月到 4 月")
    }

    @Test func 没有名字的也叫得出() { #expect(Say.title(Paper.item(" \n ", 0, 60)) == "没有名字") }
}

@MainActor
@Suite struct 日历的颜色 {
    private func hex(_ value: Int) -> [Double] { [16, 8, 0].map { Double(value >> $0 & 255) / 255 } }

    @Test(arguments: [
        (0x5b7fa3, 0xe9eff4, 0x2c4964, 0x26313b), (0x6f9068, 0xeaf0e5, 0x37502f, 0x2a3327),
        (0xc0903f, 0xf6edda, 0x664710, 0x3a3020),
        (0x93749f, 0xf1eaf2, 0x5b3f66, 0x352c39),
    ])
    func 定稿的四种颜色原样留着(_ bar: Int, _ back: Int, _ text: Int, _ dark: Int) {
        let tone = ToneColors(calendar: hex(bar))
        for (color, wanted) in [(tone.light.bar, bar), (tone.light.back, back), (tone.light.text, text), (tone.dark.back, dark)] {
            let far = zip([color.red, color.green, color.blue], hex(wanted)).map { abs($0 - $1) }.max() ?? 1
            #expect(far < 2.0 / 255)
        }
    }

    @Test func 什么颜色的日历_字都看得清() {
        func light(_ color: RGB) -> Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
        }
        for red in 0...4 {
            for green in 0...4 {
                for blue in 0...4 {
                    let tone = ToneColors(calendar: [red, green, blue].map { Double($0) / 4 })
                    for look in [tone.light, tone.dark] {
                        let pair = [light(look.back), light(look.text)].sorted()
                        #expect((pair[1] + 0.05) / (pair[0] + 0.05) > 6)
                    }
                }
            }
        }
    }
}
