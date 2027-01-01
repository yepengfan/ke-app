#if os(macOS)
    import SwiftUI

    /// Mac 上的窗口和菜单。放在这里而不是 app 里，测试才能查菜单。
    public struct MacScene<Page: View>: Scene {
        @Environment(\.openWindow) private var openWindow
        private let opening: Opening
        private let page: Page

        public init(opening: Opening, @ViewBuilder page: () -> Page) {
            self.opening = opening
            self.page = page()
        }

        public var body: some Scene {
            // 只有一扇窗：两扇窗会抢同一份撤销记录。
            Window("刻", id: "week") { page }
                .defaultSize(width: 1440, height: 900)
                .windowResizability(.contentMinSize)
                .commands { KeCommands(opening: opening) }
                // 系统留着旧版的窗口记录时，认不出来，就一扇窗也不开。等它恢复完，还没有窗口才开。
                .onChange(of: true, initial: true) {
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        if !NSApp.windows.contains(where: \.canBecomeMain) { openWindow(id: "week") }
                    }
                }
        }
    }
#endif
