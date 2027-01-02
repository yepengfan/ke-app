// Uses the Mac development app like a person does: real mouse, trackpad and key events, sample data only.
// Run it with scripts/check-mac.sh. It takes the front of the screen for a few minutes.
//
// It stops when somebody else is at the Mac, when another app comes to the front, or when a system dialog needs an
// answer. However it ends, it lets go of every key and button and quits the app it opened.
import AppKit
import ApplicationServices

// MARK: what went wrong

struct Stop: Error { let why: String }
struct Miss: Error { let what: String }

var misses: [String] = []
var passed = 0

// MARK: the app, and the way out

let arguments = CommandLine.arguments
let bundle = URL(fileURLWithPath: arguments[1])
let shots = URL(fileURLWithPath: arguments[2])
let chosen = Set(arguments.dropFirst(3))
let identifier = "com.yepengfan.ke.dev"
let before = NSWorkspace.shared.frontmostApplication
var app: NSRunningApplication?
var isDown = false
/// Where the pointer was put last. Anywhere else, and somebody is using the mouse.
var pointer: CGPoint?
let source = CGEventSource(stateID: .hidSystemState)
let keys: [CGKeyCode] = [53, 36, 124, 123, 125, 126, 6, 14, 17, 18, 19, 20, 45, 40, 0]
let modifiers: [CGKeyCode] = [55, 56, 58, 59, 54, 60, 61, 62]

func letGo() {
    if isDown, let pointer {
        CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: pointer, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        isDown = false
    }
    for key in keys + modifiers where CGEventSource.keyState(.hidSystemState, key: key) {
        CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)?.post(tap: .cghidEventTap)
    }
}

func quit() {
    guard let running = app else { return }
    running.terminate()
    for _ in 0..<40 where !running.isTerminated { usleep(50_000) }
    if !running.isTerminated { running.forceTerminate() }
    for _ in 0..<40 where !running.isTerminated { usleep(50_000) }
    app = nil
}

func finish(_ code: Int32) -> Never {
    letGo()
    quit()
    usleep(200_000)
    let held = (keys + modifiers).filter { CGEventSource.keyState(.hidSystemState, key: $0) }
    let button = CGEventSource.buttonState(.hidSystemState, button: .left)
    print(held.isEmpty && !button ? "没有键还按着" : "还按着：\(held) \(button)")
    if let before, before.processIdentifier != getpid() { before.activate() }
    exit(code)
}
let signals = [SIGINT, SIGTERM, SIGHUP].map { name in
    signal(name, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: name, queue: .global())
    source.setEventHandler { finish(130) }
    source.resume()
    return source
}

func run(_ path: String, _ words: [String]) -> String {
    let process = Process()
    let pipe = Pipe()
    (process.executableURL, process.arguments, process.standardOutput) = (URL(fileURLWithPath: path), words, pipe)
    guard (try? process.run()) != nil else { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

var lastLook = Date.distantPast
/// Before every event: still alone, and the event goes to this app.
func guardAlone() throws {
    if Date().timeIntervalSince(lastLook) > 5 {
        lastLook = Date()
        if run("/usr/bin/pmset", ["-g", "assertions"]).lowercased().contains("remote user is connected") {
            throw Stop(why: "有人远程连进来了")
        }
    }
    guard let app, !app.isTerminated else { throw Stop(why: "app 不在了") }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
        throw Stop(why: "最前面换成了 \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "别的")")
    }
    if let pointer, let now = CGEvent(source: nil)?.location, hypot(now.x - pointer.x, now.y - pointer.y) > 3 {
        throw Stop(why: "指针被动过：\(now)，应该在 \(pointer)")
    }
}

func pause(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

// MARK: seeing

struct Node {
    let element: AXUIElement
    let id: String, text: String, value: String, role: String
    let frame: CGRect
    var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
}

func read(_ element: AXUIElement) -> (Node, [AXUIElement]) {
    let names = [
        "AXIdentifier", kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute, kAXRoleAttribute, "AXFrame",
        kAXChildrenAttribute,
    ]
    var list: CFArray?
    AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(), &list)
    let all = list as? [AnyObject] ?? []
    func text(_ index: Int) -> String { all.indices.contains(index) ? all[index] as? String ?? "" : "" }
    var frame = CGRect.zero
    if all.indices.contains(5), CFGetTypeID(all[5]) == AXValueGetTypeID() {
        // swift-format-ignore: NeverForceUnwrap
        AXValueGetValue(all[5] as! AXValue, .cgRect, &frame)
    }
    let name = [text(1), text(2)].filter { !$0.isEmpty }.joined(separator: " ")
    let node = Node(element: element, id: text(0), text: name, value: text(3), role: text(4), frame: frame)
    return (node, all.indices.contains(6) ? all[6] as? [AXUIElement] ?? [] : [])
}

func tree() -> [Node] {
    guard let app else { return [] }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    var (out, next): ([Node], [AXUIElement]) = ([], read(root).1)
    while let element = next.popLast() {
        let (node, children) = read(element)
        if node.role == kAXMenuBarRole { continue }
        out.append(node)
        next += children
    }
    return out
}

func window() -> (AXUIElement, CGRect)? {
    guard let app else { return nil }
    var found: AnyObject?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &found)
    return (found as? [AXUIElement] ?? []).map { ($0, read($0).0.frame) }.max { $0.1.width < $1.1.width }
}

@discardableResult
func until<Value>(_ what: String, _ seconds: Double = 4, _ look: () -> Value?) throws -> Value {
    let end = Date().addingTimeInterval(seconds)
    while true {
        if let value = look() { return value }
        if Date() > end { throw Miss(what: what) }
        pause(0.08)
    }
}
func isMatch(_ node: Node, _ name: String) -> Bool {
    name.hasPrefix("#") ? node.id == name.dropFirst() : node.text.hasPrefix(name)
}
/// "#id", or how the label starts.
@discardableResult
func see(_ name: String, _ seconds: Double = 4) throws -> Node {
    try until("没有看到“\(name)”", seconds) {
        let all = tree().filter { isMatch($0, name) && !$0.frame.isEmpty }
        // A group can have the name of the button in it.
        return all.first { $0.role == kAXButtonRole } ?? all.first
    }
}
func gone(_ name: String) throws { try until("“\(name)”还在") { tree().contains { isMatch($0, name) } ? nil : true } }
/// Somewhere in any words on the page.
func say(_ words: String) throws {
    try until("没有写“\(words)”") { tree().contains { $0.text.contains(words) || $0.value.contains(words) } ? true : nil }
}
func check(_ what: String, _ test: () -> Bool) throws { try until(what) { test() ? true : nil } }
func picture(_ name: String) {
    pause(0.35)
    guard let frame = window()?.1 else { return }
    let area = "\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width)),\(Int(frame.height))"
    _ = run("/usr/sbin/screencapture", ["-x", "-R\(area)", shots.appendingPathComponent("\(name).png").path])
}

// MARK: doing

func mouse(_ type: CGEventType, _ at: CGPoint, clicks: Int = 1) throws {
    try guardAlone()
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)
    event?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
    event?.flags = []
    event?.post(tap: .cghidEventTap)
    (pointer, isDown) = (at, type == .leftMouseDown || type == .leftMouseDragged)
    pause(0.02)
}
func click(_ at: CGPoint, times: Int = 1) throws {
    try mouse(.mouseMoved, at)
    pause(0.05)
    for count in 1...times {
        try mouse(.leftMouseDown, at, clicks: count)
        pause(0.03)
        try mouse(.leftMouseUp, at, clicks: count)
        pause(0.07)
    }
    pause(0.15)
}
func click(_ name: String, times: Int = 1) throws { try click(spot(see(name)), times: times) }
/// Names stand on the left: clicking there cannot hit something that lies over the middle.
func spot(_ node: Node) -> CGPoint {
    node.frame.width > 150 ? CGPoint(x: node.frame.minX + 110, y: node.center.y) : node.center
}
func drag(_ from: CGPoint, _ by: CGSize, whileHeld: () throws -> Void = {}) throws {
    try mouse(.mouseMoved, from)
    pause(0.08)
    try mouse(.leftMouseDown, from)
    pause(0.08)
    for step in 1...12 {
        let part = CGFloat(step) / 12
        try mouse(.leftMouseDragged, CGPoint(x: from.x + by.width * part, y: from.y + by.height * part))
    }
    pause(0.15)
    try whileHeld()
    try mouse(.leftMouseUp, CGPoint(x: from.x + by.width, y: from.y + by.height))
    pause(0.25)
}
/// One gesture with two fingers, then the page coasting for a moment.
func swipe(_ x: Int32, _ y: Int32, times: Int = 6) throws {
    guard let frame = window()?.1 else { return }
    try mouse(.mouseMoved, CGPoint(x: frame.midX, y: frame.midY + 60))
    func send(_ phase: Int64, _ momentum: Int64, _ x: Int32, _ y: Int32) throws {
        try guardAlone()
        let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)
        event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event?.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        event?.post(tap: .cghidEventTap)
        pause(0.016)
    }
    try send(1, 0, x / 4, y / 4)
    for _ in 0..<times { try send(2, 0, x, y) }
    try send(4, 0, 0, 0)
    try send(0, 1, x / 2, y / 2)
    for _ in 0..<3 { try send(0, 2, x / 3, y / 3) }
    try send(0, 3, 0, 0)
    pause(0.5)
}
func press(_ key: CGKeyCode, _ flags: CGEventFlags = []) throws {
    try guardAlone()
    for isPressed in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isPressed)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        // As long as a finger stays on a key.
        pause(isPressed ? 0.08 : 0.03)
    }
    pause(0.2)
}
/// Only letters and digits without an input method: what is typed is what arrives.
func type(_ text: String) throws {
    for letter in text {
        try guardAlone()
        for isPressed in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isPressed)
            event?.flags = []
            let units = Array(String(letter).utf16)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
        }
        pause(0.025)
    }
    pause(0.15)
}
enum Key {
    static let esc: CGKeyCode = 53, enter: CGKeyCode = 36, left: CGKeyCode = 123, right: CGKeyCode = 124
    static let down: CGKeyCode = 125, z: CGKeyCode = 6, e: CGKeyCode = 14, t: CGKeyCode = 17
    static let one: CGKeyCode = 18, two: CGKeyCode = 19, three: CGKeyCode = 20, n: CGKeyCode = 45
}

// MARK: Ke

func open(
    _ sample: String, _ view: String, size: CGSize = CGSize(width: 1440, height: 900), look: String = "Light",
    _ more: [String] = []
)
    throws
{
    letGo()
    quit()
    pointer = nil
    let options = NSWorkspace.OpenConfiguration()
    options.createsNewApplicationInstance = true
    options.arguments =
        [
            "--sample-data", "--sample-week=\(sample)", "--sample-now=2026-12-30T10:20", "--sample-view=\(view)",
            "--sample-look=\(look.lowercased())", "-ApplePersistenceIgnoreState", "YES",
        ] + more
    var failure: Error?
    var isOpen = false
    NSWorkspace.shared.openApplication(at: bundle, configuration: options) { new, error in
        DispatchQueue.main.async { (app, failure, isOpen) = (new, error, true) }
    }
    for _ in 0..<100 where !isOpen { pause(0.1) }
    guard app != nil else { throw Stop(why: "打不开 app：\(failure?.localizedDescription ?? "")") }
    guard let main = try? until("没有窗口", 15, { window() }) else { throw Stop(why: "没有窗口") }
    let room = NSScreen.screens.first?.frame.height ?? 0
    // Away from the top when there is room, so that what opens there is in the pictures.
    var (origin, size) = (CGPoint(x: 0, y: max(30, min(130, room - size.height - 10))), size)
    if let value = AXValueCreate(.cgPoint, &origin) {
        AXUIElementSetAttributeValue(main.0, kAXPositionAttribute as CFString, value)
    }
    if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(main.0, kAXSizeAttribute as CFString, value) }
    app?.activate()
    _ = try? until("到不了最前面", 5) {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier ? true : nil
    }
    try guardAlone()
    guard tree().contains(where: { $0.text.contains("虚构") || $0.value.contains("虚构") }) else {
        throw Stop(why: "不是虚构数据，不碰它")
    }
    pause(0.6)
}

/// A free half hour: "13:00" in the day, "周四 13:00" in the week.
func slot(_ clock: String) throws -> CGPoint {
    let node = try see("\(clock)，空着")
    return CGPoint(x: node.frame.minX + min(300, node.frame.width / 2), y: node.center.y)
}
func draft(_ range: String) throws {
    try until("草稿应该是 \(range)，现在是 \(tree().first { $0.id == "draft" }?.text ?? "没有")") {
        tree().contains { $0.id == "draft" && $0.text == "新日程，\(range)" } ? true : nil
    }
}
func noDraft() throws { try gone("#draft-name") }
/// The cursor is in the name without another click.
func writing() throws {
    try check("光标不在名字里") {
        guard let app else { return false }
        var focus: AnyObject?
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focus)
        guard let focus else { return false }
        // swift-format-ignore: NeverForceUnwrap
        return read(focus as! AXUIElement).0.id == "draft-name"
    }
}
/// An event, and from when to when it is.
@discardableResult
func event(_ name: String, _ when: String) throws -> Node {
    try until("“\(name)”应该在 \(when)，现在是 \(tree().first { $0.text.hasPrefix("\(name)，") }?.text ?? "没有")") {
        tree().first { $0.text.hasPrefix("\(name)，") && $0.text.contains(when) }
    }
}
func undo() throws {
    try press(Key.z, .maskCommand)
    try say("已撤销")
}
/// One hour in points, from two hours that are free all day long in the sample.
func hour() throws -> CGFloat { try slot("21:00").y - slot("20:00").y }

func part(_ name: String, _ steps: () throws -> Void) throws {
    guard chosen.isEmpty || chosen.contains(where: name.contains) else { return }
    do {
        let start = Date()
        try steps()
        passed += 1
        print("通过  \(name)  \(Int(Date().timeIntervalSince(start))) 秒")
    } catch let miss as Miss {
        letGo()
        misses.append("\(name)：\(miss.what)")
        print("失败  \(name)：\(miss.what)")
        picture("fail-\(misses.count)-\(name)")
    }
}

// MARK: the walk

func walk() throws {
    try part("当天-新建") {
        try open("calm", "day")
        try see("40 分钟后")
        picture("day")
        try click(slot("13:00"))
        try noDraft()
        try click(slot("13:00"), times: 2)
        try draft("13:00 到 14:00")
        try writing()
        picture("day-draft")
        try type("Package")
        picture("day-named")
        try press(Key.enter)
        try event("Package", "13:00 到 14:00")
        try say("已添加")
        picture("day-saved")
        try undo()
        try gone("Package，")
        // Half an hour is free: that is what it gets. Without a name nothing stays.
        try click(slot("13:30"), times: 2)
        try draft("13:30 到 14:00")
        try click(slot("16:00"))
        try noDraft()
        // With a name, a click elsewhere keeps it and makes nothing new.
        try click(slot("16:00"), times: 2)
        try writing()
        try type("Groceries")
        try click(slot("17:30"))
        try noDraft()
        try event("Groceries", "16:00 到 17:00")
        try undo()
    }
    try part("当天-拖出一段") {
        try open("calm", "day")
        let (high, start) = (try hour(), try slot("16:00"))
        try drag(CGPoint(x: start.x, y: start.y - high / 4 + 2), CGSize(width: 0, height: high * 1.5)) { picture("day-drawing") }
        try draft("16:00 到 17:30")
        try writing()
        // Its ends and its middle.
        let box = try see("#draft").frame
        try drag(CGPoint(x: box.minX + 400, y: box.maxY - 3), CGSize(width: 0, height: high / 2))
        try draft("16:00 到 18:00")
        try drag(CGPoint(x: box.minX + 400, y: box.minY + 3), CGSize(width: 0, height: high / 2))
        try draft("16:30 到 18:00")
        try drag(CGPoint(x: box.minX + 400, y: box.midY + high / 4), CGSize(width: 0, height: -high * 0.5))
        try draft("16:00 到 17:30")
        try writing()
        try type("Reading")
        picture("day-drawn")
        try press(Key.esc)
        try noDraft()
        try gone("Reading，")
        // Upwards works too.
        let low = try slot("17:30")
        try drag(CGPoint(x: low.x, y: low.y + high / 4 - 2), CGSize(width: 0, height: -high * 2))
        try draft("16:00 到 18:00")
        try press(Key.esc)
        // esc while it is still being drawn.
        try drag(CGPoint(x: start.x, y: start.y - high / 4 + 2), CGSize(width: 0, height: high)) {
            try see("#draft")
            try press(Key.esc)
            try gone("#draft")
        }
        try gone("#draft")
    }
    try part("当天-改已有的") {
        try open("calm", "day")
        let (high, name) = (try hour(), "准备评审材料")
        try click("\(name)，")
        try see("编辑")
        picture("day-detail")
        try click("\(name)，")
        try gone("编辑")
        try drag(spot(event(name, "14:00 到 15:30")), CGSize(width: 0, height: high)) { picture("day-moving") }
        var box = try event(name, "15:00 到 16:30").frame
        try say("改到 15:00")
        try drag(CGPoint(x: box.minX + 300, y: box.maxY - 2), CGSize(width: 0, height: high / 2))
        box = try event(name, "15:00 到 17:00").frame
        try undo()
        try event(name, "15:00 到 16:30")
        try press(Key.z, [.maskCommand, .maskShift])
        try event(name, "15:00 到 17:00")
        try undo()
        try undo()
        try event(name, "14:00 到 15:30")
        // esc lets go of it, and the button coming up afterwards does nothing.
        try drag(spot(event(name, "14:00 到 15:30")), CGSize(width: 0, height: high)) {
            try press(Key.esc)
            try event(name, "14:00 到 15:30")
        }
        try event(name, "14:00 到 15:30")
    }
    try part("当天-完整编辑") {
        try open("calm", "day")
        let name = "准备评审材料"
        try click("\(name)，", times: 2)
        try see("#edit-place")
        picture("day-editor")
        try click("#edit-place")
        try type("Room 9")
        try click(slot("12:30"))
        try gone("#edit-place")
        try event(name, "Room 9")
        try undo()
        // From the name to everything else, and back.
        try click(slot("12:00"), times: 2)
        try writing()
        try type("Dentist")
        try press(Key.e, .maskCommand)
        try see("#edit-name")
        picture("day-draft-editor")
        try press(Key.esc)
        try gone("#edit-name")
        try draft("12:00 到 13:00")
        try check("名字不见了") { tree().contains { $0.id == "draft-name" && $0.value == "Dentist" } }
        try writing()
        try press(Key.esc)
        try noDraft()
    }
    try part("换天换视图") {
        try open("calm", "day")
        try click("后一天")
        try see("明天，12 月 31 日 周四")
        picture("day-tomorrow")
        try press(Key.two, .maskCommand)
        try see("12 月 31 日 周四")
        try click("1 月 2 日 周六")
        try see("3 天后，1 月 2 日 周六")
        try press(Key.three, .maskCommand)
        try see("1 月 14 日 周四")
        try click("1 月 14 日 周四")
        try see("15 天后，1 月 14 日 周四")
        try press(Key.right)
        try see("16 天后")
        try press(Key.left, .maskCommand)
        try see("15 天后")
        try press(Key.t, .maskCommand)
        try see("40 分钟后")
        try swipe(-30, 1)
        try see("明天，12 月 31 日 周四")
        try swipe(30, -1)
        try see("40 分钟后")
        // Scrolling, even a little askew, stays on the day and makes nothing.
        try swipe(-8, -40, times: 8)
        try see("40 分钟后")
        try noDraft()
        try press(Key.n)
        try see("#sentence")
        try type("16:00 Form")
        picture("day-asking")
        try press(Key.enter)
        try event("Form", "16:00 到 17:00")
        try undo()
    }
    try part("周") {
        try open("calm", "week")
        picture("week")
        // After an editor was open, the cursor still has to get into the name.
        try click("年终复盘，", times: 2)
        try see("#edit-place")
        picture("week-editor")
        // esc forgets what was typed.
        try click("#edit-place")
        try type("Nowhere")
        try press(Key.esc)
        try gone("#edit-place")
        try event("年终复盘", "三楼会议室")
        try check("不该写着 Nowhere") { !tree().contains { $0.text.contains("Nowhere") } }
        try click(slot("周四 13:00"), times: 2)
        try draft("13:00 到 14:00")
        try writing()
        try type("Docs")
        picture("week-draft")
        try press(Key.enter)
        try event("Docs", "12 月 31 日 周四，13:00 到 14:00")
        try undo()
        let wide = try slot("周四 13:00").x - slot("周三 13:00").x
        try drag(spot(event("羽毛球", "周三，18:30")), CGSize(width: wide, height: 0))
        try event("羽毛球", "12 月 31 日 周四，18:30 到 20:00")
        picture("week-moved")
        try undo()
        try event("羽毛球", "12 月 30 日 周三")
        let (high, start) = (try slot("周二 10:00").y - slot("周二 9:00").y, try slot("周二 9:00"))
        try drag(CGPoint(x: start.x, y: start.y - high / 4 + 2), CGSize(width: 0, height: high * 2))
        try draft("9:00 到 11:00")
        try writing()
        try press(Key.esc)
        try noDraft()
        try swipe(-30, 1)
        try see("下周，1 月 4 日到 10 日")
        try press(Key.left)
        try see("40 分钟后")
    }
    try part("月") {
        try open("calm", "month")
        picture("month")
        /// The free space at the bottom of a day.
        func free(_ date: String) throws -> CGPoint {
            let (head, week) = (try see(date).frame, try see("12 月 28 日").frame.minY - see("12 月 21 日").frame.minY)
            return CGPoint(x: head.midX, y: head.minY + week * 0.85)
        }
        try click(free("1 月 3 日 周日"))
        try noDraft()
        picture("month-picked")
        try click(free("1 月 3 日 周日"), times: 2)
        try writing()
        try check("应该是 9:00 到 10:00") {
            tree().contains { $0.id == "draft-time" && ($0.value + $0.text).contains("9:00 到 10:00") }
        }
        picture("month-draft")
        try type("15:00 Dentist")
        try check("应该跟着名字变成 15:00") {
            tree().contains { $0.id == "draft-time" && ($0.value + $0.text).contains("15:00 到 16:00") }
        }
        picture("month-timed")
        try press(Key.enter)
        try event("Dentist", "1 月 3 日 周日，15:00 到 16:00")
        picture("month-saved")
        try undo()
        let wide = try see("12 月 24 日").frame.minX - see("12 月 23 日").frame.minX
        try drag(see("冬至饺子，").center, CGSize(width: wide, height: 0)) { picture("month-moving") }
        try event("冬至饺子", "12 月 23 日 周三，18:00")
        try undo()
        try event("冬至饺子", "12 月 22 日 周二，18:00")
        try drag(see("冬至饺子，").center, CGSize(width: wide, height: 0)) { try press(Key.esc) }
        try event("冬至饺子", "12 月 22 日 周二，18:00")
        try swipe(-30, 1)
        try see("下个月，2027 年 1 月")
        try press(Key.left, .maskCommand)
        try see("后天")
    }
    try part("不能改和要先问") {
        try open("calm", "day", ["--sample-locked"])
        try click(slot("13:00"), times: 2)
        try see("#toast")
        picture("locked")
        try noDraft()
        try drag(spot(see("准备评审材料，")), CGSize(width: 0, height: 60))
        try event("准备评审材料", "14:00 到 15:30")
    }
    try part("大小和深浅") {
        for (name, size) in [("small", CGSize(width: 900, height: 600)), ("large", CGSize(width: 1920, height: 1040))] {
            for look in ["Light", "Dark"] {
                try open("busy", "day", size: size, look: look)
                picture("\(name)-\(look)-day")
                try press(Key.two, .maskCommand)
                picture("\(name)-\(look)-week")
                try press(Key.three, .maskCommand)
                picture("\(name)-\(look)-month")
            }
        }
        try open("calm", "day", size: CGSize(width: 900, height: 600), look: "Dark")
        try click(slot("13:00"), times: 2)
        try writing()
        try type("Small")
        picture("small-Dark-draft")
        try press(Key.esc)
    }
}

setvbuf(stdout, nil, _IONBF, 0)
guard AXIsProcessTrusted() else {
    print("没有辅助功能权限，不能操作 app")
    exit(2)
}
guard NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else {
    print("“刻 开发版”已经被别人打开了，不碰它")
    exit(2)
}
guard !CGEventSource.buttonState(.hidSystemState, button: .left) else {
    print("有人按着鼠标")
    exit(2)
}
do {
    try walk()
} catch {
    print("停下了：\((error as? Stop)?.why ?? "\(error)")")
    finish(3)
}
print("通过 \(passed)，失败 \(misses.count)")
for miss in misses { print("  \(miss)") }
finish(misses.isEmpty ? 0 : 1)
