#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// What the finger holds on the day: an event picked up, or the one being written. Where the axis has scrolled to, too.
    /// Apart from the page, so that only what floats is drawn again while the finger moves.
    @Observable
    final class Carry {
        struct Lift {
            let item: DayItem
            /// As it was where it was picked up.
            let block: PhoneDayLayout.Block
            /// From when to when it would be if let go now.
            var span: Range<Int>
            var isMoved = false
            /// The date on top that the finger is over: only the date changes.
            var over: Int?
            var finger: CGPoint
        }
        private(set) var lift: Lift?
        private(set) var drops = 0

        /// Just put down. The same touch must not count as a tap as well.
        @ObservationIgnored private var isResting = false
        /// The last moment the axis was still rolling. Stopping it with a finger is not pointing at a free place.
        @ObservationIgnored private var rolled = Date.distantPast

        /// Where the contents of the axis begin on the screen.
        @ObservationIgnored var canvas: CGFloat = 0
        /// What can be seen of the axis, without the all-day rows above and the buttons or the keyboard below.
        @ObservationIgnored var top: CGFloat = 0
        @ObservationIgnored var bottom: CGFloat = 0
        /// The dates on top.
        @ObservationIgnored var strip = CGRect.zero

        /// The event being written, as it was when the finger came down, and what of it is pulled.
        @ObservationIgnored private(set) var draft: (old: Sketch, part: Placement.Part)?
        @ObservationIgnored private(set) var finger: CGPoint?
        @ObservationIgnored private var first = CGPoint.zero
        @ObservationIgnored private var grabbed: CGFloat = 0
        @ObservationIgnored private var ticking: Task<Void, Never>?

        /// A point of the screen, counted in the contents of the axis.
        func inside(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: point.y - canvas) }
        /// How far since it was picked up, scrolling included.
        var distance: CGFloat { (finger.map { $0.y - canvas } ?? grabbed) - grabbed }
        /// Nothing happens where a finger lands while this is so.
        var isBusy: Bool { lift != nil || isResting || Date.now.timeIntervalSince(rolled) < 0.3 }

        func roll(_ isRolling: Bool) { rolled = isRolling ? .distantFuture : .now }

        /// Held long enough, but it cannot be moved. Letting go is not a tap either.
        func refuse() { isResting = true }

        func pick(_ block: PhoneDayLayout.Block, at point: CGPoint, tick: @escaping () -> Void) {
            isResting = true
            lift = Lift(item: block.item, block: block, span: block.item.start..<block.item.end, finger: point)
            start(at: point, tick)
        }
        func pull(_ old: Sketch, _ part: Placement.Part, at point: CGPoint, tick: @escaping () -> Void) {
            start(at: point, tick)
            draft = (old, part)
        }
        func move(to point: CGPoint) {
            finger = point
            lift?.finger = point
        }
        func aim(at span: Range<Int>, over: Int?) {
            guard var lift, !lift.isMoved || lift.span != span || lift.over != over else { return }
            (lift.isMoved, lift.span, lift.over) = (true, span, over)
            self.lift = lift
        }

        /// Put down. nil when it was not dragged, or the system took the touch away.
        func letGo(isKept: Bool) -> Lift? {
            stop()
            let done = lift
            lift = nil
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                isResting = false
            }
            guard let done, done.isMoved, isKept else { return nil }
            drops += 1
            return done
        }

        private func start(at point: CGPoint, _ tick: @escaping () -> Void) {
            stop()
            (finger, first, grabbed) = (point, point, point.y - canvas)
            ticking = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(16))
                    if !Task.isCancelled { tick() }
                }
            }
        }
        func stop() {
            ticking?.cancel()
            (ticking, finger, draft) = (nil, nil, nil)
        }

        /// How fast to scroll while the finger is at an edge. Only when it went there: an event picked up at the edge stays.
        var push: CGFloat {
            guard let finger else { return 0 }
            let (above, below) = (top + 30 - finger.y, finger.y - (bottom - 40))
            if above > 0, finger.y < first.y - 8 { return -min(above, 50) / 8 }
            if below > 0, finger.y > first.y + 8 { return min(below, 50) / 8 }
            return 0
        }
    }

    /// The block in the air, and the day and time it would go to.
    struct Lifted: View {
        let desk: Desk
        let carry: Carry
        let plan: PhoneDayLayout
        /// Where the page begins on the screen.
        let origin: CGPoint
        let width: CGFloat
        @State private var bubble = CGSize(width: 160, height: 60)

        var body: some View {
            if let lift = carry.lift {
                ZStack(alignment: .topLeading) { if let day = lift.over { over(day, lift) } else { below(lift) } }
                    .frame(width: width, alignment: .topLeading)
                    .offset(y: -origin.y)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }

        /// Over the dates: a slip of paper below the finger, which does not hide the day it goes to.
        private func over(_ index: Int, _ lift: Carry.Lift) -> some View {
            let day = desk.model.ruler.day(index)
            return VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(Say.monthDay(day)) \(Say.weekday(day))").font(.song(22, bold: true)).foregroundStyle(Color.ink)
                HStack(spacing: 6) {
                    desk.tone(lift.item).bar.frame(width: 3, height: 12).clipShape(.capsule)
                    Text(Say.title(lift.item)).lineLimit(1).frame(maxWidth: 180, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                    if !lift.item.isAllDay { Text(Say.clock(lift.span.lowerBound)).foregroundStyle(Color.soft) }
                }
                .font(.system(size: 13))
            }
            .modifier(Bubble(size: $bubble))
            .offset(
                x: max(12, min(lift.finger.x - bubble.width / 2, width - 12 - bubble.width)),
                y: max(carry.strip.maxY + 10, lift.finger.y + 34))
        }

        /// Still on the axis: it falls into place quarter by quarter. Without hours it follows the finger to a date.
        private func below(_ lift: Carry.Lift) -> some View {
            let (item, home) = (lift.item, lift.block.frame)
            let moved = plan.hour * CGFloat(lift.span.lowerBound - item.start) / 60
            let y =
                item.isStrip
                ? lift.finger.y - home.height / 2 : max(home.minY + moved, home.minY > 20 ? 0 : home.minY) + carry.canvas
            var block = lift.block
            if !item.isStrip, lift.span.lowerBound != item.start { block.face.time = Say.clock(lift.span.lowerBound) }
            let above = y - bubble.height - 8
            let range = Say.range(DayItem(event: item.event, start: lift.span.lowerBound, end: lift.span.upperBound))
            return ZStack(alignment: .topLeading) {
                PhoneBlockFace(block: block, tone: desk.tone(item), isLifted: true)
                    .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
                    .offset(x: home.minX, y: y)
                VStack(alignment: .leading, spacing: 2) {
                    if !item.isStrip { Text(range).font(.song(22, bold: true)).foregroundStyle(Color.ink) }
                    Text(item.isStrip ? "拖到上面的日期，改到那天" : "拖到上面的日期，能改到那天").font(.system(size: 13))
                        .foregroundStyle(Color.soft)
                }
                .modifier(Bubble(size: $bubble))
                .offset(
                    x: max(16, min(home.minX, width - 16 - bubble.width)),
                    y: above < carry.strip.maxY ? y + home.height + 8 : above)
            }
        }
    }

    /// 浮着的一张小纸，说要去哪天几点。
    private struct Bubble: ViewModifier {
        @Binding var size: CGSize

        func body(content: Content) -> some View {
            content
                .monospacedDigit()
                .fixedSize()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.float, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    size = $0
                }
        }
    }
#endif
