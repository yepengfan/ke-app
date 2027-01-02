#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 时间等距，一列一天：一周是七列，当天是一列宽的加上旁注。线是画的，每一件日程、每个空着的半小时都是真正的按钮。
    /// 拖动、拉长短、画出新的一段都在这里认。
    struct TimeGrid: View {
        let desk: Desk
        let lanes: Lanes

        @Environment(\.accessibilityReduceMotion) private var isCalm
        @State private var position = ScrollPosition()
        @State private var seen = CGRect.zero
        @State private var press: Press?

        private typealias Block = ColumnLayout.Block

        /// 按下去拖的是什么。
        private struct Press {
            /// nothing: a place that cannot be dragged, or esc was pressed.
            enum What { case nothing, blank, event(DayItem, Placement.Part), sketch(Sketch, Placement.Part) }
            var what: What
            let from: CGPoint
            /// 按下时离可见区域上边多远。
            let port: CGFloat
            /// 指针在可见区域里的位置。自动滚动时指针不动，日程也要跟着走。
            var pointer: CGPoint
            /// Where the event is now, in minutes.
            var span: Range<Int>?
        }

        private var hour: CGFloat { lanes.hour }
        private var now: Int { desk.now }
        /// 今天那一列，不在这里就是 nil。
        private var today: Int? { lanes.days.contains(desk.today) ? desk.today : nil }

        var body: some View {
            let blocks = blocks
            ScrollView {
                content(blocks).frame(width: lanes.width, height: lanes.height, alignment: .topLeading)
                    .contentShape(.rect)
                    .highPriorityGesture(dragging(blocks))
            }
            .scrollPosition($position)
            .coordinateSpace(.named("port"))
            .onScrollGeometryChange(for: CGRect.self) {
                $0.visibleRect
            } action: { old, new in
                seen = new
                if old.height <= 0, !lanes.isWide { startHere() }
                follow()
            }
            .onAppear { position.scrollTo(y: lanes.isWide ? home : morning) }
            .onChange(of: hour) { old, new in position.scrollTo(y: (seen.minY + 14) / old * new - 14) }
            .onChange(of: desk.homing) {
                withAnimation(isCalm ? nil : .smooth(duration: 0.3)) { scroll(to: lanes.isWide ? home : morning) }
            }
            .onChange(of: desk.target) { reveal() }
            .onChange(of: desk.sketch != nil && !desk.isDrawing) { _, isWriting in if isWriting { showSketch() } }
            .onChange(of: desk.held == nil && desk.sketch == nil) { _, isFree in if isFree { press?.what = .nothing } }
            .task(id: edge) {
                guard edge != 0 else { return }
                while !Task.isCancelled {
                    position.scrollTo(y: min(max(seen.minY + CGFloat(edge) * 8, 0), lanes.height - seen.height))
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            .overlay(alignment: .topLeading) { if desk.held == nil, !desk.isDrawing { hints(blocks) } }
            .clipped()
        }

        private var blocks: [Block] { ColumnLayout.blocks(desk.drawn, in: lanes, now: now, moving: desk.held?.id) }

        // MARK: 拖动

        private func dragging(_ blocks: [Block]) -> some Gesture {
            DragGesture(minimumDistance: 4, coordinateSpace: .named("port"))
                .onChanged { value in
                    if press == nil { press = begin(value, blocks) }
                    press?.pointer = value.location
                    follow()
                }
                .onEnded { _ in
                    let done = press
                    press = nil
                    switch done?.what {
                    case .event(let item, _): if let span = done?.span { desk.drop(item, at: span) }
                    case .blank: desk.endDrawing()
                    case .sketch, .nothing, nil: break
                    }
                }
        }

        private func begin(_ value: DragGesture.Value, _ blocks: [Block]) -> Press {
            let from = CGPoint(x: value.startLocation.x, y: value.startLocation.y + seen.minY)
            var press = Press(what: .nothing, from: from, port: value.startLocation.y, pointer: value.location)
            guard desk.held == nil, desk.saving == nil, !desk.isAsking else { return press }
            let hits = blocks.filter { $0.frame.contains(from) && $0.item.id != .preview }
            // 正在写的那块画在最上面，先认它。
            if let block = hits.first(where: { $0.item.id == .sketch }), let sketch = desk.sketch {
                press.what = .sketch(sketch, Edges.part(of: block, at: from.y))
            } else if let block = hits.last {
                guard desk.endSketch(), desk.canMove(block.item) else { return press }
                let item = block.item
                desk.open = nil
                desk.hold(item, at: item.start..<item.end)
                (press.what, press.span) = (.event(item, Edges.part(of: block, at: from.y)), item.start..<item.end)
            } else if from.x >= ColumnLayout.left - 8 {
                press.what = .blank
            }
            return press
        }

        private func follow() {
            guard let press else { return }
            let at = CGPoint(x: press.pointer.x, y: press.pointer.y + seen.minY)
            let minutes = lanes.minutes(at.y - press.from.y)
            switch press.what {
            case .nothing: break
            case .blank:
                let start = lanes.time(at: press.from)
                desk.draw(Placement.drawn(from: start, to: DayRuler.dayIndex(start) * DayRuler.day + lanes.minutes(at.y)))
                // There is no calendar for it, and that has been said.
                if !desk.isDrawing { self.press?.what = .nothing }
            case .event(let item, let part):
                let span =
                    lanes.isWide && part == .whole
                    ? item.span(draggedOn: lanes.days.lowerBound, minutes: minutes)
                    : item.span(dragging: part, days: days(press, at), minutes: minutes, within: 0...6)
                guard press.span != span else { return }
                self.press?.span = span
                desk.hold(item, at: span)
            case .sketch(let old, let part): desk.drag(old, part, days: days(press, at), minutes: minutes)
            }
        }
        /// 左右拖了几天。
        private func days(_ press: Press, _ at: CGPoint) -> Int {
            lanes.isWide ? 0 : Int(((at.x - press.from.x) / lanes.column).rounded())
        }

        /// 拖到上下边缘时自动滚动。
        private var edge: Int {
            guard let press else { return 0 }
            if case .nothing = press.what { return 0 }
            // 本来就贴着边的日程，往里拖时不滚。
            let y = press.pointer.y
            let (isUp, isDown) = (y < press.port - 4, y > press.port + 4)
            if isUp, y < 24, seen.minY > 0 { return -1 }
            return isDown && y > seen.height - 24 && seen.maxY < lanes.height ? 1 : 0
        }

        // MARK: 滚动

        /// 一周打开时从早上八点看起。
        private var morning: CGFloat { 8 * hour - 14 }

        /// “现在”不在画面里，就滚到现在。
        private func startHere() {
            guard let today else { return }
            let line = lanes.y(now - today * DayRuler.day)
            guard !(morning + 20...morning + max(80, seen.height - 60)).contains(line) else { return }
            Task { scroll(to: line - seen.height / 3) }
        }

        /// 当天停在现在附近，留一个半小时看得到刚过去的；别的日子停在第一件事前面，最晚从 8 点半看起。
        private var home: CGFloat {
            let day = lanes.days.lowerBound
            let midnight = day * DayRuler.day
            let timed = desk.items.timed(on: day)
            let first = timed.map(\.start).min() ?? .max
            var from = today == nil ? midnight + max(0, min(first - midnight - 30, 8 * 60 + 30)) : now - 90
            // 不把刚过去的那件拦腰切开。
            let cut = timed.filter { $0.start < from && $0.end > from - 15 && $0.start >= from - 60 }.map(\.start).min()
            from = max(midnight, cut ?? from)
            // 左边的整点也不切开。
            let top = lanes.y(from - midnight) - 14
            let line = (top / hour).rounded() * hour
            return max(0, abs(line - top) < 9 ? line - 14 : top)
        }

        private func reveal() {
            guard let target = desk.target, let block = blocks.first(where: { $0.item.id == target.id }) else { return }
            let isHidden = block.frame.minY < seen.minY || block.frame.minY + 30 > seen.maxY - Hint.height
            if isHidden { scroll(to: block.frame.minY - seen.height / 3) }
            if target.isOpening { Task { desk.open = block.id } }
        }

        /// 正在写的那块露不全就滚一点，看得到它从几点到几点。
        private func showSketch() {
            guard let frame = blocks.first(where: { $0.item.id == .sketch })?.frame.insetBy(dx: 0, dy: -12) else { return }
            if frame.minY < seen.minY {
                scroll(to: frame.minY)
            } else if frame.maxY > seen.maxY {
                scroll(to: min(frame.minY, frame.maxY - seen.height))
            }
        }

        private func scroll(to y: CGFloat) { position.scrollTo(y: min(max(0, y), lanes.height - seen.height)) }

        // MARK: 画面

        private func content(_ blocks: [Block]) -> some View {
            ZStack(alignment: .topLeading) {
                hours
                Slots(desk: desk, lanes: lanes)
                sheet(blocks).id(desk.model.page).transition(turning)
            }
        }

        /// 换天、换周时，新的一页从翻的那一边轻轻移进来。钟点和线不动。
        private var turning: AnyTransition {
            guard !isCalm, desk.turned != 0 else { return .identity }
            return .asymmetric(insertion: .offset(x: CGFloat(desk.turned) * 36).combined(with: .opacity), removal: .identity)
                .animation(.easeOut(duration: 0.2))
        }

        private func sheet(_ blocks: [Block]) -> some View {
            ZStack(alignment: .topLeading) {
                if lanes.isWide { notes(blocks) }
                ForEach(blocks.filter { $0.item.id != .sketch }) { block in
                    let isMoving = desk.held?.id == block.item.id
                    BlockButton(desk: desk, block: block, isMoving: isMoving)
                        .offset(x: block.frame.minX, y: block.frame.minY)
                        .zIndex(isMoving ? 2 : 0)
                }
                if let today { nowLine(blocks, today).zIndex(1).allowsHitTesting(false).accessibilityHidden(true) }
                if let block = blocks.first(where: { $0.item.id == .sketch }) {
                    SketchBlock(desk: desk, block: block, isWide: lanes.isWide)
                        .offset(x: block.frame.minX, y: block.frame.minY).zIndex(3)
                }
            }
            .frame(width: lanes.width, height: lanes.height, alignment: .topLeading)
        }

        private var hours: some View {
            let (marks, live) = (marks, today.map { now - $0 * DayRuler.day })
            return ZStack(alignment: .topLeading) {
                ForEach(0..<24, id: \.self) { clock in
                    Color.hair.frame(width: lanes.width - ColumnLayout.left - ColumnLayout.right, height: 1)
                        .offset(x: ColumnLayout.left, y: CGFloat(clock) * hour)
                    // 离“现在”和正在定的时间太近的整点让位。
                    let isNear = live.map { abs(clock * 60 - $0) < 25 } ?? false || marks.contains { abs($0 - clock * 60) < 20 }
                    if clock > 0, !isNear { label(clock * 60).foregroundStyle(Color.soft) }
                }
                ForEach(marks, id: \.self) { label($0).fontWeight(.medium).foregroundStyle(Color.ink) }
                if let live, !marks.contains(where: { abs($0 - live) < 20 }) {
                    label(live).fontWeight(.semibold).foregroundStyle(Color.nowRed)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        /// 正在写、正在拖的那件从几点到几点，写在左边。太短写不下两行时，只写开始。
        private var marks: [Int] {
            guard let item = desk.sketchItem ?? desk.item(desk.held?.id), !item.isStrip else { return [] }
            let midnight = DayRuler.dayIndex(item.start) * DayRuler.day
            let (start, end) = (item.start - midnight, item.end - midnight)
            return lanes.y(end - start) >= 15 && end <= DayRuler.day ? [start, end] : [start]
        }

        private func label(_ minutes: Int) -> some View {
            Text(Say.clock(minutes)).font(.system(size: 11)).monospacedDigit().fixedSize()
                .frame(width: ColumnLayout.left - 16, height: 16, alignment: .trailing)
                .offset(y: lanes.y(minutes).rounded() - 8)
        }

        /// 旁注：地点和备注。只看，点在这里等于点在空白处。
        private func notes(_ blocks: [Block]) -> some View {
            let x = ColumnLayout.left + lanes.usable + SideNote.gap
            let width = min(SideNote.most, lanes.width - ColumnLayout.right - x)
            return ForEach(SideNote.notes(blocks.filter { !$0.item.id.isUnsaved }, width: width)) { note in
                let isPast = note.item.isPast(at: now)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(note.lines.enumerated()), id: \.offset) { index, line in
                        HStack(spacing: 8) {
                            if index == 0, !note.name.isEmpty {
                                Text(note.name).foregroundStyle(isPast ? Color.pastInk : .ink).fixedSize()
                            }
                            Text(line).foregroundStyle(Color.soft).lineLimit(1)
                        }
                        .frame(height: SideNote.line)
                    }
                }
                .font(.system(size: SideNote.font))
                .frame(width: width, alignment: .leading)
                .opacity(isPast ? 0.75 : 1)
                .offset(x: x, y: note.y)
            }
            .allowsHitTesting(false)
            // 每件事自己会念地点，备注在细节里。
            .accessibilityHidden(true)
        }

        /// 只画在正在进行的日程上；没有正在进行的，就画在今天这一列。
        private func nowLine(_ blocks: [Block], _ today: Int) -> some View {
            let y = lanes.y(now - today * DayRuler.day).rounded()
            let cuts = blocks.compactMap { block in
                block.now.map { (id: block.id, x: block.frame.minX + $0.lowerBound, width: $0.upperBound - $0.lowerBound) }
            }
            return ZStack(alignment: .topLeading) {
                if cuts.isEmpty { Color.nowRed.frame(width: lanes.usable, height: 1).offset(x: lanes.x(today), y: y) }
                ForEach(cuts, id: \.id) { cut in Color.nowRed.frame(width: cut.width, height: 1).offset(x: cut.x, y: y) }
            }
        }

        // MARK: 画面外还有

        /// 某一天下面还有没露出来的，就在那一列底下说一声；早于 8 点的在上面说，当天不管几点都说。都露出来时什么也没有。
        private func hints(_ blocks: [Block]) -> some View {
            ZStack(alignment: .topLeading) {
                if seen.height > 0 {
                    ForEach(Array(lanes.days), id: \.self) { day in
                        let mine = blocks.filter { $0.day == day && !$0.item.id.isUnsaved }
                        if let hint = below(mine) {
                            Hint(text: hint.text, isUp: false) { scroll(to: hint.y) }
                                .frame(width: lanes.usable).offset(x: lanes.x(day), y: seen.height - Hint.height)
                        }
                        if let hint = above(mine) {
                            Hint(text: hint.text, isUp: true) { scroll(to: hint.y) }
                                .frame(width: lanes.usable).offset(x: lanes.x(day))
                        }
                    }
                }
            }
            .frame(width: lanes.width, height: max(seen.height, 1), alignment: .topLeading)
        }

        private func below(_ mine: [Block]) -> (text: String, y: CGFloat)? {
            guard let longest = mine.max(by: { $0.frame.maxY < $1.frame.maxY }), longest.frame.maxY > seen.maxY + 4 else {
                return nil
            }
            let later = mine.filter { $0.frame.minY > seen.maxY - Hint.height }.sorted { $0.frame.minY < $1.frame.minY }
            guard let first = later.first else {
                return (String(localized: "到 \(Say.end(longest.item))"), longest.frame.maxY - seen.height + 24)
            }
            return (Self.more(later), first.frame.minY - seen.height / 3)
        }

        private func above(_ mine: [Block]) -> (text: String, y: CGFloat)? {
            // 从前一天延续过来的，前一天已经说了。
            let early = mine.filter {
                !$0.isContinued && (lanes.isWide || $0.frame.minY < 8 * hour) && $0.frame.minY + 16 < seen.minY
            }
            .sorted { $0.frame.minY < $1.frame.minY }
            return early.first.map { (Self.more(early), $0.frame.minY - 14) }
        }

        private static func more(_ blocks: [Block]) -> String {
            if blocks.count == 1, let item = blocks.first?.item { return "\(Say.clock(item.start)) \(Say.title(item))" }
            return String(localized: "还有 \(String(blocks.count)) 件")
        }
    }

    /// 空着的每个半小时。单击只收起打开的东西，所以不用等第二下；同一格的第二下才新建。
    private struct Slots: View {
        let desk: Desk
        let lanes: Lanes
        /// The half hour that was clicked last.
        @State private var armed: Int?

        var body: some View {
            let items = desk.items
            ForEach(Array(lanes.days), id: \.self) { day in
                let weekday = lanes.isWide ? "" : "\(Say.weekday(desk.model.ruler.day(day))) "
                ForEach(0..<DayRuler.day / Placement.slot, id: \.self) { index in
                    let start = day * DayRuler.day + index * Placement.slot
                    Button {
                        tap(start)
                    } label: {
                        // 当天一直到窗口右边都算这个时间。
                        Color.clear.frame(
                            width: lanes.isWide ? lanes.width - ColumnLayout.left - ColumnLayout.right : lanes.column,
                            height: lanes.hour / 2)
                    }
                    .buttonStyle(Bare())
                    .offset(x: lanes.x(day), y: lanes.y(index * Placement.slot))
                    .accessibilityLabel("\(weekday)\(Say.clock(start))，空着")
                    .accessibilityHint("在这里新建日程")
                    .accessibilityAction { create(start) }
                    .accessibilityHidden(!Placement.isFree(start, among: items))
                }
            }
            .onChange(of: desk.model.page) { armed = nil }
        }

        private func tap(_ start: Int) {
            let isAgain = Click.isDouble && armed == start
            armed = start
            if isAgain { create(start) } else { desk.close() }
        }
        private func create(_ start: Int) { desk.begin(Placement.gap(at: start, among: desk.items)) }
    }

    /// 列底下的一句：日程在这里还没完。点一下滚过去。
    private struct Hint: View {
        static let height: CGFloat = 34
        let text: String
        let isUp: Bool
        let go: () -> Void

        var body: some View {
            Button(action: go) {
                HStack(spacing: 4) {
                    Image(systemName: isUp ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                    Text(text).font(.system(size: 11)).monospacedDigit().lineLimit(1)
                }
                .foregroundStyle(Color.soft)
                .padding(.leading, 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isUp ? .leading : .bottomLeading)
                .padding(.bottom, isUp ? 0 : 5)
                .frame(height: isUp ? 15 : Self.height)
                .background {
                    if isUp {
                        Color.paper
                    } else {
                        LinearGradient(
                            stops: [.init(color: .paper.opacity(0), location: 0), .init(color: .paper, location: 0.42)],
                            startPoint: .top,
                            endPoint: .bottom)
                    }
                }
            }
            .buttonStyle(Bare())
            .accessibilityLabel(isUp ? "上面还有：\(text)" : "下面还有：\(text)")
        }
    }
#endif
