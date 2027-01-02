import AppKit
import KeCore
import KeLayout
import SwiftUI
import Testing

@testable import KeUI

/// 真的启动一次，但不显示窗口，也不会到最前面。用内存里的虚构数据。
@Suite struct MenuTests {
    @Test(.timeLimit(.minutes(1))) func menuKeysWorkThoughTheMenuCameFirst() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) { @MainActor in
            // A Wednesday, whatever day it is when this runs.
            let now = WallTime(day: CalendarDay(year: 2026, month: 12, day: 30), hour: 10, minute: 20).date(in: .gmt)
            let store = await InMemoryCalendarStore.sample(.busy, now: now, zone: .gmt, access: .full)
            let desk = Desk(model: CalendarModel(store: store, zone: .gmt, opening: .week, clock: { now }))
            await desk.model.load()
            Inspector.desk = desk
            // 不能在这个任务里直接启动：它占着主队列，app 里的异步工作就都轮不到。交给主循环，这里等着它自己退出。
            RunLoop.main.perform { MainActor.assumeIsolated { StartingUp.main() } }
            try? await Task.sleep(for: .seconds(60))
        }
        // It says what was missing, and nothing when it is all there.
        let missing = (result?.standardOutputContent ?? []).split(separator: 10).map { String(decoding: $0, as: UTF8.self) }
        #expect(missing.filter { $0.hasPrefix(Inspector.mark) } == [])
    }
}

private struct StartingUp: App {
    @NSApplicationDelegateAdaptor(Inspector.self) private var inspector

    var body: some Scene {
        MacScene(opening: Inspector.opening) { EmptyView() }.defaultLaunchBehavior(.suppressed)
    }
}

/// 不显示，但算一扇主窗口：MacScene 看到一扇都没有，会自己开一扇。
private final class HiddenWindow: NSWindow {
    override var canBecomeMain: Bool { true }
}

private final class Inspector: NSObject, NSApplicationDelegate {
    static let opening = Opening()
    static var desk: Desk?
    static let mark = "缺："

    func applicationWillFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.prohibited) }

    /// 菜单已经建好，日程还没有。先按一次，什么也不该发生；日程来了再按，就该打开新建。
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard press("k") else { fail("没有 ⌘K") }
        guard press("z"), press("t") else { fail("没有 ⌘Z 或 ⌘T") }
        Self.opening.desk = Self.desk
        if let event = event("k") { NSApp.sendEvent(event) }
        guard let desk = Self.desk, desk.asking == .plus else { fail("⌘K 没有打开新建") }
        desk.isAsking = false
        guard press("n"), desk.isAsking else { fail("⌘N 没有打开新建") }
        desk.isAsking = false
        Task {
            await checkDay(desk)
            await checkMonth(desk)
        }
    }

    /// ⌘1 去当天，停在今天。⌘E 改正在写的那件，也改正开着细节的那件。
    private func checkDay(_ desk: Desk) async {
        let model = desk.model
        guard press("1"), await wait({ model.page == .day(model.today) }) else { fail("⌘1 没有去当天") }
        let noon = desk.today * DayRuler.day + 12 * 60
        guard desk.begin(noon..<noon + 60), press("e"), desk.editing?.isNew == true else { fail("⌘E 没有打开完整编辑") }
        guard press("1"), press("k"), !desk.isAsking, desk.editing != nil else { fail("编辑的时候，菜单不该管用") }
        desk.cancelEditing()
        desk.dropSketch()
        guard let item = desk.items.first(where: { model.whyFixed($0.event) == nil }) else { fail("今天没有能改的日程") }
        desk.open = BlockID(event: item.id, day: desk.today)
        guard press("e"), desk.editing?.id == item.id else { fail("⌘E 没有编辑开着的那件") }
        desk.cancelEditing()
    }

    /// ⌘3 去整月，⌘2 回来；方向键翻页、点开、改日期。
    private func checkMonth(_ desk: Desk) async {
        let model = desk.model
        // 月历也摆出来，窗口不显示：点开哪一件，要画面自己接着做。
        let window = HiddenWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: MacPage(desk: desk).frame(width: 1440, height: 900))
        guard press("3"), await wait({ model.page.kind == .month }) else { fail("⌘3 没有去整月") }
        guard press("k"), desk.asking == .day else { fail("月视图里 ⌘K 应该指着选中的那天") }
        desk.isAsking = false
        guard press("→"), await wait({ !model.isHome }) else { fail("⌘→ 没有往后翻") }
        guard press("←"), await wait({ model.isHome }) else { fail("⌘← 没有翻回来") }
        await model.go(to: model.today.adding(days: -1))
        guard press("↓"), await wait({ desk.target?.isOpening == true }) else { fail("⌘↓ 没有点开下一件") }
        guard let item = desk.item(desk.target?.id) else { fail("点开的不在画面上") }
        guard await wait({ desk.open?.event == item.id }) else { fail("⌘↓ 没有打开细节") }
        guard press("→", [.command, .option]) else { fail("没有 ⌥⌘→") }
        guard await wait({ desk.items.contains { $0.title == item.title && $0.start == item.start + DayRuler.day } }) else {
            fail("⌥⌘→ 没有推后一天，或者几点变了")
        }
        guard press("z"), await wait({ desk.item(item.id)?.start == item.start }) else { fail("⌘Z 没有撤销") }
        guard press("2"), await wait({ model.page.kind == .week }) else { fail("⌘2 没有回到周") }
        guard !NSApp.windows.contains(where: \.isVisible) else { fail("测试里不该开出窗口") }
        exit(EXIT_SUCCESS)
    }

    private func wait(_ done: () -> Bool) async -> Bool {
        for _ in 0..<200 where !done() {
            for window in NSApp.windows { window.contentView?.layoutSubtreeIfNeeded() }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    private func press(_ key: String, _ flags: NSEvent.ModifierFlags = .command) -> Bool {
        event(key, flags).map { NSApp.mainMenu?.performKeyEquivalent(with: $0) ?? false } ?? false
    }

    private func event(_ key: String, _ flags: NSEvent.ModifierFlags = .command) -> NSEvent? {
        let arrows = ["←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey, "↓": NSDownArrowFunctionKey]
        let arrow = arrows[key].flatMap(UnicodeScalar.init).map(String.init)
        let text = arrow ?? key
        return NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: arrow == nil ? flags : flags.union([.function, .numericPad]),
            timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false,
            keyCode: 0)
    }

    private func fail(_ reason: String) -> Never {
        print("\n\(Self.mark)\(reason)")
        exit(EXIT_SUCCESS)
    }
}
