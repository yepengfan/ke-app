#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 鼠标按了几下。用空格或旁白按的不是鼠标事件，对它问点了几下会出错退出。
    enum Click {
        static var isDouble: Bool {
            guard let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown else { return false }
            return event.clickCount == 2
        }
    }

    extension View {
        /// esc while something is being drawn or dragged. AppKit hands out no key events while the mouse is dragging, so
        /// shortcuts and event monitors stay silent. The key itself has to be asked.
        func onEscape(while isOn: Bool, perform action: @escaping () -> Void) -> some View {
            task(id: isOn) {
                while isOn, !Task.isCancelled {
                    if CGEventSource.keyState(.combinedSessionState, key: 53) { return action() }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        }
    }

    /// 上下两条边：指针移上去变成上下箭头，说明这里能改长短。
    struct Edges: View {
        let block: ColumnLayout.Block

        var body: some View {
            let zone = Self.zone(block)
            VStack(spacing: 0) {
                if block.day == block.item.days.lowerBound { edge(zone, .top) }
                Spacer(minLength: 0)
                if block.day == block.item.days.upperBound { edge(zone, .bottom) }
            }
            .accessibilityHidden(true)
        }
        private func edge(_ height: CGFloat, _ edge: FrameResizePosition) -> some View {
            Color.clear.frame(height: height).contentShape(.rect)
                .pointerStyle(.frameResize(position: edge, directions: .all))
        }

        private static func zone(_ block: ColumnLayout.Block) -> CGFloat { min(6, block.frame.height / 4) }

        /// 离边 6 点以内是改长短。跨过零点的，只有真正的头和尾能拉。
        static func part(of block: ColumnLayout.Block, at y: CGFloat) -> Placement.Part {
            if y > block.frame.maxY - zone(block), block.day == block.item.days.upperBound { return .bottom }
            return y < block.frame.minY + zone(block) && block.day == block.item.days.lowerBound ? .top : .whole
        }
    }

    /// 触控板两指左右划：一次手势翻一页。先看清是横是竖再决定，定了就不变：竖的照常滚动，横的才翻页。
    struct Swipe {
        private enum Way { case open, across, along }
        private var way = Way.open
        private var (x, y): (CGFloat, CGFloat) = (0, 0)
        private var isTurned = false
        /// 划过这么多点才翻，手抖不算。
        private static let far: CGFloat = 50

        /// isTaken: this part of the gesture belongs to turning, not to scrolling. pages: 1 is forward, -1 back.
        mutating func feed(isBeginning: Bool, x dx: CGFloat, y dy: CGFloat) -> (isTaken: Bool, pages: Int) {
            if isBeginning { self = Swipe() }
            (x, y) = (x + dx, y + dy)
            if way == .open, hypot(x, y) >= 6 { way = abs(x) > abs(y) * 1.5 ? .across : .along }
            guard isAcross else { return (false, 0) }
            guard !isTurned, abs(x) >= Self.far else { return (true, 0) }
            isTurned = true
            // 手指往左，后面的一页进来。
            return (true, x < 0 ? 1 : -1)
        }
        /// 横划松手后的惯性也吞掉，不然会带着时间轴动一下。
        var isAcross: Bool { way == .across }
    }

    /// Scrolling arrives in many small events, and SwiftUI has no gesture for it. So they are looked at on their way in.
    final class SwipeWatch {
        private var swipe = Swipe()
        private var watch: Any?

        func start(_ desk: Desk) {
            stop()
            watch = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak desk] event in
                guard let self, let desk, take(event, desk) else { return event }
                return nil
            }
        }
        func stop() {
            if let watch { NSEvent.removeMonitor(watch) }
            watch = nil
        }

        /// 只认有手势阶段的：触控板和妙控鼠标。弹出来的小窗里照常滚。
        private func take(_ event: NSEvent, _ desk: Desk) -> Bool {
            guard let window = event.window, window.styleMask.contains(.titled), window.attachedSheet == nil else { return false }
            if !event.momentumPhase.isEmpty { return swipe.isAcross }
            guard !event.phase.intersection([.began, .changed]).isEmpty, desk.held == nil, !desk.isDrawing, !desk.isAsking,
                desk.editing == nil, desk.question == nil
            else { return false }
            let (isTaken, pages) = swipe.feed(
                isBeginning: event.phase.contains(.began), x: event.scrollingDeltaX, y: event.scrollingDeltaY)
            if pages != 0 { desk.step(pages) }
            return isTaken
        }
    }
#endif
