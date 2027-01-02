import CoreGraphics
import Foundation
import KeCore
import Testing

@testable import KeLayout

/// 2026 年 12 月，从 11 月 30 日排起。现在是 30 日 10:20。
@MainActor
enum Sheet31 {
    static let day = DayRuler.day
    static let page = Page(.month, containing: CalendarDay(year: 2026, month: 12, day: 30))
    static let ruler = DayRuler(week: page.weeks[0], zone: .gmt)
    static let today = 30
    static let now = today * day + 620

    static func ruler(_ page: Page) -> DayRuler { DayRuler(week: page.weeks[0], zone: .gmt) }

    static func items(_ sample: SampleWeek, _ page: Page = page) async throws -> [DayItem] {
        let store = await InMemoryCalendarStore.sample(sample, now: ruler.date(now), zone: .gmt)
        let (first, last) = (page.weeks[0], page.weeks[page.weeks.count - 1])
        let span = DateInterval(start: first.interval(in: .gmt).start, end: last.interval(in: .gmt).end)
        return try await store.events(in: span).map(ruler(page).item)
    }

    static func item(_ title: String, _ start: Int, _ end: Int) -> DayItem {
        let time = EventTime.timed(ruler.date(start), ruler.date(end), .gmt)
        return ruler.item(Event(id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work")))
    }
    static func allDay(_ title: String, _ first: Int, _ last: Int) -> DayItem {
        let time = EventTime.allDay(first: ruler.day(first), last: ruler.day(last))
        return ruler.item(Event(id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work")))
    }
}

/// 时间条宽 140：一小时正好 10。
@MainActor
@Suite struct 时间条 {
    private func bar(_ items: [DayItem], on day: Int = 3, now: Int = Sheet31.now) -> DayBar {
        DayBar(items, on: day, now: now, width: 140, out: 4)
    }
    /// 第 3 天的几点到几点。
    private func item(_ title: String, _ from: Double, _ to: Double) -> DayItem {
        Sheet31.item(title, 3 * Sheet31.day + Int(from * 60), 3 * Sheet31.day + Int(to * 60))
    }

    @Test func 位置和长短都是真实时刻() {
        let pieces = bar([item("会", 9, 10.5), item("饭", 19, 20)]).pieces
        #expect(pieces.map(\.x) == [10, 110] && pieces.map(\.width) == [14, 9])
        #expect(DayBar.slots(140, gap: 2).map(\.x) == [0, 41, 101])
        #expect(DayBar.slots(140, gap: 2).map(\.width) == [39, 58, 39])
    }

    @Test func 撞着的后开始的在上面_合起来就是占住的时间() {
        let pieces = bar([item("长", 9, 15), item("短", 10, 11), item("接着", 15, 16)]).pieces
        #expect(pieces.map(\.item.title) == ["长", "短", "长", "接着"])
        #expect(pieces.map(\.x) == [10, 20, 30, 70])
    }

    @Test func 八点前和二十二点后的在两头伸出去() {
        let pieces = bar([item("晨跑", 6, 7), item("赶车", 7.5, 9), item("加班", 21, 23), item("夜宵", 23, 24.5)]).pieces
        #expect(pieces.map(\.x) == [-4, -4, 130, 141])
        #expect(pieces.map { $0.x + $0.width } == [-2, 9, 143, 143])
    }

    @Test func 没有长度的和很短的也看得见() {
        let pieces = bar([item("提醒", 9, 9), item("一分钟", 12, 12 + 1.0 / 60)]).pieces
        #expect(pieces.map(\.x) == [10, 40] && pieces.allSatisfy { $0.width >= 2 })
        // 时间条很窄也一样。
        let narrow = DayBar([item("提醒", 9, 9)], on: 3, now: Sheet31.now, width: 40, out: 3)
        #expect(narrow.pieces[0].width == 2)
    }

    @Test func 现在的线只在今天_太早太晚就停在两头() {
        func now(_ minute: Int, on day: Int = 3) -> CGFloat? { bar([], on: day, now: 3 * Sheet31.day + minute).now }
        #expect(now(9 * 60) == 10 && now(9 * 60, on: 4) == nil)
        #expect([0, 7 * 60, 23 * 60 + 59].map { now($0) } == [-4, -4, 144])
    }

    @Test func 说得出哪段有空() {
        func free(_ items: [DayItem], on day: Int = 3) -> String? { DayBar.free(items, on: day) }
        #expect(free([]) == "全天有空")
        #expect(free([item("晨跑", 6, 7), Sheet31.allDay("出差", 2, 4)]) == "全天有空")
        #expect(free([item("会", 9, 12), item("饭", 18, 19)]) == "下午有空")
        #expect(free([item("会", 9, 12.5)]) == "晚上有空")
        #expect(free([item("一天", 8, 22)]) == nil)
        // 前一夜一直开到早上九点的，早上就不算有空。
        let night = item("通宵", 22, 33)
        #expect(free([night], on: 4) == "下午、晚上有空")
        #expect(bar([night], on: 4).pieces.map(\.x) == [-4])
        #expect(Say.load([item("会", 9, 12)], on: 3) == "1 件日程，下午、晚上有空")
        #expect(Say.load([], on: 3) == "没有日程，全天有空")
    }
}

@MainActor
@Suite struct 大字 {
    private let ruler = DayRuler(week: Week(containing: CalendarDay(year: 2026, month: 12, day: 30)), zone: .gmt)
    private let now = 2 * DayRuler.day + 620

    private func month(_ items: [DayItem], _ count: Int = 0) -> Headline {
        let month = Month(containing: CalendarDay(year: 2026, month: 12, day: 30)).adding(months: count)
        return Headline(month: month, ahead: FarAhead(items, now: now), ruler: ruler, now: now)
    }

    @Test func 月视图说远一点的那件跨天的事() {
        let soon = Paper.item("站会", 3 * Paper.day + 570, 3 * Paper.day + 600)
        #expect(month([soon, Paper.allDay("苏州两日", 4, 5)]).spoken == "后天，苏州两日，1 月 1 日 到 1 月 2 日，共 2 天")
        #expect(month([soon, Paper.allDay("去东京出差", 14, 18)]).when == "12 天后")
        #expect(month([soon]).when == "明天 9:30" && month([soon]).item == soon)
        #expect(month([Paper.allDay("元旦", 4, 4)]).when == "后天")
        let none = month([])
        #expect(none.spoken == "往后没有安排" && !none.isEnabled)
    }

    @Test func 翻到别的月_说这是哪个月() {
        let next = month([Paper.allDay("苏州两日", 4, 5)], 1)
        #expect(next.spoken == "下个月，2027 年 1 月，点一下回到今天" && next.isAway && next.item == nil)
        #expect([-2, -1, 3].map { month([], $0).when } == ["2 个月前", "上个月", "3 个月后"])
    }

    @Test func 当天说接下来_别的日子说是哪天() {
        func day(_ items: [DayItem], _ count: Int = 0) -> Headline {
            Headline(day: ruler.day(2 + count), next: NextUp(items, now: now), ruler: ruler, now: now)
        }
        #expect(day([Paper.item("评审", now + 40, now + 100)]).spoken == "40 分钟后，评审，11:00 到 12:00")
        #expect(day([Paper.item("启动会", 7 * Paper.day + 600, 7 * Paper.day + 660)]).when == "5 天后 10:00")
        #expect(day([]).spoken == "往后没有安排")
        #expect(day([], 1).spoken == "明天，12 月 31 日 周四，点一下回到今天" && day([], -3).when == "3 天前")
    }

    @Test func iPhone最上面那一行() {
        func line(_ page: Page, _ items: [DayItem] = []) -> TopLine {
            TopLine(page, next: NextUp(items, now: now), ruler: ruler, now: now)
        }
        let today = ruler.day(2)
        let review = Paper.item("评审", now + 40, now + 100)
        #expect(line(.day(today), [review]).spoken == "40 分钟后，评审，11:00" && line(.day(today), [review]).item == review)
        #expect(line(.day(today), [Paper.item("启动会", 7 * Paper.day + 600, 7 * Paper.day + 660)]).when == "下周一")
        #expect(line(.day(today)).spoken == "往后没有安排" && !line(.day(today)).isAway)
        #expect(line(.day(today.adding(days: 1)), [review]).spoken == "明天，12 月 31 日 周四")
        #expect(line(.week(Week(containing: today))).spoken == "这周，12 月 28 日到 1 月 3 日")
        #expect(line(.month(Month(containing: today).adding(months: 1))).spoken == "下个月，2027 年 1 月")
    }

    @Test func 周视图说接下来() {
        func week(_ items: [DayItem], _ count: Int = 0) -> Headline {
            Headline(
                week: Week(containing: ruler.monday).adding(weeks: count), isEmpty: items.isEmpty, next: NextUp(items, now: now),
                ruler: ruler, now: now)
        }
        #expect(week([Paper.item("评审", now + 40, now + 100)]).spoken == "40 分钟后，评审，11:00 到 12:00")
        #expect(week([Paper.item("站会", 3 * Paper.day + 570, 3 * Paper.day + 600)]).when == "明天 9:30")
        #expect(week([]).name == "这周没有安排" && week([Paper.item("过了", 0, 60)]).name == "这周没有别的事了")
        #expect(week([], 1).spoken == "下周，1 月 4 日到 10 日，点一下回到今天")
    }
}

@MainActor
@Suite struct Mac的整月 {
    /// 窗口去掉标题和大字，剩下的地方。
    nonisolated private static let windows = [(900, 600), (1000, 700), (1440, 900), (1920, 1080)].map {
        CGSize(width: $0, height: $1 - 134)
    }

    private func layout(
        _ items: [DayItem], weeks: Int = 5, size: CGSize = windows[2], now: Int = Sheet31.now, listing: Int? = nil
    ) -> WideMonthLayout {
        WideMonthLayout(items, weeks: weeks, now: now, size: size, listing: listing)
    }

    /// 每份示例、连着几个月、四种窗口：没有一件事不见了，没有一行画到格子外面，字不出格。
    @Test(arguments: SampleWeek.allCases, -4...2)
    func 一件不丢_不出格(_ sample: SampleWeek, _ offset: Int) async throws {
        let page = Sheet31.page.adding(offset)
        let items = try await Sheet31.items(sample, page)
        let now = Sheet31.ruler(page).minutes(Sheet31.ruler.date(Sheet31.now))
        for size in Self.windows {
            let plan = layout(items, weeks: page.weeks.count, size: size, now: now)
            #expect(plan.cells.count == page.weeks.count * 7 && plan.row > 56)
            #expect(plan.top + CGFloat(page.weeks.count) * plan.row <= size.height)
            for cell in plan.cells {
                let all = items.on(cell.day)
                let strips = plan.strips.filter { $0.day / 7 == cell.day / 7 && $0.item.days.contains(cell.day) }
                #expect(strips.count + cell.entries.count + (cell.more?.count ?? 0) == all.count)
                let lowest = (strips + cell.entries).map(\.frame.maxY).max() ?? 0
                #expect(max(lowest, cell.more?.frame.maxY ?? 0) <= cell.frame.maxY)
                #expect((strips + cell.entries).allSatisfy { $0.frame.minY >= cell.barFrame.maxY })
                #expect(cell.bar.pieces.allSatisfy { $0.x >= -4 && $0.x + $0.width <= cell.barFrame.width + 4 })
            }
            for entry in plan.strips + plan.cells.flatMap(\.entries) {
                let time = entry.time.isEmpty ? 0 : WideMonthLayout.gap + Words.digits(entry.time, 11)
                #expect(WideMonthLayout.lead + Words.width(entry.name, 12) + time <= entry.frame.width + 0.01)
                #expect(!entry.name.isEmpty)
            }
        }
    }

    @Test func 六周的月份也放得下() {
        for size in Self.windows {
            let plan = layout([], weeks: 6, size: size)
            #expect(plan.cells.count == 42 && plan.cells[41].frame.maxY <= size.height && plan.row >= 55)
        }
    }

    @Test func 今天放不下时先收已过的_别的日子先收晚的() {
        func day(_ day: Int) -> [DayItem] {
            (0..<8).map { Sheet31.item("\(day)-\($0)", day * Sheet31.day + (8 + $0) * 60, day * Sheet31.day + (9 + $0) * 60) }
        }
        let plan = layout(day(Sheet31.today) + day(9))
        #expect(plan.cells[9].entries.first?.item.title == "9-0" && plan.cells[9].more?.count ?? 0 > 0)
        let shown = plan.cells[Sheet31.today].entries.map(\.item.title)
        #expect(shown.first == "30-2", "10:20 时，前两件已经过了")
        #expect(shown.count + (plan.cells[Sheet31.today].more?.count ?? 0) == 8)
    }

    @Test func 横条跨周断开_断开的那边直着伸到边上_写第几天() throws {
        let plan = layout([Sheet31.allDay("去东京出差", 12, 15)])
        #expect(plan.strips.map(\.day) == [12, 14])
        #expect(plan.strips.map(\.isAfter) == [true, false] && plan.strips.map(\.isBefore) == [false, true])
        #expect(plan.strips.map(\.time) == ["", "第 3 天"])
        #expect(abs(plan.strips[0].frame.maxX - (1440 - ColumnLayout.right)) < 0.01)
        #expect(plan.strips[1].frame.minX == ColumnLayout.left)
    }

    /// 同一周里跨天的很多：放不下的数进“还有几件”，点开看得到全部。
    @Test(arguments: windows) func 跨天的再多也看得到全部(_ size: CGSize) throws {
        let items =
            (0..<8).map { Sheet31.allDay("跨天\($0)", 7 + $0 % 3, 11 + $0 % 2) } + [
                Sheet31.item("会", 9 * Sheet31.day + 600, 9 * Sheet31.day + 660)
            ]
        let plan = layout(items, size: size, listing: 9)
        let more = try #require(plan.cells[9].more)
        let strips = plan.strips.filter { $0.item.days.contains(9) }
        #expect(strips.count + plan.cells[9].entries.count + more.count == 9 && !strips.isEmpty)
        let sheet = try #require(plan.sheet)
        #expect(sheet.entries.map(\.item.id) == items.on(9).map(\.id))
        #expect(sheet.entries[0].time == "第 3 天，共 6 天" && sheet.entries[8].time == "10:00 到 11:00")
    }

    @Test(arguments: windows) func 打开的那张纸不出窗口_太长就在里面滚(_ size: CGSize) throws {
        for day in [0, 6, 28, 34] {
            for count in [1, 12, 60] {
                let items = (0..<count).map {
                    Sheet31.item("第\($0)件", day * Sheet31.day + 480 + $0 * 5, day * Sheet31.day + 540 + $0 * 5)
                }
                let sheet = try #require(layout(items, size: size, listing: day).sheet)
                #expect(sheet.frame.minY >= 10 - 0.01 || sheet.frame.minY == layout(items, size: size).cells[day].frame.minY)
                #expect(sheet.frame.maxY <= size.height - 10 + 0.01 && sheet.frame.maxX <= size.width - 12)
                #expect(sheet.frame.contains(sheet.barFrame) && sheet.frame.maxY >= sheet.list.maxY)
                #expect(sheet.entries.count == count && sheet.isScrolling == (sheet.height > sheet.list.height))
            }
        }
    }

    @Test func 指针下面是哪天_哪件() throws {
        let items = [Sheet31.allDay("苏州两日", 16, 17), Sheet31.item("会", 9 * Sheet31.day + 600, 9 * Sheet31.day + 660)]
        let plan = layout(items)
        for cell in plan.cells { #expect(plan.day(at: CGPoint(x: cell.frame.midX, y: cell.frame.midY)) == cell.day) }
        for point in [
            CGPoint(x: 20, y: 400), CGPoint(x: 700, y: plan.top - 2), CGPoint(x: 1420, y: 400), CGPoint(x: 700, y: 760),
        ] {
            #expect(plan.day(at: point) == nil)
        }
        for entry in plan.strips + plan.cells.flatMap(\.entries) {
            #expect(plan.entry(at: CGPoint(x: entry.frame.midX, y: entry.frame.midY)) == entry)
            #expect(plan.entry(entry.item.id, on: entry.day) == entry)
        }
        // 纸盖着的地方，只认纸上的。
        let busy = (0..<40).map { Sheet31.item("第\($0)件", 9 * Sheet31.day + 480 + $0, 9 * Sheet31.day + 540 + $0) }
        let open = layout(busy, listing: 9)
        let list = try #require(open.sheet).list
        #expect(open.entry(at: CGPoint(x: list.midX, y: list.minY + 5), scrolled: 48)?.item.title == "第2件")
        #expect(open.entry(at: CGPoint(x: list.midX, y: list.minY - 5)) == nil)
    }
}

@MainActor
@Suite struct PhoneMonthTests {
    private func layout(
        _ items: [DayItem], weeks: Int = 5, width: CGFloat = 402, height: CGFloat = 660, scale: CGFloat = 1
    ) -> PhoneMonthLayout {
        PhoneMonthLayout(items, weeks: weeks, now: Sheet31.now, width: width, height: height, scale: scale)
    }

    @Test(
        arguments: SampleWeek.allCases,
        [(402, 660, 1), (320, 400, 1), (375, 520, 1.25), (440, 700, 2.4), (800, 230, 1)] as [(CGFloat, CGFloat, CGFloat)])
    func nothingIsMissing_nothingLeavesItsWeek(
        _ sample: SampleWeek, _ screen: (width: CGFloat, height: CGFloat, scale: CGFloat)
    ) async throws {
        for offset in -1...1 {
            let page = Sheet31.page.adding(offset)
            let items = try await Sheet31.items(sample, page)
            let plan = layout(
                items, weeks: page.weeks.count, width: screen.width, height: screen.height, scale: screen.scale)
            #expect(plan.scale <= 1.25 && plan.cells.count == page.weeks.count * 7)
            for cell in plan.cells {
                let bands = plan.bands.filter { $0.days.contains(cell.day) }
                #expect(bands.count + cell.names.count + cell.rest == items.on(cell.day).count)
                // The names, and the line that counts the rest.
                let lines = cell.names.count + (cell.rest > 0 && !cell.isRestBeside ? 1 : 0)
                #expect(lines == 0 || cell.top + CGFloat(lines) * plan.line <= plan.row)
                #expect(bands.allSatisfy { $0.frame.minY >= cell.frame.minY + plan.bar.maxY && $0.frame.maxY <= cell.frame.maxY })
                for name in cell.names { #expect(Words.width(name.text, plan.font) <= cell.frame.width - 11) }
            }
            for band in plan.bands {
                #expect(!plan.bands.contains { $0.id != band.id && $0.frame.insetBy(dx: 0, dy: 0.01).intersects(band.frame) })
            }
        }
    }

    @Test func bandsRunToTheEdgeWhereTheWeekCutsThem() {
        let plan = layout([Sheet31.allDay("去东京出差", 12, 15)])
        #expect(plan.bands.map(\.isAfter) == [true, false] && plan.bands.map(\.isBefore) == [false, true])
        #expect(plan.bands[0].frame.maxX == 402 && plan.bands[1].frame.minX == 0)
    }

    @Test func whenBandsTakeEveryLine_theRestIsCountedBesideTheDate() {
        let many = (0..<9).map { Sheet31.allDay("跨天\($0)", 7, 9) }
        let cell = layout(many, height: 400).cells[8]
        #expect(cell.isRestBeside && cell.rest > 0 && cell.names.isEmpty)
    }
}
