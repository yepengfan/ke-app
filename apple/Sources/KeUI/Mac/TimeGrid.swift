#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 时间等距，一列一天，七天都在。线是画的，上面每一件日程都是真正的按钮。
    struct TimeGrid: View {
        let desk: Desk
        let width: CGFloat
        let hour: CGFloat

        @State private var position = ScrollPosition()
        @State private var seen = CGRect.zero
        @State private var press: Press?

        private typealias Block = ColumnLayout.Block

        /// 按下去拖的那一件。
        private struct Press {
            /// nil：按在空白处、不能动，或者已经用 esc 取消。
            var item: DayItem?
            let from: CGPoint
            /// 按下时离可见区域上边多远。
            let port: CGFloat
            /// 指针在可见区域里的位置。自动滚动时指针不动，日程也要跟着走。
            var pointer: CGPoint
            var start: Int
        }

        private var now: Int { desk.now }

        var body: some View {
            let items = desk.items + (desk.preview.map { [$0] } ?? [])
            let blocks = ColumnLayout.blocks(items, width: width, hour: hour, now: now, moving: desk.held?.id)
            ScrollView {
                content(blocks).frame(width: width, height: hour * 24, alignment: .topLeading)
                    .contentShape(.rect)
                    .highPriorityGesture(dragging(blocks))
            }
            .scrollPosition($position)
            .coordinateSpace(.named("port"))
            .onScrollGeometryChange(for: CGRect.self) {
                $0.visibleRect
            } action: { old, new in
                seen = new
                if old.height <= 0 { startHere() }
                follow()
            }
            .onAppear { position.scrollTo(y: morning) }
            .onChange(of: hour) { old, new in position.scrollTo(y: (seen.minY + 14) / old * new - 14) }
            .onChange(of: desk.target) { reveal(blocks) }
            .onChange(of: desk.held == nil) { _, isFree in if isFree { press?.item = nil } }
            .task(id: edge) {
                guard edge != 0 else { return }
                while !Task.isCancelled {
                    position.scrollTo(y: min(max(seen.minY + CGFloat(edge) * 8, 0), hour * 24 - seen.height))
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            .overlay(alignment: .topLeading) { if desk.held == nil { hints(blocks) } }
            .clipped()
        }

        // MARK: 拖动

        private func dragging(_ blocks: [Block]) -> some Gesture {
            DragGesture(minimumDistance: 4, coordinateSpace: .named("port"))
                .onChanged { value in
                    if press == nil {
                        let from = CGPoint(x: value.startLocation.x, y: value.startLocation.y + seen.minY)
                        let hit = desk.held == nil ? blocks.last { $0.frame.contains(from) && $0.item.id != .preview }?.item : nil
                        let item = hit.flatMap { desk.canMove($0) ? $0 : nil }
                        press = Press(
                            item: item, from: from, port: value.startLocation.y, pointer: value.location, start: item?.start ?? 0)
                        if let item {
                            desk.open = nil
                            desk.hold(item, at: item.start..<item.end)
                        }
                    }
                    press?.pointer = value.location
                    follow()
                }
                .onEnded { _ in
                    let done = press
                    press = nil
                    if let done, let item = done.item { desk.drop(item, at: done.start..<done.start + item.end - item.start) }
                }
        }

        private func follow() {
            guard let press, let item = press.item else { return }
            let days = Int(((press.pointer.x - press.from.x) / ColumnLayout.column(width)).rounded())
            let minutes = Int((press.pointer.y + seen.minY - press.from.y) / hour * 60)
            let start = item.start(movedBy: days, minutes: minutes, within: 0...6)
            guard press.start != start else { return }
            self.press?.start = start
            desk.hold(item, at: start..<start + item.end - item.start)
        }

        /// 拖到上下边缘时自动滚动。
        private var edge: Int {
            guard let press, press.item != nil else { return 0 }
            // 本来就贴着边的日程，往里拖时不滚。
            let y = press.pointer.y
            let (isUp, isDown) = (y < press.port - 4, y > press.port + 4)
            if isUp, y < 24, seen.minY > 0 { return -1 }
            return isDown && y > seen.height - 24 && seen.maxY < hour * 24 ? 1 : 0
        }

        // MARK: 滚动

        /// 打开时从早上八点看起。
        private var morning: CGFloat { 8 * hour - 14 }

        /// “现在”不在画面里，就滚到现在。
        private func startHere() {
            let line = CGFloat(now - desk.today * DayRuler.day) / 60 * hour
            guard desk.model.isHome, !(morning + 20...morning + max(80, seen.height - 60)).contains(line) else { return }
            Task { scroll(to: line - seen.height / 3) }
        }

        private func reveal(_ blocks: [Block]) {
            guard let target = desk.target, let block = blocks.first(where: { $0.item.id == target.id }) else { return }
            let isHidden = block.frame.minY < seen.minY || block.frame.minY + 30 > seen.maxY - Hint.height
            if isHidden { scroll(to: block.frame.minY - seen.height / 3) }
            if target.isOpening { Task { desk.open = block.id } }
        }

        private func scroll(to y: CGFloat) { position.scrollTo(y: min(max(0, y), hour * 24 - seen.height)) }

        // MARK: 画面

        private func x(_ day: Int) -> CGFloat { ColumnLayout.left + CGFloat(day) * ColumnLayout.column(width) }

        private func content(_ blocks: [Block]) -> some View {
            ZStack(alignment: .topLeading) {
                ForEach(0..<24, id: \.self) { clock in
                    Color.hair.frame(width: width - ColumnLayout.left - ColumnLayout.right, height: 1)
                        .offset(x: ColumnLayout.left, y: CGFloat(clock) * hour)
                    // 离“现在”太近的整点让位。
                    if clock > 0, !(0...6).contains(desk.today) || abs(clock * 60 - (now - desk.today * DayRuler.day)) >= 25 {
                        label(Say.clock(clock * 60), CGFloat(clock) * hour).foregroundStyle(Color.soft)
                    }
                }
                .accessibilityHidden(true)
                ForEach(blocks) { block in
                    let isMoving = desk.held?.id == block.item.id
                    BlockButton(desk: desk, block: block, isMoving: isMoving)
                        .offset(x: block.frame.minX, y: block.frame.minY)
                        .zIndex(isMoving ? 2 : 0)
                }
                if (0...6).contains(desk.today) { nowLine(blocks).zIndex(1).allowsHitTesting(false).accessibilityHidden(true) }
            }
        }

        private func label(_ text: String, _ y: CGFloat) -> some View {
            Text(text).font(.system(size: 11)).monospacedDigit().fixedSize()
                .frame(width: ColumnLayout.left - 16, height: 16, alignment: .trailing).offset(y: y - 8)
        }

        /// 只画在正在进行的日程上；没有正在进行的，就画在今天这一列。
        private func nowLine(_ blocks: [Block]) -> some View {
            let y = (CGFloat(now - desk.today * DayRuler.day) * hour / 60).rounded()
            let cuts = blocks.compactMap { block in
                block.now.map { (id: block.id, x: block.frame.minX + $0.lowerBound, width: $0.upperBound - $0.lowerBound) }
            }
            return ZStack(alignment: .topLeading) {
                label(Say.clock(now), y).fontWeight(.semibold)
                if cuts.isEmpty {
                    Color.nowRed.frame(width: ColumnLayout.column(width) - ColumnLayout.gap, height: 1).offset(
                        x: x(desk.today), y: y)
                }
                ForEach(cuts, id: \.id) { cut in Color.nowRed.frame(width: cut.width, height: 1).offset(x: cut.x, y: y) }
            }
            .foregroundStyle(Color.nowRed)
        }

        // MARK: 画面外还有

        /// 某一天下面还有没露出来的，就在那一列底下说一声；早于 8 点的在上面说。都露出来时什么也没有。
        private func hints(_ blocks: [Block]) -> some View {
            ZStack(alignment: .topLeading) {
                if seen.height > 0 {
                    ForEach(0..<7, id: \.self) { day in
                        let mine = blocks.filter { $0.day == day && $0.item.id != .preview }
                        if let hint = below(mine) {
                            Hint(text: hint.text, isUp: false) { scroll(to: hint.y) }
                                .frame(width: ColumnLayout.column(width) - ColumnLayout.gap).offset(
                                    x: x(day), y: seen.height - Hint.height)
                        }
                        if let hint = above(mine) {
                            Hint(text: hint.text, isUp: true) { scroll(to: hint.y) }
                                .frame(width: ColumnLayout.column(width) - ColumnLayout.gap).offset(x: x(day))
                        }
                    }
                }
            }
            .frame(width: width, height: max(seen.height, 1), alignment: .topLeading)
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
            let early = mine.filter { !$0.isContinued && $0.frame.minY < 8 * hour && $0.frame.minY + 16 < seen.minY }
                .sorted { $0.frame.minY < $1.frame.minY }
            return early.first.map { (Self.more(early), $0.frame.minY - 14) }
        }

        private static func more(_ blocks: [Block]) -> String {
            if blocks.count == 1, let item = blocks.first?.item { return "\(Say.clock(item.start)) \(Say.title(item))" }
            return String(localized: "还有 \(String(blocks.count)) 件")
        }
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
