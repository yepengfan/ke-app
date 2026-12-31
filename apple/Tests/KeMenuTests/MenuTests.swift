import AppKit
import KeUI
import SwiftUI
import Testing

/// 日程还没准备好时，菜单就要齐全。真的启动一次，但不显示窗口，也不会到最前面。
@Suite struct MenuTests {
    @Test(.timeLimit(.minutes(1))) func menusAreThereBeforeTheWeekIs() async {
        await #expect(processExitsWith: .success) { @MainActor in StartingUp.main() }
    }
}

private struct StartingUp: App {
    @NSApplicationDelegateAdaptor(Inspector.self) private var inspector

    var body: some Scene {
        MacScene(desk: nil) { EmptyView() }.defaultLaunchBehavior(.suppressed)
    }
}

private final class Inspector: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.prohibited) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let keys = (NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }
            .filter { $0.keyEquivalentModifierMask == .command }.map(\.keyEquivalent)
        // 新建、撤销、回到今天。
        exit(["k", "z", "t"].allSatisfy(keys.contains) ? EXIT_SUCCESS : EXIT_FAILURE)
    }
}
