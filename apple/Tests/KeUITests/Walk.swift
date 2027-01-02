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

    func expectPicked(_ id: String, line: UInt = #line) {
        XCTAssertTrue(wait { app.buttons[id].exists && app.buttons[id].isSelected }, "\(id) 没有选中", line: line)
    }

    /// 最上面的那一行。
    func expectTop(_ text: String, line: UInt = #line) {
        XCTAssertTrue(
            wait { app.buttons["top"].exists && app.buttons["top"].label.hasPrefix(text) },
            "最上面应该是“\(text)”，实际是“\(app.buttons["top"].label)”", line: line)
    }

    /// 草稿是这个时间，键盘出来了，光标在名字里，草稿整个在日期条和键盘之间。
    func expectDraft(_ range: String, line: UInt = #line) {
        let (name, keys) = (app.textFields["draft-name"], app.keyboards.firstMatch)
        let time = app.descendants(matching: .any)["draft-time"].firstMatch
        XCTAssertTrue(
            wait { time.exists && time.label.hasPrefix(range) }, "草稿应该是 \(range)，实际是 \(time.exists ? time.label : "没有草稿")",
            line: line)
        XCTAssertTrue(
            wait { keys.exists && name.exists && name.frame.minY > high && name.frame.maxY < keys.frame.minY - 40 },
            "草稿被挡住：名字 \(name.frame)，键盘 \(keys.exists ? "\(keys.frame)" : "没有出来")，上边 \(high)", line: line)
        XCTAssertTrue(name.value(forKey: "hasKeyboardFocus") as? Bool ?? false, "光标不在名字里", line: line)
    }
    func expectNoDraft(line: UInt = #line) {
        XCTAssertTrue(wait { !app.textFields["draft-name"].exists && !app.keyboards.firstMatch.exists }, "草稿还在", line: line)
    }

    /// 时间轴露出来的一段，在日期条和底下的按钮之间。
    private var high: CGFloat {
        let more = app.buttons["more-all-day"]
        if more.exists { return more.frame.maxY }
        return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'strip-'")).firstMatch.frame.maxY
    }
    private var low: CGFloat {
        let (toast, bar, plus) = (app.staticTexts["toast"], app.buttons["不要了"], app.buttons["新建日程"])
        return toast.exists ? toast.frame.minY - 15 : bar.exists ? bar.frame.minY : plus.frame.minY
    }

    /// 这一页画了几件日程。
    var count: Int {
        app.buttons.matching(NSPredicate(format: "label CONTAINS ' 到 ' AND label CONTAINS '月' AND identifier == ''")).count
    }

    private var zero: XCUICoordinate { app.coordinate(withNormalizedOffset: .zero) }
    func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { zero.withOffset(CGVector(dx: x, dy: y)) }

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

    /// 大字、小屏时，要点的可能在底下的按钮后面。和人一样，先滚到看得见。above：要往上拖，上面得留出这么多。
    func bring(_ element: XCUIElement, above: CGFloat = 0, line: UInt = #line) {
        for _ in 0..<8 {
            guard element.waitForExistence(timeout: 5) else { return XCTFail("看不到 \(element)", line: line) }
            // 全天的不写几点，在时间轴外面，不跟着滚。
            if !element.label.contains(":") { return }
            let (top, bottom, frame) = (high + 10 + above, low - 10, element.frame)
            let isShown = frame.midY <= bottom - 15 && frame.midY >= top + 15 && (above == 0 || frame.minY >= top)
            if isShown { return }
            let by = min(150, max(-150, frame.midY - (top + bottom) / 2))
            let middle = (high + low) / 2
            at(app.frame.maxX - 6, middle + by / 2).press(
                forDuration: 0.02, thenDragTo: at(app.frame.maxX - 6, middle - by / 2), withVelocity: .slow,
                thenHoldForDuration: 0.3)
        }
        XCTFail("滚不到看得见的地方", line: line)
    }

    /// 点时间轴上的一处空白。
    func tapFree(_ clock: String, line: UInt = #line) {
        let slot = app.buttons["slot-\(clock)"]
        bring(slot, line: line)
        slot.tap()
    }

    /// 一小时在屏幕上有多高。
    var hour: CGFloat {
        let slots = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'slot-'"))
        return slots.firstMatch.frame.height * 2
    }

    /// 手指放在块上，按住 0.6 秒，再往上或往下拖几分钟。
    func drag(_ title: String, minutes: CGFloat, line: UInt = #line) {
        let by = minutes / 60 * hour
        bring(block(title), above: max(0, -by), line: line)
        let frame = block(title).frame
        press(at(frame.minX + frame.width * 0.4, min(frame.midY, low - 20)), dx: 0, dy: by)
    }
    /// 拿起来，拖到上面日期条的一天上。
    func drag(_ title: String, to day: String, line: UInt = #line) {
        bring(block(title), line: line)
        let (from, to) = (block(title).frame, app.buttons["strip-\(day)"].frame)
        press(at(from.midX, from.midY), dx: to.midX - from.midX, dy: to.midY - from.midY)
    }
    private func press(_ start: XCUICoordinate, dx: CGFloat, dy: CGFloat) {
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: .default,
            thenHoldForDuration: 0.2)
    }

    enum Part { case whole, top, bottom }
    /// 拖草稿：整块，或者上下边的一个。不用先按住。
    func pull(_ part: Part, minutes: CGFloat) {
        let name = app.textFields["draft-name"].frame
        // 草稿的上下边，从它写着的时间和旁边的空白算出来。
        let time = app.descendants(matching: .any)["draft-time"].firstMatch.label
        let clocks = time.split(separator: " ").compactMap { word -> Int? in
            let parts = word.split(separator: ":")
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1].prefix(2)) else { return nil }
            return hour * 60 + minute
        }
        guard clocks.count >= 2 else { return XCTFail("看不懂草稿的时间：\(time)") }
        let midnight = app.buttons["slot-0:00"].frame.minY
        let (start, end) = (midnight + CGFloat(clocks[0]) / 60 * hour, midnight + CGFloat(clocks[1]) / 60 * hour)
        let from =
            switch part {
            case .whole: (start + end) / 2
            case .top: start - 4
            case .bottom: end + 4
            }
        at(name.midX, from).press(
            forDuration: 0.05, thenDragTo: at(name.midX, from + minutes / 60 * hour), withVelocity: .default,
            thenHoldForDuration: 0.2)
    }

    /// 从露出来的一个空白处开始划。
    func flick(dx: CGFloat = 0, dy: CGFloat = 0, line: UInt = #line) {
        let free = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'slot-'")).allElementsBoundByIndex
            .map(\.frame).filter { $0.midY > high + 20 && $0.midY < low - 20 }.sorted { $0.minY < $1.minY }
        let middle = free.dropFirst(free.count / 2).first
        guard let from = dy < 0 ? free.last : dy > 0 ? free.first : middle else {
            return XCTFail("没有露出来的空白处", line: line)
        }
        at(from.midX - dx / 2, from.midY).press(
            forDuration: 0.02, thenDragTo: at(from.midX + dx / 2, from.midY + dy), withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// 在草稿的名字里写字。
    func name(_ text: String) { app.textFields["draft-name"].typeText(text) }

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

    /// 整块屏幕缩成一个点，看它是深是浅。
    var isScreenDark: Bool {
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
