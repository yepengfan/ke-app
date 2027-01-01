import CoreGraphics
import Foundation
import KeCore
import Testing

@testable import KeLayout

/// 2026 年 12 月 28 日那一周，现在是周三 10:20。
@MainActor
struct Paper {
    static let day = WeekRuler.day
    static let now = 2 * day + 620
    static let ruler = WeekRuler(week: Week(containing: CalendarDay(year: 2026, month: 12, day: 28)), zone: .gmt)

    static func items(_ sample: SampleWeek) async throws -> [WeekItem] {
        let now = ruler.date(now)
        let store = await InMemoryCalendarStore.sample(sample, now: now, zone: .gmt)
        return try await store.events(in: Week(containing: now, in: .gmt).interval(in: .gmt)).map(ruler.item)
    }

    static func item(_ title: String, _ start: Int, _ end: Int) -> WeekItem {
        let time = EventTime.timed(ruler.date(start), ruler.date(end), .gmt)
        return ruler.item(Event(id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work")))
    }
    static func allDay(_ title: String, _ first: Int, _ last: Int) -> WeekItem {
        let time = EventTime.allDay(first: ruler.day(first), last: ruler.day(last))
        return ruler.item(Event(id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work")))
    }
}

@MainActor
@Suite struct Mac的七列 {
    private func blocks(_ items: [WeekItem], width: CGFloat = 1440) -> [ColumnLayout.Block] {
        ColumnLayout.blocks(items, width: width, hour: 44, now: Paper.now)
    }

    @Test(arguments: [(600, 44), (900, 44), (1200, 64), (3000, 72)])
    func 每小时的高度是四的倍数(_ window: CGFloat, _ hour: CGFloat) { #expect(ColumnLayout.hour(window: window) == hour) }

    @Test func 两件重叠并排_三件只分两列_叠着的也露出名字() {
        let two = blocks([Paper.item("甲", 600, 660), Paper.item("乙", 630, 700), Paper.item("丙", 700, 760)])
        #expect(two.map(\.frame.width).map { Int($0) } == [87, 90, 180])
        #expect(two[1].frame.minX > two[0].frame.maxX)

        let three = blocks([Paper.item("甲", 570, 660), Paper.item("乙", 600, 660), Paper.item("丙", 600, 690)])
        #expect(three.filter(\.isRaised).map(\.item.title) == ["乙"])
        #expect(three[2].frame.minX == three[0].frame.minX + 8)
        #expect(three[2].frame.minY >= three[0].frame.minY + three[0].top + three[0].line)
        // 几乎同时开始的写不下名字，才加第三列。
        let tight = blocks([Paper.item("甲", 600, 660), Paper.item("乙", 605, 660), Paper.item("丙", 610, 690)])
        #expect(tight.allSatisfy { !$0.isRaised })
    }

    @Test func 跨零点的两天各一段_超过一天的进横条() {
        let items = [Paper.item("跨年晚饭", 3 * Paper.day + 1140, 4 * Paper.day + 30), Paper.item("去杭州", 1080, 2 * Paper.day)]
        let dinner = blocks(items)
        #expect(dinner.map(\.day) == [3, 4])
        #expect(dinner.map(\.isContinued) == [false, true])
        #expect(ColumnLayout.band(items, width: 1440).map(\.item.title) == ["去杭州"])
    }

    @Test func 横条撞了换行_跨周的只画这周的部分() {
        let band = ColumnLayout.band(
            [Paper.allDay("上周开始", -3, 1), Paper.allDay("中间", 1, 2), Paper.allDay("到下周", 2, 16), Paper.allDay("下周", 7, 7)],
            width: 1440)
        #expect(band.map(\.item.title) == ["上周开始", "中间", "到下周"])
        #expect(band.map(\.frame.minY) == [0, 28, 0])
        #expect(band[0].frame.minX == ColumnLayout.left)
        #expect(abs(band[2].frame.maxX - (1440 - ColumnLayout.right - ColumnLayout.gap)) < 0.01)
    }

    @Test func 地方不够先收时间_名字留到最后() {
        let block = blocks([Paper.item("站会", 600, 630)])[0]
        #expect(block.time == .beside && block.lines == ["站会"])
        let long = blocks([Paper.item("第二轮用户访谈：忙的时候怎么看日历", 600, 660)])[0]
        #expect(long.time == .none && long.lines.count == 2)
        #expect(blocks([Paper.item("两小时", 600, 720)])[0].time == .below)
    }

    @Test func 现在的线不划过字() throws {
        let block = try #require(blocks([Paper.item("版本评审", Paper.now - 20, Paper.now + 40)]).first)
        let now = try #require(block.now)
        #expect(now.lowerBound > block.lead + Words.width("版本评审", 12))
        #expect(blocks([Paper.item("过了", 0, 60)])[0].now == nil)
    }

    @Test(arguments: SampleWeek.allCases, [900, 1440, 1920] as [CGFloat])
    func 每一件都画出来_字不出格(_ sample: SampleWeek, _ width: CGFloat) async throws {
        let items = try await Paper.items(sample)
        let all = blocks(items, width: width) + ColumnLayout.band(items, width: width)
        #expect(Set(all.map(\.item.id)) == Set(items.map(\.id)))
        for block in all {
            #expect(!block.lines.isEmpty)
            #expect(
                block.lines.allSatisfy { block.lead + Words.width($0, block.font) <= block.frame.width + 1 }, "\(block.lines)")
        }
    }
}

@MainActor
@Suite struct iPhone的七行 {
    private func layout(
        _ items: [WeekItem], open: Int = 2, isEarlyShown: Bool = false, width: CGFloat = 402, room: CGFloat = 640,
        scale: CGFloat = 1,
        pinned: EventID? = nil, now: Int = Paper.now
    ) -> RowLayout {
        RowLayout(
            .init(
                items: items, now: now, open: open, isEarlyShown: isEarlyShown, width: width, room: room, safe: 34,
                scale: scale,
                pinned: pinned))
    }

    @Test func 高度就是时长_打开的那天和收着的一个比例() {
        let items = [
            Paper.item("今天", 2 * Paper.day + 840, 2 * Paper.day + 930),
            Paper.item("明天", 3 * Paper.day + 600, 3 * Paper.day + 690),
        ]
        let plan = layout(items)
        #expect(plan.block(items[0].id)?.frame.height == 41)
        #expect(plan.block(items[1].id)?.frame.height == 42)
        #expect(plan.block(items[1].id)?.isTorn == false)
    }

    @Test func 位置换成时间再换回来() throws {
        let plan = layout([])
        let row = plan.rows[2]
        for time in stride(from: 2 * Paper.day + 660, to: 2 * Paper.day + 1200, by: 15) {
            #expect(plan.time(at: plan.y(time, in: row) + 3, in: row) == time)
            #expect(plan.day(under: plan.y(time, in: row)) == 2)
        }
        #expect(plan.time(at: -500, in: row) == 2 * Paper.day + 600)
    }

    @Test func 已过的先收着_点一下露出来() async throws {
        let items = try await Paper.items(.busy)
        let (plan, all) = (layout(items), layout(items, isEarlyShown: true))
        #expect(plan.rows[2].past == 2 && plan.rows[2].hidden == 2)
        #expect(all.rows[2].hidden == 0 && all.rows[2].blocks.contains { $0.item.title == "送小满上学" })
    }

    @Test func 刚改过的那件_收着也露出来() async throws {
        let items = try await Paper.items(.crowded)
        let hidden = try #require(items.first { item in layout(items).block(item.id) == nil && item.days.contains(5) })
        #expect(layout(items, pinned: hidden.id).block(hidden.id) != nil)
    }

    @Test func 横条说第几天_超过一天的说几点起到几点() {
        let plan = layout([Paper.allDay("苏州两日", 4, 5), Paper.item("去杭州", 2 * Paper.day + 1080, 4 * Paper.day + 720)])
        #expect(plan.rows[4].blocks.map(\.face.time) == ["到 12:00", "第 1 天"])
        #expect(plan.rows[2].blocks.map(\.face.time) == ["18:00 起"])
        #expect(plan.rows[3].blocks.map(\.face.time) == ["第 2 天"])
        #expect(plan.rows[2].blocks[0].runsOn && !plan.rows[4].blocks[0].runsOn)
    }

    @Test func 从上周日跨过来的_算在周一() {
        let plan = layout([Paper.item("送机", -90, 60)], open: 0)
        #expect(plan.rows[0].blocks.map(\.item.title) == ["送机"])
        #expect(plan.rows[0].hours.first?.id == 60)
    }

    @Test(
        arguments: SampleWeek.allCases,
        [(402, 640, 1), (430, 698, 1), (375, 480, 1), (402, 640, 2.4)] as [(CGFloat, CGFloat, CGFloat)])
    func 一件不丢_点哪件就是哪件(_ sample: SampleWeek, _ screen: (width: CGFloat, room: CGFloat, scale: CGFloat)) async throws {
        let items = try await Paper.items(sample)
        for open in 0..<7 {
            let plan = layout(items, open: open, width: screen.width, room: screen.room, scale: screen.scale)
            for row in plan.rows {
                #expect(row.blocks.count + row.hidden == row.count)
                #expect(row.blocks.allSatisfy { !$0.face.rows.isEmpty })
            }
            let blocks = plan.rows.flatMap(\.blocks)
            for (index, block) in blocks.enumerated() {
                #expect(block.touch.contains(CGPoint(x: block.frame.midX, y: block.frame.midY)))
                #expect(!blocks[(index + 1)...].contains { $0.touch.insetBy(dx: 0.01, dy: 0.01).intersects(block.touch) })
                let ink = block.face.rows.map { Words.width($0, block.face.font) }.max() ?? 0
                #expect(block.face.lead + ink <= block.frame.width + 1, "\(block.face.rows)")
            }
        }
    }

    enum Evening: CaseIterable { case empty, oneLeft, allDone, allDay, pastMidnight }

    /// 打开今天，从 0:00 到 23:59 每一刻钟都排一次。
    @Test(
        arguments: Evening.allCases,
        [(402, 640, 1), (430, 698, 1), (375, 480, 1), (375, 480, 1.2), (402, 640, 1.6), (430, 698, 1.6), (375, 480, 2.4)]
            as [(CGFloat, CGFloat, CGFloat)])
    func 今天再晚也不压到明天(_ evening: Evening, _ screen: (width: CGFloat, room: CGFloat, scale: CGFloat)) {
        let start = 2 * Paper.day
        let early = Paper.item("早饭", start, start + 1)
        for minute in Array(stride(from: 0, to: Paper.day, by: 15)) + [Paper.day - 1] {
            let now = start + minute
            let items =
                switch evening {
                case .empty: [WeekItem]()
                case .oneLeft: [early, Paper.item("还有一件", now + 1, now + 31)]
                case .allDone: [early, Paper.item("刚结束", max(start, now - 60), max(start + 1, now))]
                case .allDay: [Paper.allDay("出差", 2, 2)]
                case .pastMidnight: [Paper.item("跨年", start + 23 * 60, start + Paper.day + 60)]
                }
            for isEarlyShown in [false, true] {
                let plan = layout(
                    items, isEarlyShown: isEarlyShown, width: screen.width, room: screen.room, scale: screen.scale, now: now)
                for (row, next) in zip(plan.rows, plan.rows.dropFirst()) { #expect(row.frame.maxY <= next.frame.minY + 0.01) }
                for row in plan.rows {
                    // 日期和星期，有已过的再加一行。大字时它们自己占上面一行。
                    let date =
                        plan.isRoomy
                        ? (from: row.frame.minY, height: 26 * min(1.6, screen.scale))
                        : (from: row.list.minY, height: (row.past > 0 ? 52 : 38) * screen.scale)
                    #expect(date.from + date.height <= (plan.isRoomy ? row.list.minY : row.frame.maxY) + 0.01)
                    #expect(row.blocks.allSatisfy { $0.frame.maxY <= row.frame.maxY })
                    #expect(row.hours.allSatisfy { $0.y >= row.list.minY && $0.y <= row.frame.maxY })
                }
                // “现在”的线和钟点都在今天这一行里。
                let today = plan.rows[2]
                let mark = today.marks[0].dot.y
                #expect(today.marks.count == 1 && mark >= today.list.minY)
                #expect(mark + 7 * screen.scale <= today.frame.maxY, "\(minute / 60):\(minute % 60)")
            }
        }
    }

    @Test func 小屏上也尽量写时间() async throws {
        let items = try await Paper.items(.calm)
        let block = try #require(layout(items, width: 375).rows[0].blocks.first)
        #expect(block.face.rows == ["和设计对图标稿"] && block.face.place == .beside)
    }

    @Test func 一周一百件_排一次不卡() async throws {
        let items = try await Paper.items(.crowded)
        #expect(items.count == 100)
        _ = layout(items)
        let clock = ContinuousClock()
        let phone = clock.measure { for _ in 0..<10 { _ = layout(items) } } / 10
        let mac =
            clock.measure {
                for _ in 0..<10 { _ = ColumnLayout.blocks(items, width: 1440, hour: 44, now: Paper.now) }
            } / 10
        print("一百件排一次：iPhone \(phone)，Mac \(mac)")
        // 调试版比正式版慢很多，这里只防止写出平方级的错。
        #expect(phone < .milliseconds(200) && mac < .milliseconds(100))
    }
}
