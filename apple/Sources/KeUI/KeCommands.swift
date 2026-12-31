import KeCore
import SwiftUI

/// Mac 菜单和快捷键：⌘Z 撤销，⇧⌘Z 重做。
public struct KeCommands: Commands {
    private let model: WeekModel

    public init(model: WeekModel) { self.model = model }

    public var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(model.history.undo.map { String(localized: "撤销\(Wording.name($0))") } ?? String(localized: "撤销")) {
                if !sendToText("undo:") { Task { await model.undo() } }
            }
            .keyboardShortcut("z")
            Button(model.history.redo.map { String(localized: "重做\(Wording.name($0))") } ?? String(localized: "重做")) {
                if !sendToText("redo:") { Task { await model.redo() } }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    /// 正在打字时，⌘Z 撤销的是打的字，不是日程。
    private func sendToText(_ action: String) -> Bool {
        #if os(macOS)
            guard NSApp.keyWindow?.firstResponder is NSTextView else { return false }
            NSApp.sendAction(Selector((action)), to: nil, from: nil)
            return true
        #else
            return false
        #endif
    }
}
