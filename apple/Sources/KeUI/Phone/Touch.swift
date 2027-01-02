#if os(iOS)
    import KeCore
    import SwiftUI

    enum Touch { case began(CGPoint), moved(CGPoint), ended, cancelled }

    /// 系统的长按手势：按住 0.3 秒才开始，之前动了就让给滚动；开始以后一直跟着手指。
    struct HoldToDrag: UIGestureRecognizerRepresentable {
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
            pass(hold, context.converter.location(in: .global), act)
        }
    }

    /// Drags the event being written, without holding first. It lies over the whole time axis but only takes fingers that
    /// land near the block; anywhere else the axis scrolls as always. Scrolling waits until this one has declined.
    struct PullDraft: UIGestureRecognizerRepresentable {
        let isNear: (CGPoint) -> Bool
        let act: (Touch) -> Void

        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let pull = UIPanGestureRecognizer()
            pull.maximumNumberOfTouches = 1
            pull.delegate = context.coordinator
            return pull
        }
        func updateUIGestureRecognizer(_ pull: UIPanGestureRecognizer, context: Context) {
            context.coordinator.isNear = isNear
        }
        func makeCoordinator(converter: CoordinateSpaceConverter) -> First { First() }

        final class First: NSObject, UIGestureRecognizerDelegate {
            /// Where the finger came down. By the time it counts as a drag it is a few points further.
            private(set) var down = CGPoint.zero
            var isNear: (CGPoint) -> Bool = { _ in false }

            func gestureRecognizer(_ pull: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
                down = touch.location(in: nil)
                return isNear(down)
            }
            func gestureRecognizer(_ pull: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
                other is UIPanGestureRecognizer
            }
        }

        func handleUIGestureRecognizerAction(_ pull: UIPanGestureRecognizer, context: Context) {
            let point = context.converter.location(in: .global)
            if pull.state == .began {
                act(.began(context.coordinator.down))
                act(.moved(point))
            } else {
                pass(pull, point, act)
            }
        }
    }

    private func pass(_ gesture: UIGestureRecognizer, _ point: CGPoint, _ act: (Touch) -> Void) {
        switch gesture.state {
        case .began: act(.began(point))
        case .changed: act(.moved(point))
        case .ended: act(.ended)
        case .cancelled, .failed: act(.cancelled)
        default: break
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
