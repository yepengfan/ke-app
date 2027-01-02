import XCTest

/// 真的系统日历。每个测试都从没问过权限的状态开始，用完把自己加的都撤销掉。
final class SystemWalkTests: Walk {
    /// 名字里不带数字，免得被听成时间。
    private let title = "走查" + String((0..<4).map { _ in "甲乙丙丁戊己庚辛".randomElement() ?? "甲" })

    override func setUp() async throws {
        try await super.setUp()
        app.resetAuthorizationStatus(for: .calendar)
    }

    private let calendar = Calendar(identifier: .gregorian)
    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: .now) ?? .now }
    private func id(_ prefix: String, _ date: Date) -> String {
        "\(prefix)-\(calendar.component(.month, from: date))-\(calendar.component(.day, from: date))"
    }
    /// 下周一。
    private var monday: Date { day((8 - calendar.component(.weekday, from: .now)) % 7 + 1) }

    private func allow() {
        app.launch()
        tap("允许访问日历")
        answer(allow: true)
    }

    private func toggleAllDay() {
        let toggle = app.switches["全天"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.tap()
    }

    func test看今天_点空白新建_挪动_改长短_撤销_系统日历里真的有() throws {
        app.launch()
        snap("第一次打开")
        tap("允许访问日历")
        answer(allow: true)
        // 没有记录时停在当天。
        expectPicked(id("strip", .now))
        snap("今天")
        flick(dx: -240)
        expectPicked(id("strip", day(1)))

        tapFree("10:00")
        expectDraft("10:00 到 11:00")
        name(title)
        pull(.whole, minutes: 60)
        expectDraft("11:00 到 12:00")
        pull(.bottom, minutes: 30)
        expectDraft("11:00 到 12:30")
        snap("草稿")
        name("\n")
        expect(title, "11:00 到 12:30")
        see("已添加")
        snap("新建后")
        drag(title, minutes: -60)
        expect(title, "10:00 到 11:30")
        let before = block(title).label

        block(title).tap()
        tap("编辑")
        snap("编辑页")
        toggleAllDay()
        tap("完成")
        expect(title, "全天")
        snap("改成全天后")
        tap("撤销")
        XCTAssertTrue(wait { block(title).exists && block(title).label == before })

        block(title).tap()
        tap("删除")
        see("可能补不回来")
        snap("删除前说清楚")
        app.alerts.buttons["删除"].tap()
        see("已删除")
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        tap("撤销")
        XCTAssertTrue(wait { block(title).exists && block(title).label == before })

        let other = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        other.launch()
        dismissWelcome(other)
        let found = other.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        // 系统日历第一次打开时停在今天，这件在明天。
        if !found.waitForExistence(timeout: 4) { other.swipeLeft() }
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        snap("系统日历里")

        // 收拾干净：先撤销拖动，再撤销添加，系统日历里也应该没有了。
        app.activate()
        XCTAssertTrue(block(title).waitForExistence(timeout: 5))
        undoByShaking()
        expect(title, "11:00 到 12:30")
        undoByShaking()
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        other.activate()
        XCTAssertTrue(found.waitForNonExistence(timeout: 10))
    }

    func test换视图停在同一天_重开停在上次的视图_写了一半的名字还在() throws {
        allow()
        flick(dx: -240)
        expectPicked(id("strip", day(1)))
        tap("看一周")
        expectPicked(id("week", day(1)))
        tap("看整月")
        expectPicked(id("day", day(1)))
        // 刚点完就被关掉，也记得。
        app.terminate()
        app.launch()
        expectPicked(id("day", .now))
        snap("重开还在月")
        tap(id("day", .now))
        expectPicked(id("strip", .now))

        flick(dx: -240)
        tapFree("15:00")
        name(title)
        Thread.sleep(forTimeInterval: 0.5)
        app.terminate()
        app.launch()
        expectPicked(id("strip", day(1)))
        expectDraft("15:00 到 16:00")
        XCTAssertEqual(app.textFields["draft-name"].value as? String, title)
        snap("重开后草稿还在")
        name("\n")
        expect(title, "15:00 到 16:00")
        tap("撤销")
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        expectPicked(id("strip", .now))
        expectNoDraft()
    }

    func test草稿开着_系统日历里删了一件_写着的不丢() throws {
        allow()
        flick(dx: -240)
        tapFree("10:00")
        name(title + "\n")
        expect(title, "10:00 到 11:00")
        tapFree("15:00")
        name("写到一半")
        // Somebody deletes the first one in the system calendar.
        let other = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        other.launch()
        dismissWelcome(other)
        let found = other.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        if !found.waitForExistence(timeout: 4) { other.swipeLeft() }
        XCTAssertTrue(found.waitForExistence(timeout: 10))
        found.tap()
        let delete = other.buttons.matching(NSPredicate(format: "label IN {'删除日程', 'Delete Event'}"))
        XCTAssertTrue(delete.firstMatch.waitForExistence(timeout: 5))
        delete.firstMatch.tap()
        // It asks once more, with a second button of the same name.
        Thread.sleep(forTimeInterval: 1)
        delete.allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(found.waitForNonExistence(timeout: 5))
        app.activate()
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 10))
        expectDraft("15:00 到 16:00")
        XCTAssertEqual(app.textFields["draft-name"].value as? String, "写到一半")
        snap("别处删了一件")
        name("\n")
        expect("写到一半", "15:00 到 16:00")
        tap("撤销")
        XCTAssertTrue(block("写到一半").waitForNonExistence(timeout: 5))
    }

    func test重复日程只改一次和改以后() throws {
        allow()
        let (first, second) = (id("strip", monday), id("strip", calendar.date(byAdding: .day, value: 1, to: monday) ?? monday))
        app.buttons[id("strip", .now)].swipeLeft()
        tap(first)
        expectPicked(first)
        tapFree("9:00")
        name(title + "\n")
        expect(title, "9:00 到 10:00")
        block(title).tap()
        tap("编辑")
        let rule = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '重复'")).firstMatch
        XCTAssertTrue(rule.waitForExistence(timeout: 5))
        rule.tap()
        tap("每天")
        tap("完成")
        expect(title, "9:00 到 10:00")
        /// 这一周里有几天有它，按几点开始。
        func days(at clock: String = "9:00") -> Int {
            tap("看一周")
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'week-'"))
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.5)
            let count = rows.matching(NSPredicate(format: "value CONTAINS %@", "\(clock) \(title)")).count
            if clock == "9:00" { snap("这周有\(count)天") }
            tap("看一天")
            expectPicked(first)
            return count
        }
        XCTAssertEqual(days(), 7)

        block(title).tap()
        tap("删除")
        XCTAssertTrue(app.buttons["只删这一次"].waitForExistence(timeout: 5))
        see("可能补不回来")
        snap("问删哪些")
        tap("删这次及以后")
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        tap("撤销")
        expect(title, "9:00 到 10:00")
        XCTAssertEqual(days(), 7)

        // 拖一次，只改这一次。
        drag(title, minutes: 60)
        XCTAssertTrue(app.buttons["只改这一次"].waitForExistence(timeout: 5))
        snap("问改哪些")
        tap("只改这一次")
        expect(title, "10:00 到 11:00")
        XCTAssertEqual(days(), 6)

        // 从单独改过的这一次开始，不让一起改，说从哪天起可以。
        drag(title, minutes: 60)
        tap("改这次及以后")
        see("一起改会让它变成两件")
        snap("不让一起改")
        app.alerts.buttons["好"].tap()
        expect(title, "10:00 到 11:00")

        // 从后面一次开始：先说清楚不能撤销，取消就什么都没变，之前的还能撤销。
        tap(second)
        expect(title, "9:00 到 10:00")
        block(title).tap()
        tap("编辑")
        toggleAllDay()
        tap("完成")
        tap("改这次及以后")
        see("之前的改动也不能再撤销")
        snap("改完不能撤销")
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap("取消")
        XCTAssertTrue(app.switches["全天"].firstMatch.waitForNonExistence(timeout: 5))
        expect(title, "9:00 到 10:00")
        tap(first)
        expect(title, "10:00 到 11:00")
        undoByShaking()
        expect(title, "9:00 到 10:00")

        // 再往回是“设成每天重复”。后来单独改过，整组恢复不了：说清楚，日历一点不变。
        let undo = app.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH '撤销'")).firstMatch
        for _ in 0..<3 where !undo.exists {
            shake()
            _ = undo.waitForExistence(timeout: 2)
        }
        undo.tap()
        see("这一步撤销不了")
        snap("这一步撤销不了")
        app.alerts.buttons["好"].tap()
        XCTAssertEqual(days(), 7)

        // 收拾：整组删掉，这时只能选不能撤销。
        block(title).tap()
        tap("删除")
        tap("删这次及以后")
        see("删除后不能撤销")
        snap("删完不能撤销")
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(block(title).waitForNonExistence(timeout: 5))
        XCTAssertEqual(days(), 0)
        XCTAssertFalse(app.buttons["撤销"].exists)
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
