#if os(macOS)
    import SwiftUI

    /// Mac 上的窗口和菜单。放在这里而不是 app 里，测试才能查菜单。
    public struct MacScene<Page: View>: Scene {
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
        }
    }
#endif
