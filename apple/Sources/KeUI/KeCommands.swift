import KeCore
import SwiftUI

/// 打开 app 时先有画面和菜单，日程准备好了再放进来。
@Observable public final class Opening {
    public var desk: Desk?
    public init() {}
}

/// Mac 菜单和快捷键。
/// 菜单比日程先建好，之后不一定会刷新。所以不提前变灰，也不写是哪一件、哪一页，
/// 按下时再看能不能做。
public struct KeCommands: Commands {
    private let opening: Opening

    public init(opening: Opening) { self.opening = opening }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建日程") {
                guard let desk = ready else { return }
                if desk.isAsking { desk.isAsking = false } else { desk.ask() }
            }
            .keyboardShortcut("k")
        }
        CommandGroup(replacing: .undoRedo) {
            Button("撤销") { typing("undo:") { desk in Task { await desk.undo() } } }.keyboardShortcut("z")
            Button("重做") { typing("redo:") { desk in Task { await desk.redo() } } }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // 没有边栏，这里放怎么翻页。⌘2 和 ⌘3 同系统的“日历”。
        CommandGroup(replacing: .sidebar) {
            Button("往前翻") { typing("moveToBeginningOfLine:") { step(-1, $0) } }.keyboardShortcut(.leftArrow)
            Button("往后翻") { typing("moveToEndOfLine:") { step(1, $0) } }.keyboardShortcut(.rightArrow)
            Button("回到今天") { Task { await ready?.model.showToday() } }.keyboardShortcut("t")
            Divider()
            Button("看一周") { show(.week) }.keyboardShortcut("2")
            Button("看整月") { show(.month) }.keyboardShortcut("3")
            Divider()
        }
        // 只在月视图里有用：周视图照旧。
        CommandMenu("日程") {
            Button("看下一件") { typing("moveToEndOfDocument:") { inMonth($0)?.openNext(1) } }.keyboardShortcut(.downArrow)
            Button("看上一件") { typing("moveToBeginningOfDocument:") { inMonth($0)?.openNext(-1) } }.keyboardShortcut(.upArrow)
            Divider()
            // 改的是正开着细节的那件。
            Button("提前一天") { ready?.nudgeOpen(days: -1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("推后一天") { ready?.nudgeOpen(days: 1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("提前一周") { ready?.nudgeOpen(days: -7) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("推后一周") { ready?.nudgeOpen(days: 7) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
    }

    private func step(_ pages: Int, _ desk: Desk) {
        guard ready === desk else { return }
        Task { await desk.model.step(pages) }
    }
    private func show(_ kind: Page.Kind) { Task { await ready?.model.flip(to: kind) } }
    private func inMonth(_ desk: Desk) -> Desk? { ready === desk && desk.model.page.kind == .month ? desk : nil }

    /// 看得到日程、也没在编辑时才有。
    private var ready: Desk? {
        guard let desk = opening.desk, desk.model.access == .full, desk.editing == nil else { return nil }
        return desk
    }

    /// 正在打字时，这个键归输入框：⌘Z 撤销的是打的字，⌘← 移动的是光标。
    private func typing(_ action: String, _ act: (Desk) -> Void) {
        #if os(macOS)
            if NSApp.keyWindow?.firstResponder is NSTextView {
                NSApp.sendAction(Selector(action), to: nil, from: nil)
                return
            }
        #endif
        if let desk = opening.desk { act(desk) }
    }
}
