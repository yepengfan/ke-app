#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 当天：时间轴占满，0 点到 24 点都能滚到。左右划换一天，钟点不动。
    struct PhoneDay: View {
        let desk: Desk
        let scale: CGFloat
        let show: (DayItem) -> Void

        @Environment(\.accessibilityReduceMotion) private var isCalm
        @State private var position = ScrollPosition()
        @State private var carry = Carry()
        /// 全天的事，是不是都露出来了。
        @State private var isUnfolded = false

        private var model: CalendarModel { desk.model }
        private var index: Int { model.page.days.lowerBound }
        private var motion: Animation? { isCalm ? nil : .smooth(duration: 0.35) }

        var body: some View {
            GeometryReader { geo in
                let width = geo.size.width
                let plan = plan(model.page, width)
                page(plan, width, geo.safeAreaInsets.bottom)
                    .overlay(alignment: .topLeading) {
                        Lifted(desk: desk, carry: carry, plan: plan, origin: geo.frame(in: .global).origin, width: width)
                    }
                    .onAppear { arrive(plan) }
                    .onChange(of: desk.homing) { withAnimation(motion) { position.scrollTo(y: home) } }
                    .onChange(of: model.page) { isUnfolded = false }
                    .onChange(of: desk.target) { Task { reveal(width) } }
                    .onChange(of: desk.sketch == nil) { showDraft(width) }
            }
            // 拿起、每跨一格、放下。
            .sensoryFeedback(.impact(weight: .medium), trigger: carry.lift != nil) { _, new in new }
            .sensoryFeedback(.selection, trigger: carry.lift?.span) { old, new in old != nil && new != nil }
            .sensoryFeedback(.selection, trigger: desk.sketch?.span) { old, new in old != nil && new != nil }
            .sensoryFeedback(.impact(weight: .light), trigger: carry.drops)
        }

        private func page(_ plan: PhoneDayLayout, _ width: CGFloat, _ safe: CGFloat) -> some View {
            VStack(spacing: 0) {
                PhoneTop(desk: desk, scale: scale, width: width, show: tap)
                DayStrip(desk: desk, carry: carry, scale: scale, width: width, gutter: plan.gutter, choose: choose)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .global)
                    } action: {
                        carry.strip = $0
                    }
                ScrollView { canvas(plan, width) }
                    .scrollIndicators(.hidden)
                    .scrollPosition($position)
                    .scrollDisabled(carry.lift != nil)
                    .scrollDismissesKeyboard(.interactively)
                    // 手指刚碰到（tracking）不算滚，不然每次点空白都会被当成按停。自己滚过去（animating）也不算。
                    .onScrollPhaseChange { old, new in
                        let rolls: Set<ScrollPhase> = [.interacting, .decelerating]
                        if rolls.contains(new) { carry.roll(true) } else if rolls.contains(old) { carry.roll(false) }
                    }
                    .safeAreaInset(edge: .top, spacing: 0) {
                        allDay(plan, width)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.frame(in: .global).maxY
                            } action: {
                                carry.top = $0
                            }
                    }
                    .safeAreaBar(edge: .bottom, spacing: 0) { foot(safe, width) }
            }
        }

        private func canvas(_ plan: PhoneDayLayout, _ width: CGFloat) -> some View {
            let (page, chosen) = (model.page, model.chosen)
            let number = Numbered.day(chosen)
            return ZStack(alignment: .topLeading) {
                HourLines(plan: plan, width: width)
                Pager(current: number, width: width, isStill: carry.lift != nil || desk.sketch != nil) {
                    desk.turn($0 - number, from: page, on: chosen)
                } page: { index in
                    let page = index == number ? page : .day(Numbered.day(index))
                    DayColumn(
                        desk: desk, carry: carry, plan: index == number ? plan : self.plan(page, width), now: desk.now(on: page),
                        isCurrent: index == number, tap: tap, point: point)
                }
                Gutter(plan: plan, now: desk.now)
            }
            .frame(width: width, height: plan.height, alignment: .topLeading)
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minY
            } action: {
                carry.canvas = $0
                follow(plan)
            }
            .gesture(HoldToDrag { hold($0, plan, width) })
            .gesture(PullDraft(isNear: { isNear($0, plan) }) { pull($0, plan, width) })
        }

        /// 平常是切换和加号；有草稿时换成贴着键盘的那条。
        private func foot(_ safe: CGFloat, _ width: CGFloat) -> some View {
            Group {
                if desk.sketch != nil {
                    DraftBar(desk: desk)
                } else {
                    PhoneBar(desk: desk, scale: scale, safe: safe, isHidden: carry.lift != nil)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minY
            } action: {
                carry.bottom = $0
                if desk.sketch != nil { Task { showDraft(width) } }
            }
        }

        private func plan(_ page: Page, _ width: CGFloat) -> PhoneDayLayout {
            PhoneDayLayout(
                desk.drawn(on: page), on: page.days.lowerBound, now: desk.now(on: page), screen: width, scale: scale)
        }

        // MARK: 全天

        private func strips(_ width: CGFloat) -> PhoneDayLayout.AllDay {
            PhoneDayLayout.allDay(desk.items, on: index, screen: width, scale: scale, isUnfolded: isUnfolded)
        }

        /// 全天和跨天的。最多占两行，多出来的收着。
        private func allDay(_ plan: PhoneDayLayout, _ width: CGFloat) -> some View {
            let strips = strips(width)
            let big = min(1.5, scale)
            return VStack(alignment: .leading, spacing: 0) {
                if let first = strips.blocks.first {
                    ZStack(alignment: .topLeading) {
                        Text("全天").font(.system(size: 12 * big)).foregroundStyle(Color.soft).fixedSize()
                            .frame(width: plan.gutter - 8, height: first.frame.height, alignment: .trailing)
                            .offset(y: first.frame.minY).accessibilityHidden(true)
                        ForEach(strips.blocks) { block in
                            PhoneBlock(desk: desk, block: block, isFaded: carry.lift?.item.id == block.item.id, tap: tap)
                                .offset(x: block.frame.minX, y: block.frame.minY)
                        }
                    }
                    .frame(width: width, height: strips.height, alignment: .topLeading)
                    .contentShape(.rect)
                    .gesture(HoldToDrag { hold($0, plan, width) })
                    if strips.isFoldable { fold(strips.rest, plan, width, big) }
                    Color.clear.frame(height: 4)
                }
                Color.line.frame(height: 0.5)
            }
            .background(Color.paper)
        }

        private func fold(_ rest: Int, _ plan: PhoneDayLayout, _ width: CGFloat, _ big: CGFloat) -> some View {
            Button {
                withAnimation(isCalm ? nil : .smooth(duration: 0.25)) { isUnfolded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(isUnfolded ? "收起" : "还有 \(String(rest)) 件全天的")
                    Image(systemName: isUnfolded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10 * big, weight: .semibold))
                }
                .font(.system(size: 13 * big)).foregroundStyle(Color.soft)
                .padding(.leading, 12).frame(width: width - plan.gutter, height: 28 * big, alignment: .leading)
            }
            .buttonStyle(Bare())
            .padding(.leading, plan.gutter)
            .accessibilityIdentifier("more-all-day")
            // 顺序和时间轴上的一起排，不然旁白点这里会点到底下滚过去的空白。
            .accessibilitySortPriority(-Double(index * DayRuler.day))
        }

        // MARK: 点

        /// 有草稿时，点哪里都是先写完它。
        private func tap(_ item: DayItem) {
            guard !carry.isBusy else { return }
            if desk.sketch == nil { show(item) } else { endDraft() }
        }
        private func point(at slot: Int) {
            guard !carry.isBusy else { return }
            if desk.sketch == nil { desk.begin(Placement.gap(at: slot, among: desk.items)) } else { endDraft() }
        }
        private func endDraft() { withAnimation(motion) { _ = desk.endSketch() } }

        private func choose(_ day: CalendarDay) {
            guard !carry.isBusy else { return }
            if day != model.chosen { desk.visit(day) } else if day == model.today { desk.showToday() }
        }

        // MARK: 滚到哪里

        private var hour: CGFloat { PhoneDayLayout.hour(scale) }
        private func y(_ minutes: Int) -> CGFloat { PhoneDayLayout.pad + CGFloat(minutes) / 60 * hour }
        /// 现在，上面留不到一小时，看得到刚过去的。
        private var home: CGFloat { max(0, y(desk.now - desk.today * DayRuler.day - 50)) }

        /// 打开，或者从周、月过来：今天停在现在附近，别的日子停在第一件事前面，最晚从 8:30 看起。
        private func arrive(_ plan: PhoneDayLayout) {
            if let sketch = desk.sketch { return position.scrollTo(y: max(0, y(sketch.span.lowerBound - 30))) }
            if model.isHome { return position.scrollTo(y: home) }
            let first = plan.blocks.map { max(0, $0.item.start - index * DayRuler.day) }.min() ?? .max
            position.scrollTo(y: max(0, y(min(first, 9 * 60) - 30)))
        }

        /// 内容从屏幕哪里开始，就知道滚了多少。
        private var offset: CGFloat { carry.top - carry.canvas }

        /// 内容里的一段，完全看得见就不动。
        private func show(_ frame: CGRect) {
            let (high, low) = (frame.minY + carry.canvas - 12, frame.maxY + carry.canvas + 12)
            let by =
                high < carry.top
                ? high - carry.top : low > carry.bottom ? min(low - carry.bottom, high - carry.top) : 0
            if abs(by) > 1 { withAnimation(motion) { position.scrollTo(y: max(0, offset + by)) } }
        }

        private func showDraft(_ width: CGFloat) {
            guard carry.draft == nil, let block = plan(model.page, width).blocks.first(where: { $0.item.id == .sketch }) else {
                return
            }
            show(block.frame)
        }

        /// 刚改过的那件要看得见。
        private func reveal(_ width: CGFloat) {
            guard let id = desk.target?.id else { return }
            if let block = plan(model.page, width).blocks.first(where: { $0.item.id == id }) {
                show(block.frame)
            } else if desk.item(id) != nil, !strips(width).blocks.contains(where: { $0.item.id == id }) {
                withAnimation(isCalm ? nil : .smooth(duration: 0.25)) { isUnfolded = true }
            }
        }

        /// 手指到了上下边：慢慢滚。
        private func scrollAtEdge(_ plan: PhoneDayLayout) {
            let isOnAxis = carry.lift.map { $0.isMoved && $0.over == nil && !$0.item.isStrip } ?? (carry.draft != nil)
            guard isOnAxis else { return }
            let most = max(0, plan.height - (carry.bottom - carry.top))
            let to = max(0, min(most, offset + carry.push))
            if abs(to - offset) > 0.1 { position.scrollTo(y: to) }
        }

        // MARK: 按住再拖已有的

        private func hold(_ touch: Touch, _ plan: PhoneDayLayout, _ width: CGFloat) {
            switch touch {
            case .began(let point):
                guard desk.sketch == nil, let block = block(at: point, plan, width), !block.item.id.isUnsaved else { return }
                carry.refuse()
                guard desk.canMove(block.item) else { return }
                desk.hush()
                // Until it is dropped the page does not change under it.
                desk.hold(block.item, at: block.item.start..<block.item.end)
                carry.pick(block, at: point) { scrollAtEdge(plan) }
            case .moved(let point):
                guard carry.lift != nil else { return }
                carry.move(to: point)
                follow(plan)
            case .ended: finish(isKept: true)
            case .cancelled: finish(isKept: false)
            }
        }
        private func block(at point: CGPoint, _ plan: PhoneDayLayout, _ width: CGFloat) -> PhoneDayLayout.Block? {
            if point.y >= carry.top { return plan.block(at: carry.inside(point)) }
            let point = CGPoint(x: point.x, y: point.y - carry.strip.maxY)
            return strips(width).blocks.first { $0.frame.contains(point) }
        }

        /// 在上面的某一天上：换到那天，几点不变。在时间轴上：上下就是时间。手抖不算拖。
        private func follow(_ plan: PhoneDayLayout) {
            guard let finger = carry.finger else { return }
            if let (old, part) = carry.draft {
                return withAnimation(isCalm ? nil : .smooth(duration: 0.15)) {
                    desk.drag(old, part, minutes: plan.minutes(carry.distance))
                }
            }
            guard let lift = carry.lift else { return }
            if finger.y < carry.strip.maxY {
                let day = DayStrip.weekday(at: finger.x, gutter: plan.gutter, width: carry.strip.width)
                carry.aim(at: lift.item.span(dragging: .whole, days: day - plan.day, within: nil), over: day)
            } else if lift.isMoved || abs(carry.distance) >= 5 {
                let minutes = plan.minutes(carry.distance)
                carry.aim(at: lift.item.span(draggedOn: plan.day, minutes: minutes), over: nil)
            }
        }
        private func finish(isKept: Bool) {
            let isLifted = carry.lift != nil
            withAnimation(isCalm ? nil : .smooth(duration: 0.25)) {
                if let done = carry.letGo(isKept: isKept) {
                    desk.drop(done.item, at: done.span)
                } else if isLifted {
                    desk.letGo()
                }
            }
        }

        // MARK: 拖草稿

        private func draft(_ plan: PhoneDayLayout) -> CGRect? { plan.blocks.first { $0.item.id == .sketch }?.frame }

        private func isNear(_ point: CGPoint, _ plan: PhoneDayLayout) -> Bool {
            let point = carry.inside(point)
            return draft(plan)?.insetBy(dx: 0, dy: -DraftBlock.reach).contains(point) ?? false
        }
        private func pull(_ touch: Touch, _ plan: PhoneDayLayout, _ width: CGFloat) {
            switch touch {
            case .began(let point):
                guard let old = desk.sketch, let frame = draft(plan) else { return }
                let (y, edge) = (carry.inside(point).y, min(12, frame.height / 6))
                let part: Placement.Part = y < frame.minY + edge ? .top : y > frame.maxY - edge ? .bottom : .whole
                carry.pull(old, part, at: point) { scrollAtEdge(plan) }
            case .moved(let point):
                guard carry.draft != nil else { return }
                carry.move(to: point)
                follow(plan)
            case .ended, .cancelled:
                carry.stop()
                showDraft(width)
            }
        }
    }

    // MARK: - 时间轴

    /// 小时的线不跟着换天动。
    private struct HourLines: View {
        let plan: PhoneDayLayout
        let width: CGFloat

        var body: some View {
            ZStack(alignment: .topLeading) {
                ForEach(0..<25, id: \.self) { hour in
                    Color.line.frame(width: width - plan.gutter, height: hour % 24 == 0 ? 1 : 0.5)
                        .offset(x: plan.gutter, y: plan.y(plan.day * DayRuler.day + hour * 60) - 0.5)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// 左边的几点。今天多一个红的“现在”。
    private struct Gutter: View {
        let plan: PhoneDayLayout
        let now: Int

        var body: some View {
            let size = 12 * min(1.5, plan.scale)
            let isToday = DayRuler.dayIndex(now) == plan.day
            ZStack(alignment: .topTrailing) {
                Color.paper
                ForEach(0..<25, id: \.self) { hour in
                    let y = plan.y(plan.day * DayRuler.day + hour * 60)
                    if !isToday || abs(y - plan.y(now)) > size * 1.2 {
                        label("\(hour):00", y, size).foregroundStyle(Color.soft)
                    }
                }
                if isToday { label(Say.clock(now), plan.y(now), size).fontWeight(.semibold).foregroundStyle(Color.nowRed) }
            }
            .frame(width: plan.gutter, height: plan.height, alignment: .topTrailing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        private func label(_ text: String, _ y: CGFloat, _ size: CGFloat) -> some View {
            Text(verbatim: text).font(.system(size: size)).monospacedDigit().fixedSize().frame(height: 20).padding(.trailing, 8)
                .offset(y: y - 10)
        }
    }

    /// 一天的日程。空着的每个半小时都是一个真正的按钮，点一下就在那里新建。
    private struct DayColumn: View {
        let desk: Desk
        let carry: Carry
        let plan: PhoneDayLayout
        /// 按这一页的尺子算的现在。
        let now: Int
        /// 旁边两天只在划的时候看得见，只画不能点。
        let isCurrent: Bool
        let tap: (DayItem) -> Void
        let point: (Int) -> Void
        @Environment(\.accessibilityReduceMotion) private var isCalm

        var body: some View {
            ZStack(alignment: .topLeading) {
                if isCurrent {
                    ForEach(0..<DayRuler.day / Placement.slot, id: \.self) {
                        slot(plan.day * DayRuler.day + $0 * Placement.slot)
                    }
                }
                // 换天时看得出两天的分界。
                Color.line.frame(width: 1, height: plan.height).allowsHitTesting(false).accessibilityHidden(true)
                ForEach(plan.blocks.filter { $0.item.id != .sketch }) { block in
                    face(block).offset(x: block.frame.minX, y: block.frame.minY)
                        // A new one is there at once: it takes the place of what was written.
                        .transition(
                            block.item.id == .saving ? .identity : .asymmetric(insertion: .identity, removal: .opacity))
                }
                ForEach(Array(plan.nowLine.enumerated()), id: \.offset) { _, line in
                    Color.nowRed.frame(width: line.width, height: line.height).offset(x: line.minX, y: line.minY)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                if isCurrent, let block = plan.blocks.first(where: { $0.item.id == .sketch }) {
                    DraftBlock(desk: desk, block: block).offset(x: block.frame.minX, y: block.frame.minY)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(isCalm ? nil : .smooth(duration: 0.25), value: plan.blocks)
        }

        @ViewBuilder private func face(_ block: PhoneDayLayout.Block) -> some View {
            if isCurrent {
                PhoneBlock(desk: desk, block: block, isFaded: carry.lift?.item.id == block.item.id, tap: tap)
            } else {
                let isPast = block.item.isPast(at: now)
                PhoneBlockFace(block: block, tone: isPast ? .past : desk.tone(block.item), isPast: isPast)
            }
        }

        private func slot(_ start: Int) -> some View {
            Button {
                point(start)
            } label: {
                Color.clear.frame(width: plan.width, height: plan.hour / 2).contentShape(.rect)
            }
            .buttonStyle(Bare())
            .offset(x: plan.gutter, y: plan.y(start))
            .accessibilityLabel("\(Say.clock(start))，空着")
            .accessibilityHint("在这里新建日程")
            .accessibilityIdentifier("slot-\(Say.clock(start))")
            .accessibilityHidden(!Placement.isFree(start, among: plan.blocks.map(\.item)))
            .accessibilitySortPriority(-Double(start))
        }
    }
#endif
