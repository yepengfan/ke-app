import XCTest

/// 当天：看、点空白新建、挪动、换天。用虚构的数据，停在 2026 年 12 月 30 日 10:20。
final class DayWalkTests: Walk {
    private func open(_ sample: String = "calm", _ more: [String] = [], at now: String = "2026-12-30T10:20") {
        app.launchArguments = ["--sample-data", "--sample-week=\(sample)", "--sample-now=\(now)"] + more
        app.launch()
        XCTAssertTrue(app.buttons["top"].waitForExistence(timeout: 10))
    }

    func test打开就是今天_停在现在附近_看细节() {
        open()
        expectPicked("strip-12-30")
        expectTop("40 分钟后，和阿哲一对一，11:00")
        // 正在开的会整个看得见，在日期条和按钮之间。
        let (now, strip) = (block("版本评审").frame, app.buttons["strip-12-30"].frame)
        XCTAssertGreaterThanOrEqual(now.minY, strip.maxY)
        XCTAssertLessThan(now.maxY, app.buttons["新建日程"].frame.minY)
        XCTAssertEqual(block("版本评审").value as? String, "正在进行")
        snap("当天")
        tap("top")
        see("聊聊明年想做什么")
        snap("细节")
        closeSheet()
        // 点块也是细节。
        block("版本评审").tap()
        see("三楼会议室")
        tap("编辑")
        see("编辑日程")
        snap("编辑")
        tap("取消")
        XCTAssertTrue(app.textFields["edit-name"].waitForNonExistence(timeout: 5))
    }

    func test点空白新建_遇到后面的事就缩短_不写名字不留() {
        open()
        let before = count
        tapFree("12:30")
        expectDraft("12:30 到 13:30")
        snap("草稿")
        // 名字空着，点别处就取消，什么都不留。
        block("和阿哲一对一").tap()
        expectNoDraft()
        XCTAssertFalse(app.staticTexts["改到"].exists)
        // 后面 14:00 有事，缩短到它开始。
        tapFree("13:30")
        expectDraft("13:30 到 14:00")
        tap("不要了")
        expectNoDraft()
        // 前一件 11:45 才完，从它结束开始。
        tapFree("11:30")
        expectDraft("11:45 到 12:45")
        // 没写名字就回车，也什么都不留。
        name("\n")
        expectNoDraft()
        XCTAssertEqual(count, before)
        XCTAssertFalse(app.buttons["撤销"].exists)
    }

    func test写名字_拖着挪_改长短_回车存好_撤销() {
        open()
        tapFree("12:30")
        expectDraft("12:30")
        name("和小周吃饭")
        pull(.whole, minutes: -15)
        expectDraft("12:15 到 13:15")
        pull(.bottom, minutes: -30)
        expectDraft("12:15 到 12:45")
        pull(.top, minutes: -15)
        expectDraft("12:00 到 12:45")
        snap("挪过的草稿")
        name("\n")
        expect("和小周吃饭", "12 月 30 日 周三，12:00 到 12:45")
        see("已添加和小周吃饭，周三 12:00")
        snap("存好了")
        tap("撤销")
        // It is said for two seconds only, so look for it first.
        see("已撤销")
        XCTAssertTrue(block("和小周吃饭").waitForNonExistence(timeout: 5))
        // 说一声就走，不一直盖着最下面的日程。
        XCTAssertTrue(app.staticTexts["toast"].waitForNonExistence(timeout: 4))
        // 有名字时点别处：也存好。点空白不会接着又新建一件。
        tapFree("16:00")
        name("寄快递")
        tapFree("17:00")
        expect("寄快递", "16:00 到 17:00")
        expectNoDraft()
        tap("撤销")
        XCTAssertTrue(block("寄快递").waitForNonExistence(timeout: 5))
        // 换一天也一样：存好，再过去。
        tapFree("16:00")
        name("寄快递")
        tap("strip-12-31")
        expectPicked("strip-12-31")
        expectNoDraft()
        tap("strip-12-30")
        expect("寄快递", "12 月 30 日 周三，16:00 到 17:00")
    }

    func test滚动和左右划从空白处开始_不会误建() {
        open()
        let before = count
        flick(dy: -220)
        expectNoDraft()
        flick(dy: 220)
        expectNoDraft()
        flick(dx: -240)
        expectPicked("strip-12-31")
        expectNoDraft()
        flick(dx: 240)
        expectPicked("strip-12-30")
        expectNoDraft()
        // 从日程上划过去，也不会点开它。
        bring(block("准备评审材料"))
        let start = block("准备评审材料").coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(
            forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: -220, dy: 4)), withVelocity: .fast,
            thenHoldForDuration: 0.5)
        expectPicked("strip-12-31")
        XCTAssertFalse(app.staticTexts["改到"].exists)
        // 日期条左右划是一周。
        app.buttons["strip-12-30"].swipeLeft()
        expectPicked("strip-1-7")
        snap("下周四")
        tap("今天")
        expectPicked("strip-12-30")
        XCTAssertEqual(count, before)
    }

    func test按住再拖_改时间_改日期_摇一摇撤销() {
        open()
        let who = "准备评审材料"
        drag(who, minutes: -60)
        expect(who, "12 月 30 日 周三，13:00 到 14:30")
        see("准备评审材料改到 13:00")
        snap("改了时间")
        tap("撤销")
        expect(who, "14:00 到 15:30")
        // 放到上面的日期上：换到那天，几点不变，人留在今天。
        drag(who, to: "1-3")
        see("准备评审材料改到周日")
        XCTAssertTrue(block(who).waitForNonExistence(timeout: 5))
        expectPicked("strip-12-30")
        tap("strip-1-3")
        expect(who, "1 月 3 日 周日，14:00 到 15:30")
        undoByShaking()
        XCTAssertTrue(block(who).waitForNonExistence(timeout: 5))
        snap("空的一天")
        // 全天的事：拖到另一天。
        tap("strip-1-1")
        expect("苏州两日", "1 月 1 日 到 1 月 2 日，共 2 天")
        snap("有全天的事")
        drag("苏州两日", to: "1-2")
        XCTAssertTrue(block("苏州两日").waitForNonExistence(timeout: 5))
        tap("strip-1-3")
        expect("苏州两日", "1 月 2 日 到 1 月 3 日，共 2 天")
        tap("撤销")
        XCTAssertTrue(block("苏州两日").waitForNonExistence(timeout: 5))
    }

    func test从草稿进完整编辑_改重复_下周也有() {
        open()
        tapFree("16:00")
        name("交水费")
        tap("更多")
        see("新日程")
        XCTAssertEqual(app.textFields["edit-name"].value as? String, "交水费")
        snap("完整编辑")
        // 取消是回到草稿，名字还在。
        tap("取消")
        expectDraft("16:00 到 17:00")
        XCTAssertEqual(app.textFields["draft-name"].value as? String, "交水费")
        tap("更多")
        let rule = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '重复'")).firstMatch
        XCTAssertTrue(rule.waitForExistence(timeout: 5))
        rule.tap()
        tap("每周")
        tap("添加")
        expect("交水费", "16:00 到 17:00")
        app.buttons["strip-12-31"].swipeLeft()
        expectPicked("strip-1-6")
        expect("交水费", "1 月 6 日 周三，16:00 到 17:00")
        tap("今天")
        tap("撤销")
        XCTAssertTrue(block("交水费").waitForNonExistence(timeout: 5))
    }

    func test草稿开着切到后台_转屏_回来接着写_不存两份() {
        open()
        tapFree("16:00")
        name("写到一半")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        expectDraft("16:00 到 17:00")
        XCTAssertEqual(app.textFields["draft-name"].value as? String, "写到一半")
        // An iPhone stays upright. An iPad turns, and the draft stays in sight.
        // The page and the dates start at the left edge as before, not half a page off.
        func lefts() -> [CGFloat] { [app.textFields["draft-name"], app.buttons["strip-12-28"]].map { $0.frame.minX.rounded() } }
        let before = lefts()
        for (way, shot) in [(UIDeviceOrientation.landscapeLeft, "横过来"), (.portrait, "转回来")] {
            XCUIDevice.shared.orientation = way
            expectDraft("16:00 到 17:00")
            XCTAssertTrue(wait { lefts() == before }, "左边应该在 \(before)，实际在 \(lefts())")
            snap(shot)
        }
        name("的事\n")
        expect("写到一半的事", "16:00 到 17:00")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '写到一半'")).count, 1)
        // The pages still turn one at a time.
        flick(dx: -200)
        expectPicked("strip-12-31")
        XCTAssertTrue(wait { app.buttons["strip-12-28"].frame.minX.rounded() == before[1] })
    }

    func test一句话新建() {
        open()
        tap("新建日程")
        see("一句话就行")
        write("看牙")
        see("没听到时间")
        XCTAssertFalse(app.buttons["添加"].isEnabled)
        write("明天下午 4 点 看牙")
        see("明天，12 月 31 日 周四，16:00 到 17:00")
        let (keys, field) = (app.keyboards.firstMatch, app.textFields["sentence"])
        XCTAssertLessThanOrEqual(field.frame.maxY, keys.frame.minY + 1, "输入框被键盘挡住")
        snap("听懂了")
        tap("添加")
        expectPicked("strip-12-31")
        expect("看牙", "12 月 31 日 周四，16:00 到 17:00")
        tap("撤销")
        XCTAssertTrue(block("看牙").waitForNonExistence(timeout: 5))
        // 看着别的日子，不写日期就是那天。
        tap("新建日程")
        see("不写日期就是 12 月 31 日 周四")
        write("下午 4 点 看牙")
        see("12 月 31 日 周四，16:00 到 17:00")
        tap("添加")
        expect("看牙", "12 月 31 日 周四，16:00 到 17:00")
    }

    func test很忙的一天_并排_跨午夜_收着的全天() {
        open("crowded")
        snap("很忙的今天")
        open("busy")
        tap("strip-12-31")
        expect("跨年晚饭", "19:00 到 次日 0:30")
        snap("并排")
        // 从昨晚跨过来的尾巴，也在今天的最上面；往下拖能拖过零点。
        tap("strip-1-1")
        expect("跨年晚饭", "次日 0:30")
        bring(block("跨年晚饭"))
        snap("昨晚的尾巴")
        // 滚到最底下，最后一件在按钮上面。
        tap("strip-12-30")
        for _ in 0..<4 { flick(dy: -260) }
        XCTAssertTrue(
            wait { app.buttons["slot-23:30"].frame.maxY <= app.buttons["新建日程"].frame.minY }, "最晚的半小时被按钮挡住")
        tapFree("23:30")
        expectDraft("23:30 到 0:00")
        snap("最晚的半小时")
        tap("不要了")
    }

    /// 只留截图和过零点：大字、没有日程、没有宋体。
    func test别的样子() {
        open("empty")
        expectTop("往后没有安排")
        snap("没有日程")
        open("busy", ["--without-song"])
        snap("没有宋体")
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        for sample in ["calm", "busy"] {
            open(sample, large)
            snap("大字-当天-\(sample)")
        }
        tapFree("20:00")
        expectDraft("20:00 到 21:00")
        name("大字")
        snap("大字-草稿")
        tap("不要了")
        for view in ["看一周", "看整月"] {
            tap(view)
            snap("大字-\(view)")
        }
    }

    func test过了零点_今天跟着换_正写着的不动() {
        open("calm", ["--sample-ticks"], at: "2026-12-30T23:59")
        expectPicked("strip-12-30")
        XCTAssertTrue(wait(75) { app.buttons["strip-12-31"].label.hasPrefix("今天") })
        expectPicked("strip-12-31")
        snap("过了零点")
        open("calm", ["--sample-ticks"], at: "2026-12-30T23:59")
        tapFree("20:30")
        name("睡前")
        XCTAssertTrue(wait(75) { app.buttons["strip-12-31"].label.hasPrefix("今天") })
        expectPicked("strip-12-30")
        expectDraft("20:30 到 21:30")
        name("\n")
        expect("睡前", "12 月 30 日 周三，20:30 到 21:30")
    }
}
