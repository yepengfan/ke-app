#if os(macOS)
    import SwiftUI

    /// Mac 上的窗口和菜单。放在这里而不是 app 里，测试才能查菜单。
    public struct MacScene<Page: View>: Scene {
        private let desk: Desk?
        private let page: Page

        /// `desk` 刚打开时是 nil。菜单不能等它：等到了才加的话，“文件”菜单不会出现，⌘K 也就没有用。
        public init(desk: Desk?, @ViewBuilder page: () -> Page) {
            self.desk = desk
            self.page = page()
        }

        public var body: some Scene {
            // 只有一扇窗：两扇窗会抢同一份撤销记录。
            Window("刻", id: "week") { page }
                .defaultSize(width: 1440, height: 900)
                .windowResizability(.contentMinSize)
                .commands { KeCommands(desk: desk) }
        }
    }
#endif
