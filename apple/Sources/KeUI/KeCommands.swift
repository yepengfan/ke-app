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
            Button("新建日程") { ask() }.keyboardShortcut("n")
            Button("一句话新建") { ask() }.keyboardShortcut("k")
            Divider()
            // 正在写的那件，或者正开着细节的那件。
            Button("编辑") { opening.desk?.editOpen() }.keyboardShortcut("e")
        }
        CommandGroup(replacing: .undoRedo) {
            Button("撤销") { typing("undo:") { desk in Task { await desk.undo() } } }.keyboardShortcut("z")
            Button("重做") { typing("redo:") { desk in Task { await desk.redo() } } }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // 没有边栏，这里放怎么翻页。⌘1、⌘2 和 ⌘3 同系统的“日历”。
        CommandGroup(replacing: .sidebar) {
            Button("往前翻") { typing("moveToBeginningOfLine:") { step(-1, $0) } }.keyboardShortcut(.leftArrow)
            Button("往后翻") { typing("moveToEndOfLine:") { step(1, $0) } }.keyboardShortcut(.rightArrow)
            Button("回到今天") { ready?.showToday() }.keyboardShortcut("t")
            Divider()
            Button("看一天") { show(.day) }.keyboardShortcut("1")
            Button("看一周") { show(.week) }.keyboardShortcut("2")
            Button("看整月") { show(.month) }.keyboardShortcut("3")
            Divider()
        }
        CommandMenu("日程") {
            Button("看下一件") { typing("moveToEndOfDocument:") { openNext(1, $0) } }.keyboardShortcut(.downArrow)
            Button("看上一件") { typing("moveToBeginningOfDocument:") { openNext(-1, $0) } }.keyboardShortcut(.upArrow)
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
        desk.step(pages)
    }
    private func show(_ kind: Page.Kind) { ready?.show(kind) }
    private func openNext(_ step: Int, _ desk: Desk) { if ready === desk { desk.openNext(step) } }
    private func ask() {
        guard let desk = ready else { return }
        if desk.isAsking { desk.isAsking = false } else { desk.ask() }
    }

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
