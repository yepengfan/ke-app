#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// iPhone 的画面。大字和底下的按钮，周和月都在同一个位置；中间是一整周，或者上半整月、下半选中的那天。
    struct PhonePage: View {
        @Bindable var desk: Desk
        @Environment(\.accessibilityReduceMotion) private var isStill
        @ScaledMetric(relativeTo: .body) private var body17: CGFloat = 17

        /// 今天已过的有没有露出来。
        @State private var isEarlyShown = false
        @State private var detail: DayItem?
        /// 细节关掉以后再做的事。
        @State private var afterDetail: (() -> Void)?
        @State private var carry = Carry()
        @State private var headlineHeight: CGFloat = 97

        private var model: CalendarModel { desk.model }
        private var chosen: Int { model.ruler.monday.days(to: model.chosen) }

        var body: some View {
            // 比默认小的字不跟着缩：半小时的块已经是 13 点。最大到 2.4 倍，约是辅助功能的第三档。
            let scale = min(2.4, max(1, body17 / 17))
            GeometryReader { geo in
                let safe = geo.safeAreaInsets
                let paper = Paper(
                    size: CGSize(width: geo.size.width, height: geo.size.height + safe.top + safe.bottom),
                    top: max(20, safe.top - 4), bottom: max(16, safe.bottom), scale: scale)
                ZStack(alignment: .topLeading) {
                    Color.paper
                    Group {
                        switch model.page {
                        case .day, .week: week(paper)
                        case .month(let month): self.month(month, paper)
                        }
                    }
                    // 左右划换一周、换一个月，整页都算。
                    .gesture(Swipe(direction: .left) { swipe(1, $0) })
                    .gesture(Swipe(direction: .right) { swipe(-1, $0) })
                    PhoneBar(desk: desk, scale: scale, bottom: paper.bottom, isHidden: carry.block != nil)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea()
            }
            .onChange(of: model.page) { (isEarlyShown, detail) = (false, nil) }
            .onChange(of: model.chosen) { isEarlyShown = false }
            .background { ShakeToUndo(desk: desk, isActive: !isCovered) }
            .sheet(item: $detail, onDismiss: finishDetail) { PhoneDetail(desk: desk, item: $0, after: $afterDetail) }
            .sheet(isPresented: $desk.isAsking) { AskSheet(desk: desk) }
            // 拿起、每跨一格、放下。
            .sensoryFeedback(.impact(weight: .medium), trigger: carry.block != nil) { _, new in new }
            .sensoryFeedback(.selection, trigger: carry.to) { old, new in old != nil && new != nil }
            .sensoryFeedback(.impact(weight: .light), trigger: carry.drops)
        }

        /// 一整块屏幕，和上下要让开的地方。
        private struct Paper {
            let size: CGSize
            let top: CGFloat
            let bottom: CGFloat
            let scale: CGFloat
        }

        private var isCovered: Bool { detail != nil || desk.isAsking || desk.editing != nil }

        private func finishDetail() {
            let next = afterDetail
            afterDetail = nil
            next?()
        }

        // MARK: 一整周

        @ViewBuilder private func week(_ paper: Paper) -> some View {
            let layout = RowLayout(
                .init(
                    items: desk.items, now: desk.now, open: chosen, isEarlyShown: isEarlyShown, width: paper.size.width,
                    room: paper.size.height - paper.top - headlineHeight - 9 - paper.bottom, safe: paper.bottom,
                    scale: paper.scale, pinned: desk.pinned))
            VStack(alignment: .leading, spacing: 0) {
                if !layout.isRoomy { headline(paper.scale, paper) }
                DayScroller(
                    desk: desk, carry: carry, layout: layout, isEarlyShown: isEarlyShown, home: model.isHome ? desk.today : 0,
                    tap: tapRow, show: show
                ) {
                    if layout.isRoomy { headline(paper.scale, paper) }
                }
            }
            Lifted(desk: desk, carry: carry, layout: layout, screen: paper.size)
        }

        /// 点日期：打开那天；再点一下回到今天。今天的话，露出或收起已过的。
        private func tapRow(_ day: Int) {
            guard !carry.isBusy else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.35)) {
                if day != chosen {
                    model.pick(model.ruler.day(day))
                } else if day == desk.today {
                    isEarlyShown.toggle()
                } else {
                    model.pick(nil)
                }
            }
        }

        // MARK: 上半整月，下半那天

        @ViewBuilder private func month(_ month: Month, _ paper: Paper) -> some View {
            // 上半不滚动，字最多放大到 1.25 倍。
            let scale = min(1.25, paper.scale)
            let weekdays = 20 * scale
            let above = paper.top + headlineHeight + 9 + weekdays
            // 下半至少留 200，看得到选中那天的几件事。
            let room = min(paper.size.height - above - 200, paper.size.height * 0.6 - above + 92)
            let grid = NarrowMonthLayout(
                desk.items, weeks: month.weeks.count, now: desk.now, width: paper.size.width, room: room, scale: scale)
            let layout = RowLayout(
                only: .init(
                    items: desk.items, now: desk.now, open: chosen, isEarlyShown: isEarlyShown, width: paper.size.width,
                    room: paper.size.height - above - grid.height - 1, safe: paper.bottom, scale: paper.scale))
            VStack(alignment: .leading, spacing: 0) {
                headline(scale, paper).padding(.bottom, 9)
                PhoneWeekdays(scale: scale, width: paper.size.width).frame(height: weekdays, alignment: .top)
                PhoneMonthGrid(desk: desk, carry: carry, month: month, layout: grid, chosen: chosen, tap: tapCell)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .global)
                    } action: {
                        carry.month = $0
                    }
                Color.line.frame(height: 1).accessibilityHidden(true)
                DayScroller(
                    desk: desk, carry: carry, layout: layout, month: grid, isEarlyShown: isEarlyShown, home: chosen,
                    tap: tapDay, show: show
                ) { EmptyView() }
            }
            Lifted(desk: desk, carry: carry, layout: layout, screen: paper.size, isMonth: true)
        }

        /// 点月历里的一天，换下半的内容。再点一下今天，和点下半的日期一样。
        private func tapCell(_ day: Int) {
            guard !carry.isBusy else { return }
            if day == chosen { tapDay(day) } else { model.pick(model.ruler.day(day)) }
        }

        /// 点下半的日期：今天的话，露出或收起已过的。
        private func tapDay(_ day: Int) {
            guard !carry.isBusy, day == desk.today else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.35)) { isEarlyShown.toggle() }
        }

        // MARK: 共用

        private func headline(_ scale: CGFloat, _ paper: Paper) -> some View {
            PhoneHeadline(desk: desk, scale: scale, width: paper.size.width, act: tapHeadline)
                .accessibilityActions {
                    let isMonth = model.page.kind == .month
                    Button(isMonth ? "上个月" : "上一周") { step(-1) }
                    Button(isMonth ? "下个月" : "下一周") { step(1) }
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    headlineHeight = $0
                }
                .padding(.top, paper.top)
        }

        private func tapHeadline(_ item: DayItem?) {
            guard !carry.isBusy else { return }
            if let item {
                // 月视图说的往往是很后面的事：直接看细节，不翻走。
                if model.page.kind == .month { detail = model.ruler.item(item.event) } else { desk.go(to: item) }
            } else {
                Task { await model.showToday() }
            }
        }

        private func show(_ item: DayItem) { if !carry.isBusy { detail = item } }

        /// 手指划过的按钮，抬手时不能再算点了一下。
        private func swipe(_ pages: Int, _ touch: UITouch?) {
            guard carry.block == nil else { return }
            carry.rest(after: touch)
            step(pages)
        }
        private func step(_ pages: Int) { Task { await model.step(pages) } }
    }
#endif
