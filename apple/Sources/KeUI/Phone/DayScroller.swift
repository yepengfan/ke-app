#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 按真实时间排的日子，上下滚动，长按能拖。周视图是一整周，月视图的下半只有一天。
    struct DayScroller<Top: View>: View {
        let desk: Desk
        let carry: Carry
        let layout: RowLayout
        /// 上面的月历。拖到它上面就是改日期。
        var month: NarrowMonthLayout?
        let isEarlyShown: Bool
        /// 没有自己打开哪天时，打开的是哪天。
        let home: Int
        let tap: (Int) -> Void
        let show: (DayItem) -> Void
        /// 跟着一起滚的，字很大时大字放在这里。
        @ViewBuilder let top: Top
        @Environment(\.accessibilityReduceMotion) private var isStill
        @State private var position = ScrollPosition()

        private var isUndoable: Bool { desk.toast?.next != nil }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    top
                    WeekCanvas(
                        desk: desk, layout: layout, carry: carry, isEarlyShown: isEarlyShown, home: home, tap: tap, show: show
                    )
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .global).minY
                    } action: {
                        carry.canvas = $0
                        carry.follow(layout, month)
                    }
                    .gesture(HoldToDrag { hold($0) })
                    // 空在滚动的里面：0:00 的钟点有一半画在最上沿的外面，不会被切掉。
                    .padding(.top, layout.isRoomy || month != nil ? 0 : 9)
                }
            }
            .scrollIndicators(.hidden)
            // 撤销条在的时候多留一截，刚改过的那件不会被它盖住。
            .contentMargins(.bottom, isUndoable ? 70 : 0, for: .scrollContent)
            .scrollPosition($position)
            .scrollDisabled(carry.block != nil)
            // 不用滚的一周也要能回弹：不然在日程上划一下，系统会当成点。
            .scrollBounceBehavior(.always)
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentOffset.y + $0.contentInsets.top
            } action: {
                carry.offset = $1
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                carry.view = $0
            }
            .onChange(of: Place(page: desk.model.page, day: desk.model.chosen)) { old, new in
                if old.page != new.page || month != nil {
                    position.scrollTo(edge: .top)
                } else {
                    show(layout.row(desk.model.ruler.monday.days(to: new.day)).frame)
                }
            }
            .onChange(of: desk.target) { reveal() }
        }

        private struct Place: Equatable {
            let page: Page
            let day: CalendarDay
        }

        // MARK: 看哪里

        private func reveal() {
            guard let target = desk.target else { return }
            if target.isOpening, let item = desk.item(target.id) { show(item) }
            if let block = layout.block(target.id) { show(block.frame.insetBy(dx: 0, dy: -12)) }
        }

        /// 已经整块看得见就不动。
        private func show(_ frame: CGRect) {
            let origin = carry.canvas + carry.offset - carry.view.minY
            let (top, bottom, height) = (frame.minY + origin, frame.maxY + origin, carry.view.height)
            let bar: CGFloat = isUndoable ? 110 : 20
            let to =
                top < carry.offset ? top : bottom > carry.offset + height - bar ? min(top, bottom - height + bar) : carry.offset
            guard abs(to - carry.offset) > 1 else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.35)) { position.scrollTo(y: max(0, to)) }
        }

        // MARK: 长按再拖

        private func hold(_ touch: HoldToDrag.Touch) {
            switch touch {
            case .began(let point):
                carry.rest()
                guard let block = layout.block(at: CGPoint(x: point.x, y: point.y - carry.canvas)), desk.canMove(block.item)
                else { return }
                desk.hush()
                carry.lift(block, at: point) { scrollAtEdge() }
            case .moved(let point): carry.move(to: point, layout, month)
            case .ended: finish(isKept: true)
            case .cancelled: finish(isKept: false)
            }
        }

        private func finish(isKept: Bool) {
            guard let item = carry.block?.item else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.25)) {
                if let start = carry.letGo(), isKept { desk.drop(item, at: start..<start + item.end - item.start) }
            }
        }

        /// 手指到了屏幕上下边：慢慢滚，越靠边越快。只在往那边拖的时候滚，免得刚拿起靠边的块就跑。
        /// 上面是月历时，往上拖是去选日子，不滚。
        private func scrollAtEdge() {
            guard carry.to != nil else { return }
            let (finger, first, view) = (carry.finger, carry.first, carry.view)
            let (high, low) = (month == nil ? view.minY + 36 - finger.y : 0, finger.y - (view.maxY - 70))
            let speed: CGFloat =
                high > 0 && finger.y < first.y - 8 ? -min(high, 50) : low > 0 && finger.y > first.y + 8 ? min(low, 50) : 0
            guard speed != 0 else { return }
            let most = max(0, carry.canvas + carry.offset - view.minY + layout.height - view.height)
            let to = max(0, min(most, carry.offset + speed / 8))
            if abs(to - carry.offset) > 0.1 { position.scrollTo(y: to) }
        }
    }
#endif
