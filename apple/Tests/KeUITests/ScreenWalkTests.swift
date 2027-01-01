import XCTest

/// 定稿的画面，用虚构的数据，停在 2026 年 12 月 30 日 10:20。
final class ScreenWalkTests: Walk {
    private func open(_ week: String, _ more: [String] = [], at now: String = "2026-12-30T10:20") {
        app.launchArguments = ["--sample-data", "--sample-week=\(week)", "--sample-now=\(now)"] + more
        app.launch()
        XCTAssertTrue(app.buttons["day-0"].waitForExistence(timeout: 10))
    }

    func test看细节和打开别的日子() {
        open("busy")
        XCTAssertEqual(app.buttons["next"].label, "40 分钟后，和阿哲一对一，11:00 到 11:45，小会议室")
        snap("很忙的一周")
        tap("next")
        see("聊聊明年想做什么")
        snap("细节")
        closeSheet()

        // 露出已过的，再收起。
        tap("day-2")
        XCTAssertTrue(block("送小满上学").waitForExistence(timeout: 5))
        snap("露出已过的")
        tap("day-2")
        XCTAssertTrue(block("送小满上学").waitForNonExistence(timeout: 5))
        // 打开周四，再点一下回到今天。
        tap("day-3")
        expectOpen(3)
        snap("打开周四")
        tap("day-3")
        expectOpen(2)
    }

    func test晚上_今天不压到明天() {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        for (title, week, now, more) in [
            ("空周-2156", "empty", "2026-12-31T21:56", []), ("空周-2350", "empty", "2026-12-31T23:50", []),
            ("都过完了-2156", "busy", "2026-12-29T21:56", []), ("都过完了-2350", "busy", "2026-12-29T23:50", []),
            ("大字-空周-2350", "empty", "2026-12-31T23:50", large), ("大字-都过完了-2350", "busy", "2026-12-29T23:50", large),
        ] {
            open(week, more, at: now)
            let days = (0..<7).map { app.buttons["day-\($0)"].frame }
            for (day, next) in zip(days, days.dropFirst()) {
                XCTAssertGreaterThan(day.height, 30, title)
                XCTAssertLessThanOrEqual(day.maxY, next.minY + 0.5, title)
            }
            snap(title)
            app.terminate()
        }
    }

    func test拖动改时间和日期_摇一摇撤销() {
        open("busy")
        let who = "准备原型评审材料"
        // 打开的那天，上下拖就是改时间：往下一小时。
        drag(who, by: 28)
        expect(who, "12 月 30 日 周三，15:00 到 17:00")
        see("准备原型评审材料改到 15:00")
        snap("改了时间")
        tap("撤销")
        expect(who, "14:00 到 16:00")
        tap("重做")
        expect(who, "15:00 到 17:00")
        tap("撤销")
        // 拖到别的日子：只改日期。斜着走也一样。
        drag(who, dx: 18, by: distance(from: who, to: 4))
        expect(who, "1 月 1 日 周五，14:00 到 16:00")
        snap("改了日期")
        undoByShaking()
        expect(who, "12 月 30 日 周三，14:00")
        // 从收着的日子拖进打开的那天：落在哪里就是几点。
        let other = "给外婆拜年"
        drag(other, by: block(who).frame.minY + 3 * 28 - block(other).frame.minY)
        expect(other, "12 月 30 日 周三，17:00 到 18:00")
        tap("撤销")
        expect(other, "1 月 1 日 周五，10:00 到 11:00")
        // 快速划过是滚动，不会拿起日程，也不会点开。
        app.swipeDown()
        let start = block(who).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))
        start.press(
            forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .fast, thenHoldForDuration: 0
        )
        XCTAssertFalse(app.staticTexts["改到"].waitForExistence(timeout: 1))
        expect(who, "12 月 30 日 周三，14:00 到 16:00")
    }

    func test一句话新建() {
        open("calm")
        snap("平静的一周")
        tap("新建日程")
        see("一句话就行")
        write("看牙")
        see("没听到时间")
        XCTAssertFalse(app.buttons["添加"].isEnabled)
        snap("没听懂")
        write("明天下午 4 点 看牙")
        see("明天，12 月 31 日 周四，16:00 到 17:00")
        let (keys, field) = (app.keyboards.firstMatch, app.textFields["sentence"])
        XCTAssertLessThanOrEqual(field.frame.maxY, keys.frame.minY + 1, "输入框被键盘挡住")
        snap("听懂了")
        tap("添加")
        expect("看牙", "12 月 31 日 周四，16:00 到 17:00")
        snap("加好了")
        tap("撤销")
        XCTAssertTrue(block("看牙").waitForNonExistence(timeout: 5))
    }

    func test换周_只读_邀请_参会人() {
        open("trial")
        snap("试用的一周")
        // 只读的不能改也不能删，说清原因。
        block("元旦").tap()
        see("这个日历只能看，不能改")
        XCTAssertFalse(app.buttons["删除"].exists)
        XCTAssertFalse(app.buttons["编辑"].exists)
        snap("只读")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        // 有参会人的，删之前提醒，取消就什么都没发生。
        XCTAssertTrue(app.buttons["day-4"].waitForExistence(timeout: 5))
        tap("day-4")
        XCTAssertTrue(wait { block("跨组同步").exists && block("跨组同步").isHittable })
        block("跨组同步").tap()
        see("由组织者决定")
        snap("邀请")
        tap("删除")
        see("删除后不能撤销")
        snap("提醒不能撤销")
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(block("跨组同步").exists)
        block("跨组同步").tap()
        tap("删除")
        app.alerts.buttons["删除"].tap()
        see("不能撤销")
        XCTAssertTrue(block("跨组同步").waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["撤销"].exists)

        app.swipeLeft()
        XCTAssertTrue(wait { app.buttons["next"].label.hasPrefix("下周，1 月 4 日到 10 日") })
        XCTAssertTrue(block("启动会").exists)
        XCTAssertFalse(app.staticTexts["改到"].exists)
        snap("下周")
        app.swipeRight()
        XCTAssertTrue(wait { app.buttons["next"].label.hasPrefix("40 分钟后") })
        app.swipeRight()
        XCTAssertTrue(wait { app.buttons["next"].label.hasPrefix("上周") })
        tap("next")
        XCTAssertTrue(wait { app.buttons["next"].label.hasPrefix("40 分钟后") })
    }

    /// 只留截图：深色、大字、没有日程、没有宋体、过零点。
    func test别的样子() {
        open("empty")
        see("这周没有安排")
        snap("没有日程")
        open("busy", ["--without-song"])
        snap("没有宋体")
        for week in ["calm", "busy"] {
            open(week, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"])
            snap("大字-\(week)")
        }
        XCUIDevice.shared.appearance = .dark
        Thread.sleep(forTimeInterval: 2)
        defer { XCUIDevice.shared.appearance = .light }
        for week in ["calm", "busy"] {
            open(week)
            snap("深色-\(week)")
        }
        // 从周日 23:59 走到周一，看着的这一周跟着换。
        app.launchArguments = ["--sample-data", "--sample-week=busy", "--sample-now=2027-01-03T23:59", "--sample-ticks"]
        app.launch()
        XCTAssertTrue(app.buttons["day-6"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["day-6"].label.hasPrefix("今天，1 月 3 日"))
        XCTAssertTrue(wait(75) { app.buttons["day-0"].label.hasPrefix("今天，1 月 4 日") })
        Thread.sleep(forTimeInterval: 1)
        snap("过了零点")
    }
}
