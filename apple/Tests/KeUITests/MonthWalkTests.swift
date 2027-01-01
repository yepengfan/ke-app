import XCTest

/// iPhone 的月视图：上半整月，下半选中的那天。用虚构的数据，停在 2026 年 12 月 30 日 10:20。
final class MonthWalkTests: Walk {
    private static let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]

    private func openMonth(_ sample: String, _ more: [String] = [], at now: String = "2026-12-30T10:20") {
        app.launchArguments = ["--sample-data", "--sample-week=\(sample)", "--sample-now=\(now)"] + more
        app.launch()
        tap("看整月")
        XCTAssertTrue(app.buttons["看这一周"].waitForExistence(timeout: 5))
    }

    private func cell(_ date: String) -> XCUIElement { app.buttons["date-\(date)"] }

    private func expectPicked(_ date: String, line: UInt = #line) {
        XCTAssertTrue(wait { cell(date).exists && cell(date).isSelected }, "没有选中 \(date)", line: line)
    }

    private func expectHeadline(_ text: String, line: UInt = #line) {
        XCTAssertTrue(
            wait { app.buttons["next"].label.hasPrefix(text) }, "大字应该是“\(text)”，实际是“\(app.buttons["next"].label)”", line: line)
    }

    /// 整月都在屏幕里，在大字下面，下面还看得到那天。
    private func expectWhole(_ first: String, _ last: String, line: UInt = #line) {
        XCTAssertTrue(wait { cell(first).exists && cell(last).exists }, "看不到 \(first) 或 \(last)", line: line)
        XCTAssertGreaterThan(cell(first).frame.minY, app.buttons["next"].frame.maxY - 1, line: line)
        XCTAssertLessThan(cell(last).frame.maxY, app.frame.maxY - 150, line: line)
        XCTAssertGreaterThanOrEqual(cell(first).frame.minX, 0, line: line)
        XCTAssertLessThanOrEqual(cell(last).frame.maxX, app.frame.maxX, line: line)
    }

    /// 长按拿起，拖到上半的某一天。
    private func drag(_ title: String, to date: String) {
        let (from, to) = (block(title).frame, cell(date).frame)
        let zero = app.coordinate(withNormalizedOffset: .zero)
        zero.withOffset(CGVector(dx: from.midX, dy: from.midY)).press(
            forDuration: 0.6, thenDragTo: zero.withOffset(CGVector(dx: to.midX, dy: to.midY)), withVelocity: .default,
            thenHoldForDuration: 0.2)
    }

    /// 从哪里开始划，划完手指还按着一会儿才抬。
    private func swipeHolding(from element: XCUIElement, dx: CGFloat, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), line: line)
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 4)), withVelocity: .fast,
            thenHoldForDuration: 0.8)
    }

    func test选一天_看细节_切到周再切回来() {
        openMonth("calm")
        expectHeadline("后天，苏州两日，1 月 1 日 到 1 月 2 日，共 2 天")
        expectPicked("12-30")
        expectWhole("11-30", "1-3")
        XCTAssertEqual(cell("12-30").label, "今天，12 月 30 日 周三")
        XCTAssertEqual(cell("12-26").value as? String, "1 件日程，下午、晚上有空")
        snap("平常的一个月")

        // 大字直接看细节，不翻走。
        tap("next")
        see("改到")
        snap("大字的细节")
        closeSheet()
        expectPicked("12-30")

        // 今天已过的，点日期露出来，再点收起。两处日期都行。
        cell("12-30").tap()
        see("收起")
        tap("day-30")
        XCTAssertTrue(wait { !app.staticTexts["收起"].exists })

        cell("12-16").tap()
        expectPicked("12-16")
        snap("选了 16 日")
        // 两个按钮在周和月里都在同一个位置，中间隔得开。
        let (flip, plus) = (app.buttons["看这一周"].frame, app.buttons["新建日程"].frame)
        XCTAssertGreaterThanOrEqual(plus.minX - flip.maxX, 8)
        XCTAssertGreaterThanOrEqual(min(flip.width, flip.height, plus.width, plus.height), 44)
        tap("看这一周")
        expectHeadline("2 周前，12 月 14 日到 20 日")
        expectOpen(2)
        XCTAssertEqual(app.buttons["看整月"].frame, flip)
        XCTAssertEqual(app.buttons["新建日程"].frame, plus)
        snap("到了 16 日那一周")
        // 在周里换了一天，回来就是那天。
        tap("day-4")
        expectOpen(4)
        tap("看整月")
        expectPicked("12-18")
    }

    func test换月_划过日程和日期不算点() {
        openMonth("calm")
        cell("12-31").tap()
        XCTAssertTrue(block("年终复盘").waitForExistence(timeout: 5))
        // 从日程上划过去，手指停一会儿才抬。
        swipeHolding(from: block("年终复盘"), dx: -150)
        expectHeadline("下个月，2027 年 1 月")
        expectPicked("1-1")
        XCTAssertFalse(app.staticTexts["改到"].waitForExistence(timeout: 1))
        snap("下个月")
        // 从日期上划过去：月历不在滚动区里，要另外挡住。
        swipeHolding(from: cell("1-20"), dx: -150)
        expectHeadline("2 个月后，2027 年 2 月")
        expectPicked("2-1")
        expectWhole("2-1", "2-28")
        swipeHolding(from: cell("2-10"), dx: 150)
        expectHeadline("下个月")
        expectPicked("1-1")
        // 从大字上划过去：不能又算点了大字，跳回今天。
        swipeHolding(from: app.buttons["next"], dx: -150)
        expectHeadline("2 个月后")
        // 划完马上就能点。
        cell("2-10").tap()
        expectPicked("2-10")
        tap("next")
        expectHeadline("后天，苏州两日")
        expectPicked("12-30")
        // 六周的月份也放得下。
        app.swipeRight()
        expectHeadline("上个月，2026 年 11 月")
        expectWhole("10-26", "12-6")
        snap("上个月")
    }

    func test拖到另一天只改日期_上下拖改时间_撤销() {
        openMonth("busy")
        let who = "准备原型评审材料"
        expect(who, "12 月 30 日 周三，14:00 到 16:00")
        snap("很忙的一个月")
        drag(who, to: "12-22")
        see("准备原型评审材料改到 12 月 22 日")
        XCTAssertTrue(block(who).waitForNonExistence(timeout: 5))
        expectPicked("12-30")
        snap("拖到了 22 日")
        cell("12-22").tap()
        expect(who, "12 月 22 日 周二，14:00 到 16:00")
        tap("撤销")
        cell("12-30").tap()
        expect(who, "12 月 30 日 周三，14:00 到 16:00")
        // 下半上下拖：改时间，日期不变。
        drag(who, by: 28)
        expect(who, "12 月 30 日 周三，15:00 到 17:00")
        undoByShaking()
        expect(who, "14:00 到 16:00")
        // 跨天的整件一起动，长短不变。
        cell("12-17").tap()
        expect("爸妈来上海", "12 月 17 日 到 12 月 21 日，共 5 天")
        // 没拖到月历上就松手：横条不动。
        drag("爸妈来上海", by: 60)
        XCTAssertFalse(app.staticTexts["toast"].waitForExistence(timeout: 1))
        expect("爸妈来上海", "12 月 17 日 到 12 月 21 日，共 5 天")
        drag("爸妈来上海", to: "12-18")
        cell("12-22").tap()
        expect("爸妈来上海", "12 月 18 日 到 12 月 22 日，共 5 天")
        tap("撤销")
        XCTAssertTrue(block("爸妈来上海").waitForNonExistence(timeout: 5))
        // 不拖：在细节里改到另一天。
        let weekdays = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: 200, dy: cell("11-30").frame.minY - 12))
        cell("12-30").tap()
        block("和小林吃午饭").tap()
        see("改到")
        app.datePickers.firstMatch.buttons.firstMatch.tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS '12月31日'")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()
        // 先收起日期小窗，再收起细节。点在“周几”那一行：都收好以后，多点一下也不会点到别的。
        for _ in 0..<5 where app.staticTexts["改到"].exists {
            weekdays.tap()
            _ = app.staticTexts["改到"].waitForNonExistence(timeout: 2)
        }
        see("和小林吃午饭改到")
        cell("12-31").tap()
        expect("和小林吃午饭", "12 月 31 日 周四，12:15 到 13:15")
        tap("撤销")
        XCTAssertTrue(block("和小林吃午饭").waitForNonExistence(timeout: 5))
    }

    /// 下半能滚到底，最后一件在两个按钮上面，不被挡住。
    func test很忙的一天滚到底() {
        openMonth("crowded")
        cell("12-31").tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS '，12 月 31 日 周四，'"))
        XCTAssertTrue(day.firstMatch.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(day.count, 10)
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.95))
        for _ in 0..<3 { low.press(forDuration: 0.05, thenDragTo: low.withOffset(CGVector(dx: 0, dy: -260))) }
        XCTAssertTrue(
            wait { (day.allElementsBoundByIndex.map(\.frame.maxY).max() ?? .infinity) <= app.buttons["新建日程"].frame.minY })
        expectPicked("12-31")
        snap("很忙的一天滚到底")
    }

    func test一句话新建_不写日期就是选中的那天() {
        openMonth("calm")
        cell("12-17").tap()
        expectPicked("12-17")
        tap("新建日程")
        see("不写日期就是 12 月 17 日 周四")
        snap("选了日子再新建")
        write("下午 4 点 看牙")
        see("12 月 17 日 周四，16:00 到 17:00")
        tap("添加")
        expect("看牙", "12 月 17 日 周四，16:00 到 17:00")
        expectPicked("12-17")
        tap("撤销")
        XCTAssertTrue(block("看牙").waitForNonExistence(timeout: 5))
        // 写了别的月：翻过去，选中那天。
        write("2 月 9 日全天 搬家")
        tap("添加")
        expectHeadline("2 个月后，2027 年 2 月")
        expectPicked("2-9")
        expect("搬家", "2 月 9 日 周二，全天")
        snap("加到了 2 月")
    }

    func test重复日程问改哪些_几件跨天的都看得到_只读的不能动() {
        openMonth("trial")
        // 只读的拖不动，说清原因。
        cell("1-1").tap()
        XCTAssertTrue(block("元旦").waitForExistence(timeout: 5))
        drag("元旦", to: "12-24")
        see("这个日历只能看，不能改")
        XCTAssertTrue(block("元旦").exists)

        app.swipeLeft()
        expectHeadline("下个月")
        cell("1-13").tap()
        for name in ["展台搭建", "请假照看小猫", "水管检修"] { XCTAssertTrue(block(name).waitForExistence(timeout: 5), name) }
        snap("同一周好几件跨天的")
        // 每周一的会，拖到周二。
        cell("1-11").tap()
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
        drag("启动会", to: "1-12")
        XCTAssertTrue(app.buttons["只改这一次"].waitForExistence(timeout: 5))
        snap("问改哪些")
        tap("取消")
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
        // 先改这次及以后：下一周的也到了周二，前一周的不动。
        drag("启动会", to: "1-12")
        tap("改这次及以后")
        cell("1-19").tap()
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        cell("1-4").tap()
        expect("启动会", "1 月 4 日 周一，10:00 到 11:00")
        tap("撤销")
        cell("1-18").tap()
        expect("启动会", "1 月 18 日 周一，10:00 到 11:00")
        cell("1-11").tap()
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
        // 再只改这一次。
        drag("启动会", to: "1-12")
        tap("只改这一次")
        XCTAssertTrue(block("启动会").waitForNonExistence(timeout: 5))
        cell("1-12").tap()
        expect("启动会", "1 月 12 日 周二，10:00 到 11:00")
        cell("1-18").tap()
        expect("启动会", "1 月 18 日 周一，10:00 到 11:00")
        tap("撤销")
        cell("1-11").tap()
        expect("启动会", "1 月 11 日 周一，10:00 到 11:00")
    }

    /// 提示框是不是开着、写着这句。
    private func seeAlert(_ text: String, line: UInt = #line) {
        let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "没有说“\(text)”", line: line)
    }

    private func answer(_ name: String, line: UInt = #line) {
        app.alerts.buttons[name].tap()
        XCTAssertTrue(app.alerts.buttons[name].waitForNonExistence(timeout: 5), line: line)
    }

    /// 和周视图同一套规则：删除都先问，单独改过的先提醒或者不让改，没答应就什么都不动。
    func test删除先问_单独改过的先提醒或者不让改() {
        openMonth("trial")
        // 单件：先说有的内容补不回来。
        let lunch = "和小林吃午饭"
        block(lunch).tap()
        tap("删除")
        seeAlert("可能补不回来")
        snap("删除先问")
        answer("取消")
        XCTAssertTrue(block(lunch).exists)
        block(lunch).tap()
        tap("删除")
        answer("删除")
        see("已删除")
        XCTAssertTrue(block(lunch).waitForNonExistence(timeout: 5))
        expectPicked("12-30")
        tap("撤销")
        XCTAssertTrue(block(lunch).waitForExistence(timeout: 5))

        // 每周一的会，单独挪过一次。
        app.swipeLeft()
        expectHeadline("下个月")
        cell("1-18").tap()
        expect("启动会", "1 月 18 日 周一，10:00 到 11:00")
        drag("启动会", to: "1-19")
        tap("只改这一次")
        cell("1-19").tap()
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        // 从单独改过的这次开始，不让一起改。
        drag("启动会", to: "1-20")
        tap("改这次及以后")
        seeAlert("一起改会让它变成两件")
        snap("不让一起改")
        answer("好")
        expect("启动会", "1 月 19 日 周二，10:00 到 11:00")
        // 从后面一次开始：先说不能撤销。取消就放回去，之前的还能撤销。
        cell("1-25").tap()
        expect("启动会", "1 月 25 日 周一，10:00 到 11:00")
        drag("启动会", to: "1-26")
        tap("改这次及以后")
        seeAlert("之前的改动也不能再撤销")
        snap("改完不能撤销")
        answer("取消")
        expect("启动会", "1 月 25 日 周一，10:00 到 11:00")
        // 删这次及以后，也要再问一次。
        block("启动会").tap()
        tap("删除")
        seeAlert("可能补不回来")
        snap("问删哪些")
        tap("删这次及以后")
        seeAlert("之前的改动也不能再撤销")
        snap("删完不能撤销")
        answer("取消")
        expect("启动会", "1 月 25 日 周一，10:00 到 11:00")
        undoByShaking()
        cell("1-18").tap()
        expect("启动会", "1 月 18 日 周一，10:00 到 11:00")
        // 撤销过也算单独改过。这次答应：改了，提示里没有撤销。
        cell("1-25").tap()
        expect("启动会", "1 月 25 日 周一，10:00 到 11:00")
        drag("启动会", to: "1-26")
        tap("改这次及以后")
        seeAlert("之前的改动也不能再撤销")
        answer("仍然修改")
        see("改到")
        XCTAssertFalse(app.buttons["撤销"].exists)
        cell("1-26").tap()
        expect("启动会", "1 月 26 日 周二，10:00 到 11:00")
        cell("1-18").tap()
        expect("启动会", "1 月 18 日 周一，10:00 到 11:00")
    }

    /// 只留截图：几乎空、大字、没有日程、过零点跨月。
    func test别的样子() {
        openMonth("sparse")
        snap("几乎空")
        openMonth("empty")
        expectHeadline("往后没有安排")
        snap("没有日程")
        for sample in ["calm", "busy"] {
            openMonth(sample, Self.large)
            snap("大字-\(sample)")
            tap("看这一周")
            snap("大字-周-\(sample)")
        }
        openMonth("calm", ["--sample-ticks"], at: "2026-12-31T23:59")
        expectPicked("12-31")
        XCTAssertTrue(wait(75) { cell("1-1").exists && cell("1-1").label.hasPrefix("今天") })
        expectPicked("1-1")
        expectWhole("1-1", "1-31")
        snap("过了零点")
    }
}
