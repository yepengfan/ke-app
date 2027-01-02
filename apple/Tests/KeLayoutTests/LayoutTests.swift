import CoreGraphics
import Foundation
import KeCore
import Testing

@testable import KeLayout

/// 2026 年 12 月 28 日那一周，现在是周三 10:20。
@MainActor
struct Paper {
  static let day = DayRuler.day
  static let now = 2 * day + 620
  static let ruler = DayRuler(
    week: Week(containing: CalendarDay(year: 2026, month: 12, day: 28)), zone: .gmt)

  static func items(_ sample: SampleWeek) async throws -> [DayItem] {
    let now = ruler.date(now)
    let store = await InMemoryCalendarStore.sample(sample, now: now, zone: .gmt)
    return try await store.events(in: Week(containing: now, in: .gmt).interval(in: .gmt)).map(
      ruler.item)
  }

  static func item(_ title: String, _ start: Int, _ end: Int) -> DayItem {
    let time = EventTime.timed(ruler.date(start), ruler.date(end), .gmt)
    return ruler.item(
      Event(
        id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work"))
    )
  }
  static func allDay(_ title: String, _ first: Int, _ last: Int) -> DayItem {
    let time = EventTime.allDay(first: ruler.day(first), last: ruler.day(last))
    return ruler.item(
      Event(
        id: EventID(series: title), fields: EventFields(title: title, time: time, calendar: "work"))
    )
  }
}

@MainActor
@Suite struct Mac的七列 {
  private func blocks(_ items: [DayItem], width: CGFloat = 1440) -> [ColumnLayout.Block] {
    ColumnLayout.blocks(items, width: width, hour: 44, now: Paper.now)
  }

  @Test(arguments: [(600, 44), (900, 44), (1200, 64), (3000, 72)])
  func 每小时的高度是四的倍数(_ window: CGFloat, _ hour: CGFloat) {
    #expect(ColumnLayout.hour(window: window) == hour)
  }

  @Test func 两件重叠并排_三件只分两列_叠着的也露出名字() {
    let two = blocks([
      Paper.item("甲", 600, 660), Paper.item("乙", 630, 700), Paper.item("丙", 700, 760),
    ])
    #expect(two.map(\.frame.width).map { Int($0) } == [87, 90, 180])
    #expect(two[1].frame.minX > two[0].frame.maxX)

    let three = blocks([
      Paper.item("甲", 570, 660), Paper.item("乙", 600, 660), Paper.item("丙", 600, 690),
    ])
    #expect(three.filter(\.isRaised).map(\.item.title) == ["乙"])
    #expect(three[2].frame.minX == three[0].frame.minX + 8)
    #expect(three[2].frame.minY >= three[0].frame.minY + three[0].top + three[0].line)
    // 几乎同时开始的写不下名字，才加第三列。
    let tight = blocks([
      Paper.item("甲", 600, 660), Paper.item("乙", 605, 660), Paper.item("丙", 610, 690),
    ])
    #expect(tight.allSatisfy { !$0.isRaised })
  }

  @Test func 跨零点的两天各一段_超过一天的进横条() {
    let items = [
      Paper.item("跨年晚饭", 3 * Paper.day + 1140, 4 * Paper.day + 30),
      Paper.item("去杭州", 1080, 2 * Paper.day),
    ]
    let dinner = blocks(items)
    #expect(dinner.map(\.day) == [3, 4])
    #expect(dinner.map(\.isContinued) == [false, true])
    #expect(ColumnLayout.band(items, width: 1440).map(\.item.title) == ["去杭州"])
  }

  @Test func 横条撞了换行_跨周的只画这周的部分() {
    let band = ColumnLayout.band(
      [
        Paper.allDay("上周开始", -3, 1), Paper.allDay("中间", 1, 2), Paper.allDay("到下周", 2, 16),
        Paper.allDay("下周", 7, 7),
      ],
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
        block.lines.allSatisfy {
          block.lead + Words.width($0, block.font) <= block.frame.width + 1
        }, "\(block.lines)")
    }
  }
}

/// Midnight to midnight, a point a minute.
@MainActor
@Suite struct PhoneDayTests {
  nonisolated private static let screens: [(width: CGFloat, scale: CGFloat)] = [
    (402, 1), (320, 1), (375, 1.3), (440, 2.4),
  ]

  private func layout(
    _ items: [DayItem], on day: Int = 2, width: CGFloat = 402, scale: CGFloat = 1,
    now: Int = Paper.now
  ) -> PhoneDayLayout {
    PhoneDayLayout(items, on: day, now: now, screen: width, scale: scale)
  }
  private func at(_ from: Int, _ to: Int, _ title: String = "会") -> DayItem {
    Paper.item(title, 2 * Paper.day + from, 2 * Paper.day + to)
  }

  @Test func heightIsLength_andPositionIsTime() {
    let plan = layout([at(600, 690)])
    #expect(plan.hour == 60 && plan.height == 24 * 60 + 24)
    #expect(
      plan.blocks[0].frame.minY == PhoneDayLayout.pad + 600 && plan.blocks[0].frame.height == 89)
    #expect(plan.minutes(45) == 45)
    #expect(layout([], scale: 2.4).hour == 102)
  }

  @Test func overlappingOnesAreSideBySide_theRestUsesTheWholeWidth() {
    let plan = layout([at(600, 660, "甲"), at(630, 700, "乙"), at(640, 700, "丙"), at(700, 760, "丁")])
    #expect(plan.blocks.map(\.item.title) == ["甲", "乙", "丙", "丁"])
    #expect(Set(plan.blocks.prefix(3).map(\.frame.minX)).count == 3)
    #expect(plan.blocks[3].frame.width == plan.width)
    for (index, one) in plan.blocks.enumerated() {
      #expect(
        !plan.blocks[(index + 1)...].contains {
          $0.frame.insetBy(dx: 0.01, dy: 0.01).intersects(one.frame)
        })
    }
  }

  @Test func lastNightsEventSaysUntilWhen_andTomorrowsPartIsNotDrawn() {
    let night = Paper.item("通宵", 2 * Paper.day - 60, 2 * Paper.day + 90)
    let late = Paper.item("跨年晚饭", 2 * Paper.day + 1140, 3 * Paper.day + 30)
    let plan = layout([night, late])
    #expect(plan.blocks.map(\.face.time) == ["到 1:30", "19:00"])
    #expect(plan.blocks[0].frame.minY == PhoneDayLayout.pad)
    #expect(plan.blocks[1].frame.maxY <= plan.y(3 * Paper.day))
  }

  @Test func veryShortOnesStillShowTheirName_evenJustBeforeMidnight() {
    let plan = layout([at(540, 540, "提醒"), at(1435, 1439, "关灯")])
    #expect(plan.blocks.map(\.frame.height) == [19, 19])
    #expect(plan.blocks[1].frame.maxY <= plan.height - PhoneDayLayout.pad)
    #expect(plan.blocks.allSatisfy { $0.face.line <= $0.frame.height && $0.face.place == .beside })
  }

  @Test(arguments: SampleWeek.allCases, screens)
  func nothingIsMissing_andNoWordLeavesItsBlock(
    _ sample: SampleWeek, _ screen: (width: CGFloat, scale: CGFloat)
  ) async throws {
    let items = try await Paper.items(sample)
    for day in 0..<7 {
      let plan = layout(items, on: day, width: screen.width, scale: screen.scale)
      let strips = PhoneDayLayout.allDay(items, on: day, screen: screen.width, scale: screen.scale)
      let open = PhoneDayLayout.allDay(
        items, on: day, screen: screen.width, scale: screen.scale, isUnfolded: true)
      let mine = items.filter { $0.days.contains(day) }
      #expect(Set((plan.blocks + open.blocks).map(\.item.id)) == Set(mine.map(\.id)))
      #expect(
        strips.blocks.count + strips.rest == open.blocks.count && strips.blocks.count <= 2
          && open.rest == 0)
      for block in plan.blocks + open.blocks {
        let ink = block.face.rows.map { Words.width($0, block.face.font) }.max() ?? 0
        #expect(
          !block.face.rows.isEmpty && block.face.lead + ink <= block.frame.width + 1,
          "\(block.face.rows)")
        #expect(
          block.face.top + CGFloat(block.face.rows.count) * block.face.line <= block.frame.height
            + 1)
        #expect(block.runsOn || block.frame.maxX <= screen.width - Phone.margin + 0.01)
      }
    }
  }

  @Test func theLineOfNowKeepsOffTheWords_andIsOnlyThereToday() throws {
    let now = Paper.now
    let plan = layout([Paper.item("版本评审", now - 15, now + 45)])
    let line = try #require(plan.nowLine.first)
    let face = plan.blocks[0].face
    #expect(line.minX >= plan.gutter + face.lead + Words.width("版本评审", face.font))
    #expect(layout([]).nowLine.map(\.width) == [plan.width])
    #expect(layout([], on: 3).nowLine.isEmpty)
  }

  @Test func allDayRowsSayWhichDayItIs_andReachTheEdgeWhenTheyGoOn() {
    let items = [
      Paper.allDay("苏州两日", 4, 5), Paper.item("去杭州", 2 * Paper.day + 1080, 4 * Paper.day + 720),
    ]
    func rows(_ day: Int) -> [PhoneDayLayout.Block] {
      PhoneDayLayout.allDay(items, on: day, screen: 402, scale: 1).blocks
    }
    #expect(rows(2).map(\.face.time) == ["18:00 起"] && rows(3).map(\.face.time) == ["第 2 天"])
    #expect(rows(4).map(\.face.time) == ["到 12:00", "第 1 天"])
    #expect(rows(2)[0].frame.maxX == 402 && rows(4)[0].frame.maxX == 402 - Phone.margin)
    let many = (0..<3).map { Paper.allDay("事\($0)", 2, 2) }
    let folded = PhoneDayLayout.allDay(many, on: 2, screen: 402, scale: 1)
    #expect(folded.blocks.count == 1 && folded.rest == 2 && folded.isFoldable)
    #expect(
      PhoneDayLayout.allDay(Array(many.prefix(2)), on: 2, screen: 402, scale: 1).blocks.count == 2)
  }

  @Test func aHundredAWeekIsQuick() async throws {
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

@MainActor
@Suite struct PhoneWeekTests {
  nonisolated private static let screens: [(width: CGFloat, height: CGFloat, scale: CGFloat)] = [
    (402, 660, 1), (320, 420, 1), (375, 520, 1.3), (402, 660, 2.4), (800, 220, 1),
  ]

  @Test(arguments: SampleWeek.allCases, screens)
  func sevenRowsOfTheSameHeight_nothingIsMissing(
    _ sample: SampleWeek, _ screen: (width: CGFloat, height: CGFloat, scale: CGFloat)
  ) async throws {
    let items = try await Paper.items(sample)
    let plan = PhoneWeekLayout(
      items, now: Paper.now, width: screen.width, height: screen.height, scale: screen.scale)
    #expect(plan.rows.map(\.day) == Array(0..<7))
    let fits = screen.scale <= 1.3 && screen.height > 300
    if fits { #expect(Set(plan.rows.map(\.height)) == [(screen.height / 7).rounded(.down)]) }
    for row in plan.rows {
      #expect(row.lines.count + row.rest == items.on(row.day).count)
      let top = PhoneWeekLayout.top + PhoneWeekLayout.bar + PhoneWeekLayout.gap
      #expect(row.lines.allSatisfy { top + $0.origin.y + plan.line <= row.height })
      if !fits { #expect(row.rest == 0) }
      if row.rest > 0 { #expect(!row.lines.contains { $0.origin == row.more }) }
      for line in row.lines {
        let right =
          line.origin.x + PhoneWeekLayout.mark + plan.side + Words.width(line.name, plan.font)
        #expect(right <= plan.room + 1, "\(line.name)")
      }
    }
  }
}
