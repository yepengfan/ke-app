import XCTest

#if !targetEnvironment(simulator)
    #error("只能在模拟器里跑：这些测试会读写系统日历。")
#endif

/// 像用户一样走一遍。每个测试都从没问过权限的状态开始，每一步留一张截图。
@MainActor
final class WalkTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var step = 0

    override func setUp() async throws {
        continueAfterFailure = false
        app.terminate()
        app.resetAuthorizationStatus(for: .calendar)
    }

    func test允许后新建改时间删除撤销_系统日历里真的有() throws {
        let name = "刻的走查 \(Int.random(in: 1000...9999))"
        app.launch()
        snap("第一次打开")
        app.buttons["允许访问日历"].tap()
        answer(allow: true)
        XCTAssertTrue(app.buttons["新建日程"].waitForExistence(timeout: 10))
        snap("这一周")

        app.buttons["新建日程"].tap()
        let field = app.textFields["名字"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["保存"].isEnabled)
        field.tap()
        field.typeText(name)
        snap("填好名字")
        app.buttons["保存"].tap()
        XCTAssertTrue(row(name).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["已新建“\(name)”"].exists)
        snap("新建后")
        let before = row(name).label

        row(name).tap()
        app.switches["全天"].firstMatch.switches.firstMatch.tap()
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["已改时间“\(name)”"].waitForExistence(timeout: 5))
        XCTAssertTrue(row(name).label.contains("全天"))
        snap("改成全天后")

        app.buttons["撤销"].tap()
        XCTAssertTrue(app.staticTexts["已撤销：改时间“\(name)”"].waitForExistence(timeout: 5))
        XCTAssertEqual(row(name).label, before)

        row(name).tap()
        app.buttons["删除日程"].tap()
        XCTAssertTrue(app.staticTexts["已删除“\(name)”"].waitForExistence(timeout: 5))
        XCTAssertFalse(row(name).exists)
        snap("删除后")
        app.buttons["撤销"].tap()
        XCTAssertTrue(row(name).waitForExistence(timeout: 5))
        XCTAssertEqual(row(name).label, before)
        snap("撤销删除后")

        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        dismissWelcome(calendar)
        let found = calendar.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        snap("系统日历里")

        // 收拾干净：再撤销一次“新建”，系统日历里也应该没有了。
        app.activate()
        app.buttons["撤销"].tap()
        XCTAssertTrue(app.staticTexts["已撤销：新建“\(name)”"].waitForExistence(timeout: 5))
        calendar.activate()
        XCTAssertTrue(found.waitForNonExistence(timeout: 10))
        snap("系统日历里没有了")
    }

    func test重复日程只改一次和改以后() throws {
        let name = "每天走查 \(Int.random(in: 1000...9999))"
        app.launch()
        app.buttons["允许访问日历"].tap()
        answer(allow: true)
        // 换到下一周，七天都在后面。
        XCTAssertTrue(app.buttons["下一周"].waitForExistence(timeout: 10))
        app.buttons["下一周"].tap()
        app.buttons["新建日程"].tap()
        let field = app.textFields["名字"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '重复'")).firstMatch.tap()
        app.buttons["每天"].tap()
        app.buttons["保存"].tap()
        XCTAssertTrue(row(name).waitForExistence(timeout: 5))
        snap("每天重复")

        row(name).tap()
        app.buttons["删除日程"].tap()
        XCTAssertTrue(app.buttons["只删这一次"].waitForExistence(timeout: 5))
        snap("问删哪些")
        app.buttons["删这次及以后"].tap()
        XCTAssertTrue(app.staticTexts["已删除“\(name)”"].waitForExistence(timeout: 5))
        XCTAssertFalse(row(name).exists)
        app.buttons["撤销"].tap()
        XCTAssertTrue(row(name).waitForExistence(timeout: 5))
        snap("整组回来了")
        app.buttons["撤销"].tap()
        XCTAssertTrue(app.staticTexts["已撤销：新建“\(name)”"].waitForExistence(timeout: 5))
        XCTAssertFalse(row(name).exists)
    }

    func test拒绝权限_能看懂也能走下去() throws {
        app.launch()
        app.buttons["允许访问日历"].tap()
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
        XCTAssertTrue(app.staticTexts["只能添加，看不到日程"].waitForExistence(timeout: 10))
        snap("只写权限")
    }

    // MARK: -

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    /// 系统的询问。它刚出现时点了没有反应，所以点到它消失为止。
    private func answer(allow: Bool) {
        let titles = allow ? ["允许完全访问", "Allow Full Access"] : ["不允许", "Don’t Allow"]
        let button = springboard.buttons.matching(NSPredicate(format: "label IN %@", titles)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "没看到系统的询问")
        let gone = allow ? app.buttons["新建日程"] : app.staticTexts["没有日历权限"]
        for turn in 0..<4 {
            Thread.sleep(forTimeInterval: 1)
            if turn == 0 { snap("系统询问") }
            // 系统把询问放在别的进程里，元素有时找不到，就按它在屏幕上的位置点。
            if button.exists {
                button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: allow ? 0.32 : 0.68, dy: 0.73)).tap()
            }
            if gone.waitForExistence(timeout: 4) { return }
        }
        snap("询问没有消失")
        XCTFail("系统的询问点不掉")
    }

    /// 系统“日历”第一次打开的介绍页，和它自己的权限询问。
    private func dismissWelcome(_ calendar: XCUIApplication) {
        for title in ["继续", "Continue", "以后", "Not Now"] where calendar.buttons[title].waitForExistence(timeout: 2) {
            calendar.buttons[title].tap()
        }
        // 位置和通知，一个接一个地问。
        let refuse = springboard.buttons.matching(NSPredicate(format: "label IN {'不允许', 'Don’t Allow'}")).firstMatch
        while refuse.waitForExistence(timeout: 3) {
            refuse.tap()
            _ = refuse.waitForNonExistence(timeout: 2)
        }
    }

    private func snap(_ name: String) {
        step += 1
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = String(format: "%02d-%@", step, name)
        shot.lifetime = .keepAlways
        add(shot)
    }
}
