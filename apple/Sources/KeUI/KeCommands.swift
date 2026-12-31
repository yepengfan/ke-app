import KeCore
import SwiftUI

/// Mac 菜单和快捷键。
/// 菜单从一开始就要在：等日程准备好了才加，“文件”菜单就一直不会出现，⌘K 也就没有用。
public struct KeCommands: Commands {
    /// 刚打开时还没有，这时菜单是灰的。
    private let desk: Desk?

    public init(desk: Desk?) { self.desk = desk }

    private var model: WeekModel? { desk?.model }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建日程") { desk?.isAsking.toggle() }.keyboardShortcut("k").disabled(!isReady)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(Wording.undo(model?.history.undo)) {
                if !sendToText(Selector(("undo:"))) { Task { await desk?.undo() } }
            }
            .keyboardShortcut("z")
            Button(Wording.redo(model?.history.redo)) {
                if !sendToText(Selector(("redo:"))) { Task { await desk?.redo() } }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // 没有边栏，这里放怎么翻周。
        CommandGroup(replacing: .sidebar) {
            Button("上一周") { Task { await model?.step(weeks: -1) } }.keyboardShortcut(.leftArrow).disabled(!isReady)
            Button("下一周") { Task { await model?.step(weeks: 1) } }.keyboardShortcut(.rightArrow).disabled(!isReady)
            Button("回到今天") { Task { await model?.showToday() } }.keyboardShortcut("t").disabled(!isReady)
            Divider()
        }
    }

    private var isReady: Bool { model?.access == .full && desk?.editing == nil }

    /// 正在打字时，⌘Z 撤销的是打的字，不是日程。
    private func sendToText(_ action: Selector) -> Bool {
        #if os(macOS)
            guard NSApp.keyWindow?.firstResponder is NSTextView else { return false }
            NSApp.sendAction(action, to: nil, from: nil)
            return true
        #else
            return false
        #endif
    }
}
