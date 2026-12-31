#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// iPhone 的第一屏：接下来是什么，和一整周。
    struct PhoneWeekPage: View {
        @Bindable var desk: Desk
        @Environment(\.accessibilityReduceMotion) private var isStill
        @ScaledMetric(relativeTo: .body) private var body17: CGFloat = 17

        /// 自己打开的那天。没有的话，这一周打开今天，别的周打开周一。
        @State private var opened: Int?
        /// 今天已过的有没有露出来。
        @State private var isEarlyShown = false
        @State private var detail: DayItem?
        /// 细节关掉以后再做的事。
        @State private var afterDetail: (() -> Void)?
        @State private var position = ScrollPosition()
        @State private var carry = Carry()
        @State private var headlineHeight: CGFloat = 97

        private var model: CalendarModel { desk.model }
        private var home: Int { model.isThisWeek ? desk.today : 0 }
        private var isUndoable: Bool { desk.toast?.next != nil }

        var body: some View {
            // 比默认小的字不跟着缩：半小时的块已经是 13 点。最大到 2.4 倍，约是辅助功能的第三档。
            let scale = min(2.4, max(1, body17 / 17))
            GeometryReader { geo in
                let safe = geo.safeAreaInsets
                let screen = CGSize(width: geo.size.width, height: geo.size.height + safe.top + safe.bottom)
                let (top, bottom) = (max(20, safe.top - 4), max(16, safe.bottom))
                let layout = RowLayout(
                    .init(
                        items: desk.items, now: desk.now, open: opened ?? home, isEarlyShown: isEarlyShown, width: screen.width,
                        room: screen.height - top - headlineHeight - 9 - bottom, safe: bottom, scale: scale, pinned: desk.pinned))
                ZStack(alignment: .topLeading) {
                    Color.paper
                    VStack(alignment: .leading, spacing: 0) {
                        if !layout.isRoomy { headline(scale, screen.width).padding(.top, top) }
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                if layout.isRoomy { headline(scale, screen.width).padding(.top, top) }
                                WeekCanvas(
                                    desk: desk, layout: layout, carry: carry, isEarlyShown: isEarlyShown, home: home, tap: tap
                                ) { item in
                                    if !carry.isBusy { detail = item }
                                }
                                .onGeometryChange(for: CGFloat.self) {
                                    $0.frame(in: .global).minY
                                } action: {
                                    carry.canvas = $0
                                    carry.follow(layout)
                                }
                                .gesture(HoldToDrag { hold($0, layout) })
                                // 空在滚动的里面：0:00 的钟点有一半画在最上沿的外面，不会被切掉。
                                .padding(.top, layout.isRoomy ? 0 : 9)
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
                        .gesture(Swipe(direction: .left) { step(1) })
                        .gesture(Swipe(direction: .right) { step(-1) })
                    }
                    Lifted(desk: desk, carry: carry, layout: layout, screen: screen)
                    bottomBar(scale, bottom).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea()
                .onChange(of: opened) { show(layout.rows[opened ?? home].frame) }
                .onChange(of: desk.target) { reveal(layout) }
            }
            .onChange(of: model.week) {
                (opened, isEarlyShown, detail) = (nil, false, nil)
                position.scrollTo(edge: .top)
            }
            .background { ShakeToUndo(desk: desk, isActive: !isCovered) }
            .sheet(item: $detail, onDismiss: finishDetail) { PhoneDetail(desk: desk, item: $0, after: $afterDetail) }
            .sheet(isPresented: $desk.isAsking) { AskSheet(desk: desk) }
            // 拿起、每跨一格、放下。
            .sensoryFeedback(.impact(weight: .medium), trigger: carry.block != nil) { _, new in new }
            .sensoryFeedback(.selection, trigger: carry.to) { old, new in old != nil && new != nil }
            .sensoryFeedback(.impact(weight: .light), trigger: carry.drops)
        }

        private var isCovered: Bool { detail != nil || desk.isAsking || desk.editing != nil }

        private func finishDetail() {
            let next = afterDetail
            afterDetail = nil
            next?()
        }

        // MARK: 接下来：唯一的大字

        private func headline(_ scale: CGFloat, _ width: CGFloat) -> some View {
            let headline = Headline(desk)
            // 大字本来就大，跟着放大到 1.5 倍为止。
            let big = min(1.5, scale)
            let isLong = headline.name.count > 10
            let (size, line) = ((isLong ? 26 : 30) * big, (isLong ? 33 : 37) * big)
            // 按词断行；宋体自带的行距太大，所以一行一行放。
            let room = width - 2 * RowLayout.margin
            let all = Words.rows(headline.name, size, room, .byWord)
            let rows = scale > 1.2 ? all : Words.cut(all, to: 2, size, room)
            return Button {
                if let item = headline.item { desk.go(to: item) } else { Task { await model.showToday() } }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if !headline.when.isEmpty {
                        Text(headline.when).foregroundStyle(Color.nowRed).fixedSize().frame(height: line)
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { Text($1).fixedSize().frame(height: line) }
                    if !headline.detail.isEmpty {
                        Text(headline.detail)
                            .font(.system(size: 15 * scale)).monospacedDigit().foregroundStyle(Color.soft)
                            .lineLimit(scale > 1.2 ? nil : 1).frame(minHeight: 19 * scale).padding(.top, 4)
                    }
                }
                .font(.song(size, bold: true))
                .foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowLayout.margin)
            }
            .buttonStyle(Bare())
            .overlay(alignment: .topTrailing) {
                if desk.isSample {
                    Text("虚构数据").font(.system(size: 11)).foregroundStyle(Color.soft).padding(.trailing, RowLayout.margin).padding(
                        .top, 14
                    )
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .disabled(!headline.isEnabled)
            .accessibilityLabel(headline.spoken)
            .accessibilityIdentifier("next")
            .accessibilityAction(named: "上一周") { step(-1) }
            .accessibilityAction(named: "下一周") { step(1) }
            .gesture(Swipe(direction: .left) { step(1) })
            .gesture(Swipe(direction: .right) { step(-1) })
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                headlineHeight = $0
            }
        }

        // MARK: 底下：短提示和加号

        private func bottomBar(_ scale: CGFloat, _ bottom: CGFloat) -> some View {
            HStack(spacing: 12) {
                if let toast = desk.toast {
                    HStack(spacing: 0) {
                        Text(toast.text).lineLimit(scale > 1.2 || toast.next == nil ? 3 : 1).truncationMode(.middle)
                            .padding(.vertical, 12).padding(.trailing, toast.next == nil ? 20 : 0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("toast")
                        if let next = toast.next {
                            Button(next == .undo ? "撤销" : "重做") { Task { await next == .undo ? desk.undo() : desk.redo() } }
                                .fontWeight(.semibold).padding(.horizontal, 20).frame(minHeight: 48).contentShape(.rect)
                                .buttonStyle(Bare())
                        }
                    }
                    .font(.system(size: 15 * min(1.6, scale)))
                    .foregroundStyle(Color.ink)
                    .padding(.leading, 20)
                    .background(Color.float, in: .rect(cornerRadius: 24))
                    .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.line, lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
                    .transition(.opacity)
                } else {
                    Spacer(minLength: 0)
                }
                Button {
                    desk.isAsking = true
                } label: {
                    Image(systemName: "plus").font(.system(size: 22, weight: .regular)).foregroundStyle(Color.ink).frame(
                        width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                // 按钮不跟着字变；大字时按住，系统会放大显示。
                .dynamicTypeSize(.large)
                .accessibilityShowsLargeContentViewer { Label("新建日程", systemImage: "plus") }
                .accessibilityLabel("新建日程")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, bottom + 2)
            .opacity(carry.block == nil ? 1 : 0)
        }

        // MARK: 看哪里

        /// 点日期：打开那天；再点一下回到今天。今天的话，露出或收起已过的。
        private func tap(_ day: Int) {
            guard !carry.isBusy else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.35)) {
                if day != opened ?? home {
                    (opened, isEarlyShown) = (day, false)
                } else if day == home, model.isThisWeek {
                    isEarlyShown.toggle()
                } else {
                    opened = nil
                }
            }
        }

        private func step(_ weeks: Int) {
            guard carry.block == nil else { return }
            carry.rest()
            Task { await model.step(weeks: weeks) }
        }

        private func reveal(_ layout: RowLayout) {
            guard let target = desk.target else { return }
            if target.isOpening { detail = desk.item(target.id) }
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

        private func hold(_ touch: HoldToDrag.Touch, _ layout: RowLayout) {
            switch touch {
            case .began(let point):
                carry.rest()
                guard let block = layout.block(at: CGPoint(x: point.x, y: point.y - carry.canvas)), desk.canMove(block.item)
                else { return }
                desk.hush()
                carry.lift(block, at: point) { scrollAtEdge(layout) }
            case .moved(let point): carry.move(to: point, layout)
            case .ended: finish(isKept: true)
            case .cancelled: finish(isKept: false)
            }
        }

        private func finish(isKept: Bool) {
            guard let item = carry.block?.item else { return }
            withAnimation(isStill ? nil : .smooth(duration: 0.25)) {
                if let start = carry.letGo(), isKept { desk.drop(item, at: start) }
            }
        }

        /// 手指到了屏幕上下边：慢慢滚，越靠边越快。只在往那边拖的时候滚，免得刚拿起靠边的块就跑。
        private func scrollAtEdge(_ layout: RowLayout) {
            guard carry.to != nil else { return }
            let (finger, first, view) = (carry.finger, carry.first, carry.view)
            let (high, low) = (view.minY + 36 - finger.y, finger.y - (view.maxY - 70))
            let speed: CGFloat =
                high > 0 && finger.y < first.y - 8 ? -min(high, 50) : low > 0 && finger.y > first.y + 8 ? min(low, 50) : 0
            guard speed != 0 else { return }
            let most = max(0, carry.canvas + carry.offset - view.minY + layout.height - view.height)
            let to = max(0, min(most, carry.offset + speed / 8))
            if abs(to - carry.offset) > 0.1 { position.scrollTo(y: to) }
        }
    }
#endif
