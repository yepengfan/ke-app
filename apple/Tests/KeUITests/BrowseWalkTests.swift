import XCTest

/// 周和月：只用来浏览，点哪天去哪天的当天。用虚构的数据，停在 2026 年 12 月 30 日 10:20。
final class BrowseWalkTests: Walk {
    private func open(_ sample: String, _ view: String, _ more: [String] = [], at now: String = "2026-12-30T10:20") {
        app.launchArguments =
            ["--sample-data", "--sample-week=\(sample)", "--sample-now=\(now)", "--sample-view=\(view)"] + more
        app.launch()
        XCTAssertTrue(app.buttons["top"].waitForExistence(timeout: 10))
    }

    /// 都在屏幕里，在最上面那行下面、按钮上面。
    private func expectWhole(_ first: String, _ last: String, line: UInt = #line) {
        XCTAssertTrue(wait { app.buttons[first].exists && app.buttons[last].exists }, "看不到 \(first) 或 \(last)", line: line)
        let (start, end) = (app.buttons[first].frame, app.buttons[last].frame)
        XCTAssertGreaterThan(start.minY, app.buttons["top"].frame.maxY - 1, line: line)
        XCTAssertLessThanOrEqual(end.maxY, app.buttons["新建日程"].frame.minY + 1, line: line)
        XCTAssertGreaterThanOrEqual(start.minX, 0, line: line)
        XCTAssertLessThanOrEqual(end.maxX, app.frame.maxX, line: line)
    }

    /// 在这一行上面左右划，手指一直在屏幕里。
    private func swipe(_ dx: CGFloat, over id: String) {
        let (x, y) = (app.frame.midX, app.buttons[id].frame.midY)
        at(x - dx / 2, y).press(
            forDuration: 0.01, thenDragTo: at(x + dx / 2, y + 4), withVelocity: .fast, thenHoldForDuration: 0)
    }

    func test一周_七天一样高_点一天就去_切来切去停在同一天() {
        open("calm", "week")
        expectTop("这周")
        expectPicked("week-12-30")
        expectWhole("week-12-28", "week-1-3")
        let heights = ["12-28", "12-29", "12-30", "12-31", "1-1", "1-2", "1-3"].map { app.buttons["week-\($0)"].frame.height }
        XCTAssertEqual(Set(heights.map { Int($0.rounded()) }).count, 1, "七天不一样高：\(heights)")
        XCTAssertTrue((app.buttons["week-12-29"].value as? String ?? "").contains("13:00 牙医复诊"))
        snap("一周")
        // 按钮在三个画面里都在同一个位置。
        let spots = ["看一天", "看一周", "看整月", "新建日程"].map { app.buttons[$0].frame }
        tap("week-12-29")
        expectPicked("strip-12-29")
        expect("牙医复诊", "13:00 到 14:00")
        XCTAssertEqual(["看一天", "看一周", "看整月", "新建日程"].map { app.buttons[$0].frame }, spots)
        // 从当天去月，停在 29 日；在当天换一天，周也跟着。
        tap("看整月")
        expectPicked("day-12-29")
        XCTAssertEqual(["看一天", "看一周", "看整月", "新建日程"].map { app.buttons[$0].frame }, spots)
        tap("看一天")
        tap("strip-1-2")
        tap("看一周")
        expectPicked("week-1-2")
        // 划到下周：还是周六，手指划过的那天不算点。
        swipe(-200, over: "week-12-30")
        expectTop("下周，1 月 4 日到 10 日")
        expectPicked("week-1-9")
        snap("下周")
        tap("今天")
        expectTop("这周")
        expectPicked("week-12-30")
    }

    /// Farther than the pages that exist on either side, so they are numbered anew around today.
    func test从几个月后回今天_页和日期都在原位() {
        open("calm", "day")
        let left = app.buttons["strip-12-28"].frame.minX
        tap("看整月")
        for day in ["day-12-16", "day-1-20", "day-2-10"] { swipe(-200, over: day) }
        expectTop("3 个月后，2027 年 3 月")
        tap("day-3-10")
        expectPicked("strip-3-10")
        expectTop("70 天后")
        tap("今天")
        expectPicked("strip-12-30")
        XCTAssertTrue(wait { app.buttons["strip-12-28"].frame.minX == left })
        XCTAssertTrue(block("版本评审").isHittable)
        flick(dx: -200)
        expectPicked("strip-12-31")
        flick(dx: 200)
        expectPicked("strip-12-30")
    }

    func test整月_翻页_点一天就去当天() {
        open("calm", "month")
        expectTop("这个月，2026 年 12 月")
        expectPicked("day-12-30")
        expectWhole("day-11-30", "day-1-3")
        XCTAssertEqual(app.buttons["day-12-30"].label, "今天，12 月 30 日 周三")
        snap("平常的一个月")
        swipe(-200, over: "day-12-16")
        expectTop("下个月，2027 年 1 月")
        expectPicked("day-1-30")
        snap("下个月")
        // 没有 30 日的月，停在最后一天。
        swipe(-200, over: "day-1-20")
        expectTop("2 个月后，2027 年 2 月")
        expectPicked("day-2-28")
        expectWhole("day-2-1", "day-2-28")
        tap("day-2-10")
        expectPicked("strip-2-10")
        expectTop("42 天后")
        tap("看整月")
        expectPicked("day-2-10")
        tap("今天")
        expectPicked("day-12-30")
        // 六周的月份也放得下。
        swipe(200, over: "day-12-16")
        expectTop("上个月，2026 年 11 月")
        expectWhole("day-10-26", "day-12-6")
        snap("六周的月份")
    }

    func test很忙的周和月_跨天的横条() {
        open("busy", "week")
        snap("很忙的一周")
        tap("看整月")
        snap("很忙的一个月")
        open("trial", "month")
        swipe(-200, over: "day-12-16")
        expectTop("下个月")
        let busy = app.buttons["day-1-13"].value as? String ?? ""
        for name in ["展台搭建", "请假照看小猫", "水管检修"] { XCTAssertTrue(busy.contains(name), "没说\(name)：\(busy)") }
        snap("同一周好几件跨天的")
        open("empty", "week")
        snap("没有日程的一周")
        open("crowded", "week")
        snap("最多的一周")
        tap("看整月")
        snap("最多的一个月")
    }

    func test在周和月里用加号_不写日期就是选中的那天() {
        open("calm", "month")
        tap("day-12-17")
        tap("看整月")
        tap("新建日程")
        see("不写日期就是 12 月 17 日 周四")
        write("下午 4 点 看牙")
        tap("添加")
        see("已添加看牙")
        XCTAssertTrue(wait { (app.buttons["day-12-17"].value as? String ?? "").contains("看牙") })
        snap("加到了 17 日")
        tap("撤销")
        XCTAssertTrue(wait { !(app.buttons["day-12-17"].value as? String ?? "").contains("看牙") })
        // 写了别的月：翻过去，选中那天。
        write("2 月 9 日全天 搬家")
        tap("添加")
        expectTop("2 个月后，2027 年 2 月")
        expectPicked("day-2-9")
    }

    func test过了零点_看着的这一周跟着换() {
        open("busy", "week", ["--sample-ticks"], at: "2027-01-03T23:59")
        XCTAssertTrue(app.buttons["week-1-3"].label.hasPrefix("今天，1 月 3 日"))
        XCTAssertTrue(wait(75) { app.buttons["week-1-4"].exists && app.buttons["week-1-4"].label.hasPrefix("今天") })
        expectPicked("week-1-4")
    }
}
