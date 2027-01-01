import XCTest

/// 真的系统日历。每个测试都从没问过权限的状态开始，用完把自己加的都撤销掉。
final class SystemWalkTests: Walk {
    /// 名字里不带数字，免得被听成时间。
    private let title = "走查" + String((0..<4).map { _ in "甲乙丙丁戊己庚辛".randomElement() ?? "甲" })

    override func setUp() async throws {
        try await super.setUp()
        app.resetAuthorizationStatus(for: .calendar)
    }

    func test允许后新建改时间删除撤销_系统日历里真的有() throws {
        app.launch()
        snap("第一次打开")
        tap("允许访问日历")
        answer(allow: true)
        snap("这一周")

        write("明天上午 10 点 \(title)")
        snap("听懂了")
        tap("添加")
        XCTAssertTrue(block(title).waitForExistence(timeout: 8))
        see("已添加")
        snap("新建后")
        let before = block(title).label

        block(title).tap()
        tap("编辑")
        XCTAssertTrue(app.switches["全天"].firstMatch.waitForExistence(timeout: 5))
        snap("编辑页")
        app.switches["全天"].firstMatch.switches.firstMatch.tap()
        tap("保存")
        XCTAssertTrue(wait { block(title).exists && block(title).label.contains("全天") })
        snap("改成全天后")
        tap("撤销")
        XCTAssertTrue(wait { block(title).exists && block(title).label == before })

        block(title).tap()
        tap("删除")
        see("已删除")
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        tap("撤销")
        XCTAssertTrue(wait { block(title).exists && block(title).label == before })
        snap("撤销删除后")

        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        dismissWelcome(calendar)
        let found = calendar.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        // 系统日历第一次打开时停在今天，这件在明天。
        if !found.waitForExistence(timeout: 4) { calendar.swipeLeft() }
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        snap("系统日历里")

        // 收拾干净：摇一摇，再撤销一次“添加”，系统日历里也应该没有了。
        app.activate()
        XCTAssertTrue(block(title).waitForExistence(timeout: 5))
        undoByShaking()
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        calendar.activate()
        XCTAssertTrue(found.waitForNonExistence(timeout: 10))
    }

    func test重复日程只改一次和改以后() throws {
        app.launch()
        tap("允许访问日历")
        answer(allow: true)
        write("下周一上午 9 点 \(title)")
        tap("添加")
        XCTAssertTrue(block(title).waitForExistence(timeout: 8))

        block(title).tap()
        tap("编辑")
        let rule = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '重复'")).firstMatch
        XCTAssertTrue(rule.waitForExistence(timeout: 5))
        rule.tap()
        tap("每天")
        tap("保存")
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + "，"))
        XCTAssertTrue(wait { all.count == 7 }, "应该有七件，实际 \(all.count)")
        snap("每天重复")

        // 拖一次，只改这一次。
        drag(title, by: 28)
        XCTAssertTrue(app.buttons["只改这一次"].waitForExistence(timeout: 5))
        snap("问改哪些")
        tap("只改这一次")
        expect(title, "10:")
        XCTAssertEqual(all.matching(NSPredicate(format: "label CONTAINS '，9:00 到'")).count, 6)
        tap("撤销")
        XCTAssertTrue(
            wait { all.matching(NSPredicate(format: "label CONTAINS '，9:00 到'")).count == 7 })

        block(title).tap()
        tap("删除")
        XCTAssertTrue(app.buttons["只删这一次"].waitForExistence(timeout: 5))
        snap("问删哪些")
        tap("删这次及以后")
        XCTAssertTrue(wait { all.count == 0 })
        tap("撤销")
        XCTAssertTrue(wait { all.count == 7 })
        snap("整组回来了")
        // 收拾：撤销“重复”，再撤销“添加”。
        undoByShaking()
        XCTAssertTrue(wait { all.count == 1 })
        undoByShaking()
        XCTAssertTrue(wait { all.count == 0 })
    }

    func test拒绝权限_能看懂也能走下去() throws {
        app.launch()
        tap("允许访问日历")
        answer(allow: false)
        XCTAssertTrue(app.staticTexts["没有日历权限"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["新建日程"].exists)
        snap("拒绝后")
        app.buttons["打开系统设置"].tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10))

        // 改成“仅添加日程”，再回来看一眼。
        let calendars = settings.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '日历' OR label BEGINSWITH 'Calendars'")).firstMatch
        // 模拟器里的“设置”有时只停在首页，没有转到“刻”那一页，就自己走进去。
        if !calendars.waitForExistence(timeout: 5) {
            let apps = settings.buttons.matching(NSPredicate(format: "label == 'App' OR label == 'Apps'")).firstMatch
            for _ in 0..<6 where !(apps.exists && apps.isHittable) { settings.swipeUp() }
            apps.tap()
            let own = settings.buttons["刻"].firstMatch
            XCTAssertTrue(own.waitForExistence(timeout: 10))
            for _ in 0..<10 where !own.isHittable { settings.swipeUp() }
            own.tap()
            XCTAssertTrue(settings.navigationBars["刻"].waitForExistence(timeout: 10))
        }
        XCTAssertTrue(calendars.waitForExistence(timeout: 10))
        snap("“刻”的设置")
        calendars.tap()
        let addOnly = settings.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH '仅添加' OR label BEGINSWITH 'Add'")).firstMatch
        XCTAssertTrue(addOnly.waitForExistence(timeout: 5))
        addOnly.tap()
        snap("改成仅添加")
        app.activate()
        see("只能添加，看不到日程")
        snap("只写权限")
    }

}
