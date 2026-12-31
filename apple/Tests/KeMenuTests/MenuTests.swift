import AppKit
import KeCore
import SwiftUI
import Testing

@testable import KeUI

/// 真的启动一次，但不显示窗口，也不会到最前面。用内存里的虚构数据。
@Suite struct MenuTests {
    @Test(.timeLimit(.minutes(1))) func commandKWorksThoughTheMenuCameFirst() async {
        await #expect(processExitsWith: .success) { @MainActor in
            let store = await InMemoryCalendarStore.sample(.busy, now: .now, zone: .current, access: .full)
            let desk = Desk(model: CalendarModel(store: store, zone: .current))
            await desk.model.load()
            Inspector.desk = desk
            StartingUp.main()
        }
    }
}

private struct StartingUp: App {
    @NSApplicationDelegateAdaptor(Inspector.self) private var inspector

    var body: some Scene {
        MacScene(opening: Inspector.opening) { EmptyView() }.defaultLaunchBehavior(.suppressed)
    }
}

private final class Inspector: NSObject, NSApplicationDelegate {
    static let opening = Opening()
    static var desk: Desk?

    func applicationWillFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.prohibited) }

    /// 菜单已经建好，日程还没有。先按一次，什么也不该发生；日程来了再按，就该打开新建。
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard press("k") else { fail("没有 ⌘K") }
        guard press("z"), press("t") else { fail("没有 ⌘Z 或 ⌘T") }
        Self.opening.desk = Self.desk
        if let event = event("k") { NSApp.sendEvent(event) }
        if Self.desk?.isAsking == true { exit(EXIT_SUCCESS) } else { fail("⌘K 没有打开新建") }
    }

    private func press(_ key: String) -> Bool {
        event(key).map { NSApp.mainMenu?.performKeyEquivalent(with: $0) ?? false } ?? false
    }

    private func event(_ key: String) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)
    }

    private func fail(_ reason: String) -> Never {
        print(reason)
        exit(EXIT_FAILURE)
    }
}
