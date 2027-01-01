import XCTest

#if !targetEnvironment(simulator)
    #error("只能在模拟器里跑：这些测试会读写系统日历。")
#endif

/// 走查共用的手和眼。
@MainActor
class Walk: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var step = 0

    override func setUp() async throws {
        continueAfterFailure = false
        app.terminate()
    }

    // MARK: 看

    /// 名字正好是它的那一块。名字后面紧跟着时间。
    func block(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + "，")).firstMatch
    }

    func wait(_ seconds: Double = 8, until done: () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while !done() {
            if Date.now > end { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }

    func see(_ text: String, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 8), "没看到“\(text)”", line: line)
    }

    func gone(_ text: String, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(match.waitForNonExistence(timeout: 10), "“\(text)”还在", line: line)
    }

    func expect(_ title: String, _ when: String, line: UInt = #line) {
        let isRight = wait { block(title).exists && block(title).label.contains(when) }
        XCTAssertTrue(isRight, "“\(title)”应该是 \(when)，实际是 \(block(title).exists ? block(title).label : "看不到")", line: line)
    }

    func expectOpen(_ day: Int, line: UInt = #line) {
        XCTAssertTrue(wait { app.buttons["day-\(day)"].isSelected }, "第 \(day + 1) 天没有打开", line: line)
    }

    // MARK: 做

    func tap(_ name: String, line: UInt = #line) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), "没有“\(name)”", line: line)
        button.tap()
    }

    /// 一句话新建，写好但还不添加。
    func write(_ sentence: String) {
        if !app.textFields["sentence"].exists { tap("新建日程") }
        let field = app.textFields["sentence"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(sentence)
    }

    /// 手指放在块的正中，按住 0.6 秒，再拖过去。
    func drag(_ title: String, dx: CGFloat = 0, by dy: CGFloat, hold: Double = 0.2) {
        let start = block(title).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .default,
            thenHoldForDuration: hold)
    }

    /// 从一块到某一天的正中有多远。
    func distance(from title: String, to day: Int) -> CGFloat { app.buttons["day-\(day)"].frame.midY - block(title).frame.midY }

    func shake() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("com.apple.UIKit.SimulatorShake" as CFString), nil,
            nil, true)
    }

    /// 摇一摇，系统问要不要撤销，点“撤销”。
    func undoByShaking() {
        let alert = app.alerts.firstMatch
        for _ in 0..<3 where !alert.exists {
            shake()
            _ = alert.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(alert.exists, "摇一摇没有反应")
        alert.buttons.matching(NSPredicate(format: "label BEGINSWITH '撤销'")).firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        // 系统第一次会介绍“三指连按两下”，关掉它。
        let intro = app.buttons.matching(NSPredicate(format: "label IN {'OK', '好'}")).firstMatch
        if intro.waitForExistence(timeout: 1.5) { intro.tap() }
    }

    func closeSheet() {
        let grip = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        grip.tap()
        XCTAssertTrue(app.staticTexts["改到"].firstMatch.waitForNonExistence(timeout: 5), "细节没有关掉")
    }

    // MARK: 系统的窗口

    /// 系统的询问。它刚出现时点了没有反应，所以点到它消失为止。
    func answer(allow: Bool) {
        let titles = allow ? ["允许完全访问", "Allow Full Access"] : ["不允许", "Don’t Allow", "Don't Allow"]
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
    func dismissWelcome(_ calendar: XCUIApplication) {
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

    /// 换深色、浅色。几台模拟器同时跑时，设一次有时没有反应，所以看着屏幕真的变了才算。
    func setDark(_ isDark: Bool) {
        for _ in 0..<5 where isScreenDark != isDark {
            XCUIDevice.shared.appearance = isDark ? .light : .dark
            XCUIDevice.shared.appearance = isDark ? .dark : .light
            _ = wait(3) { isScreenDark == isDark }
        }
        XCTAssertEqual(isScreenDark, isDark, "没有换成\(isDark ? "深" : "浅")色")
    }

    /// 整块屏幕缩成一个点，看它是深是浅。
    private var isScreenDark: Bool {
        var gray: UInt8 = 0
        let image = XCUIScreen.main.screenshot().image.cgImage
        CGContext(
            data: &gray, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ).map { context in image.map { context.draw($0, in: CGRect(x: 0, y: 0, width: 1, height: 1)) } }
        return gray < 110
    }

    func snap(_ name: String) {
        // 等动画停稳再拍，不然会拍到淡出到一半的旧画面。
        Thread.sleep(forTimeInterval: 0.6)
        step += 1
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = String(format: "%02d-%@", step, name)
        shot.lifetime = .keepAlways
        add(shot)
    }
}
