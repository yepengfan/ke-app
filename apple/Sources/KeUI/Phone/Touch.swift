#if os(iOS)
    import KeCore
    import SwiftUI

    /// 系统的长按手势：按住 0.3 秒才开始，之前动了就让给滚动；开始以后一直跟着手指。
    struct HoldToDrag: UIGestureRecognizerRepresentable {
        enum Touch { case began(CGPoint), moved(CGPoint), ended, cancelled }
        let act: (Touch) -> Void

        func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
            let hold = UILongPressGestureRecognizer()
            hold.minimumPressDuration = 0.3
            hold.delegate = context.coordinator
            return hold
        }
        func makeCoordinator(converter: CoordinateSpaceConverter) -> Together { Together() }

        /// 和按钮一起认，点一下仍然是点；和滚动只能有一个，谁先认出来归谁。
        final class Together: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizer(_ hold: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
                -> Bool
            {
                !(other is UIPanGestureRecognizer)
            }
        }

        func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
            let point = context.converter.location(in: .global)
            switch hold.state {
            case .began: act(.began(point))
            case .changed: act(.moved(point))
            case .ended: act(.ended)
            case .cancelled, .failed: act(.cancelled)
            default: break
            }
        }
    }

    /// 左右轻扫换一页。上下滚动照常。
    struct Swipe: UIGestureRecognizerRepresentable {
        let direction: UISwipeGestureRecognizer.Direction
        /// 带着划过的那次触摸：它抬手时不能又算点了一下。
        let act: (UITouch?) -> Void

        func makeUIGestureRecognizer(context: Context) -> UISwipeGestureRecognizer {
            let swipe = UISwipeGestureRecognizer()
            swipe.direction = direction
            swipe.delegate = context.coordinator
            return swipe
        }
        func makeCoordinator(converter: CoordinateSpaceConverter) -> Together { Together() }

        final class Together: NSObject, UIGestureRecognizerDelegate {
            private(set) weak var touch: UITouch?

            func gestureRecognizer(_ swipe: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
                self.touch = touch
                return true
            }
            func gestureRecognizer(_ swipe: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
                -> Bool
            { true }
        }

        func handleUIGestureRecognizerAction(_ swipe: UISwipeGestureRecognizer, context: Context) {
            if swipe.state == .ended { act(context.coordinator.touch) }
        }
    }

    /// 摇一摇：系统会问“撤销……？”，答应了就撤销核心里的那一步。
    /// 系统只问正在接收按键的那个视图要撤销记录，所以放一个看不见的在这里。
    struct ShakeToUndo: UIViewRepresentable {
        let desk: Desk
        /// 上面盖着别的页面、正在打字时让开。
        let isActive: Bool

        func makeUIView(context: Context) -> Receiver { Receiver(History(desk: desk)) }

        func updateUIView(_ view: Receiver, context: Context) {
            view.isActive = isActive
            // 等键盘和弹出的页面收完，再接回来。
            if isActive { Task { view.takeOver() } }
        }

        final class Receiver: UIView {
            var isActive = false
            private let history: History

            init(_ history: History) {
                self.history = history
                super.init(frame: .zero)
                isAccessibilityElement = false
            }
            @available(*, unavailable) required init?(coder: NSCoder) { nil }

            override var canBecomeFirstResponder: Bool { true }
            override var undoManager: UndoManager? { history }
            override func didMoveToWindow() {
                super.didMoveToWindow()
                takeOver()
            }
            func takeOver() { if isActive, window != nil, !isFirstResponder { becomeFirstResponder() } }
        }

        /// 只把系统的问话接到核心的撤销记录上，自己不记任何东西。
        final class History: UndoManager {
            private let desk: Desk

            init(desk: Desk) {
                self.desk = desk
                super.init()
            }

            private var labels: EditHistory { desk.model.history }
            override var canUndo: Bool { labels.undo != nil }
            override var canRedo: Bool { labels.redo != nil }
            override var undoActionName: String { labels.undo.map(Wording.name) ?? "" }
            override var redoActionName: String { labels.redo.map(Wording.name) ?? "" }
            override var undoMenuItemTitle: String { Wording.undo(labels.undo) }
            override var redoMenuItemTitle: String { Wording.redo(labels.redo) }
            override func undo() { Task { [desk] in await desk.undo() } }
            override func redo() { Task { [desk] in await desk.redo() } }
        }
    }
#endif
