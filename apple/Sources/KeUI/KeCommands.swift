import KeCore
import SwiftUI

/// 打开 app 时先有画面和菜单，日程准备好了再放进来。
@Observable public final class Opening {
    public var desk: Desk?
    public init() {}
}

/// Mac 菜单和快捷键。
/// 菜单比日程先建好，之后不一定会刷新。所以不提前变灰，按下时再看能不能做。
public struct KeCommands: Commands {
    private let opening: Opening

    public init(opening: Opening) { self.opening = opening }

    private var history: EditHistory? { opening.desk?.model.history }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建日程") { ready?.isAsking.toggle() }.keyboardShortcut("k")
        }
        CommandGroup(replacing: .undoRedo) {
            Button(Wording.undo(history?.undo)) {
                if !sendToText(Selector(("undo:"))) { Task { await opening.desk?.undo() } }
            }
            .keyboardShortcut("z")
            Button(Wording.redo(history?.redo)) {
                if !sendToText(Selector(("redo:"))) { Task { await opening.desk?.redo() } }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        // 没有边栏，这里放怎么翻周。
        CommandGroup(replacing: .sidebar) {
            Button("上一周") { Task { await ready?.model.step(weeks: -1) } }.keyboardShortcut(.leftArrow)
            Button("下一周") { Task { await ready?.model.step(weeks: 1) } }.keyboardShortcut(.rightArrow)
            Button("回到今天") { Task { await ready?.model.showToday() } }.keyboardShortcut("t")
            Divider()
        }
    }

    /// 看得到日程、也没在编辑时才有。
    private var ready: Desk? {
        guard let desk = opening.desk, desk.model.access == .full, desk.editing == nil else { return nil }
        return desk
    }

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
