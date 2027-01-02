#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    private typealias Entry = WideMonthLayout.Entry
    private typealias Cell = WideMonthLayout.Cell

    /// 整月。线和时间条是画的，每一天、每一件事都是真正的按钮。总是放得下，不滚动。
    struct MonthGrid: View {
        let desk: Desk
        let month: Month
        let size: CGSize

        /// “还有几件”点开了哪天。
        @State private var listing: Int?
        /// The day that was clicked last.
        @State private var armed: Int?
        /// 那张纸里往下滚了多少。
        @State private var scrolled: CGFloat = 0
        @State private var drag = MonthDrag()
        /// 正按着拖。没按在日程上、或者已经用 esc 取消的，也算。
        @State private var isPressing = false

        private var model: CalendarModel { desk.model }
        private var chosen: Int { model.ruler.monday.days(to: model.chosen) }
        private var picked: Int? { model.picked.map { model.ruler.monday.days(to: $0) } }

        var body: some View {
            let items = desk.items
            // 正在写的那件浮在格子上面，不挤别的。
            let drawn = desk.drawn.filter { $0.id != .sketch }
            let plan = WideMonthLayout(drawn, weeks: month.weeks.count, now: desk.now, size: size, listing: listing)
            ZStack(alignment: .topLeading) {
                scale(plan)
                ForEach(plan.cells) { cell in
                    Ground(desk: desk, drag: drag, cell: cell, isPicked: picked == cell.day, isWide: isWide(cell)) {
                        click(cell.day)
                    }
                }
                ForEach(0..<plan.cells.count / 7, id: \.self) { week in
                    Color.hair.frame(width: size.width - ColumnLayout.left - ColumnLayout.right, height: 1)
                        .offset(x: ColumnLayout.left, y: plan.top + CGFloat(week) * plan.row)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                ForEach(plan.cells) { cell in day(cell, plan, items) }
                if let sheet = plan.sheet {
                    ListSheet(
                        desk: desk, drag: drag, sheet: sheet, plan: plan, date: model.ruler.day(sheet.day), scrolled: $scrolled
                    ) { listing = nil }
                }
                Lifted(desk: desk, drag: drag)
                if let sketch = desk.sketch, let item = desk.sketchItem,
                    let cell = plan.cells.first(where: { $0.day == model.ruler.monday.days(to: sketch.day) })
                {
                    let frame = card(cell)
                    SketchCard(
                        desk: desk, item: item, day: cell.day, frame: frame,
                        edge: frame.maxX + 350 > size.width ? .leading : .trailing)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .contentShape(.rect)
            .coordinateSpace(.named("month"))
            .highPriorityGesture(dragging(plan))
            .background { keys }
            .onChange(of: model.page) { (listing, drag.item) = (nil, nil) }
            .onChange(of: chosen) { if listing != chosen { listing = nil } }
            .onChange(of: desk.asking) { if desk.isAsking { listing = nil } }
            .onChange(of: desk.sketch == nil) { if desk.sketch != nil { listing = nil } }
            .onChange(of: listing) { scrolled = 0 }
            .onChange(of: desk.target) { reveal(plan) }
        }

        /// 写名字的那张纸：和格子一样宽，格子窄时也写得下。最右一列的往左伸，最下一行的往上挪。
        private func card(_ cell: Cell) -> CGRect {
            let (width, height): (CGFloat, CGFloat) = (max(216, cell.frame.width + 12), 58)
            return CGRect(
                x: min(cell.frame.minX - 8, size.width - ColumnLayout.right - ColumnLayout.gap + 4 - width),
                y: min(cell.barFrame.maxY + 8, size.height - 10 - height), width: width, height: height)
        }

        /// 新建的小窗往哪边开，才不伸到窗口外面。
        private func isWide(_ cell: Cell) -> Bool { cell.frame.maxX + 366 <= size.width }

        // MARK: 一天

        /// 旁白按天念：先日期，再那天的事。
        private func day(_ cell: Cell, _ plan: WideMonthLayout, _ items: [DayItem]) -> some View {
            let date = model.ruler.day(cell.day)
            return ZStack(alignment: .topLeading) {
                DateButton(
                    desk: desk, drag: drag, cell: cell, date: date, load: Say.load(items, on: cell.day), number: plan.number,
                    height: plan.head, isPicked: picked == cell.day)
                // Counted, not by event: the next month then reuses what is on the screen. Building hundreds of buttons
                // anew held the window for 170 ms, this takes about 50.
                ForEach(Array(plan.strips.filter { $0.day == cell.day }.enumerated()), id: \.offset) {
                    EntryButton(desk: desk, drag: drag, entry: $0.element)
                }
                ForEach(Array(cell.entries.enumerated()), id: \.offset) {
                    EntryButton(desk: desk, drag: drag, entry: $0.element)
                }
                if let more = cell.more { rest(more, cell.day, date) }
            }
            // 前后月的日子变淡。今天除外。
            .opacity(month.has(date) || date == model.today ? 1 : 0.62)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(verbatim: "\(Say.monthDay(date)) \(Say.weekday(date))"))
            .accessibilitySortPriority(Double(50 - cell.day))
        }

        /// “还有 3 件”。点一下，就在原地列出那天的全部。
        private func rest(_ more: WideMonthLayout.More, _ day: Int, _ date: CalendarDay) -> some View {
            Button {
                model.pick(date)
                (desk.open, listing) = (nil, day)
            } label: {
                Text("还有 \(String(more.count)) 件").font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.soft)
                    .padding(.leading, WideMonthLayout.lead)
                    .frame(width: more.frame.width, height: more.frame.height, alignment: .leading)
            }
            .buttonStyle(Bare())
            .accessibilityLabel("\(Say.monthDay(date))还有 \(String(more.count)) 件")
            .offset(x: more.frame.minX, y: more.frame.minY)
        }

        /// 周几，和时间条的刻度。
        private func scale(_ plan: WideMonthLayout) -> some View {
            ZStack(alignment: .topLeading) {
                ForEach(plan.cells.prefix(7)) { cell in
                    Text(Say.weekday(model.ruler.day(cell.day))).font(.system(size: 12)).frame(height: 16)
                        .offset(x: cell.frame.minX).accessibilityAddTraits(.isHeader)
                    ForEach(DayBar.cuts, id: \.self) { cut in
                        let isNarrow = cell.barFrame.width < 76
                        Text(isNarrow ? String(localized: "\(String(cut / 60))点") : Say.clock(cut))
                            .font(.system(size: 10)).monospacedDigit().fixedSize().frame(width: 40, height: 16)
                            .offset(x: cell.barFrame.minX + DayBar.x(cut, cell.barFrame.width) - 20)
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(Color.soft)
            .offset(y: plan.above)
        }

        // MARK: 看哪里

        /// 点一天的空白处：选中它，同一格的第二下就在这天新建。纸开着的时候，只是收起那张纸。
        private func click(_ day: Int) {
            let isAgain = Click.isDouble && armed == day
            armed = day
            if listing != nil {
                listing = nil
            } else if isAgain {
                desk.begin(Placement.firstHour(on: day, among: desk.items, now: desk.now))
            } else {
                desk.pick(model.ruler.day(day))
            }
        }

        /// 点开一件。没露出来的，先打开那天的全部。
        private func reveal(_ plan: WideMonthLayout) {
            guard let target = desk.target, target.isOpening, let item = desk.item(target.id) else { return }
            let day = max(0, item.days.lowerBound)
            let entry = plan.entry(item.id, on: day)
            listing = entry == nil ? day : nil
            Task { desk.open = entry?.id ?? BlockID(event: item.id, day: day, isListed: true) }
        }

        /// 不带 ⌘ 的键：方向键走到旁边的一天，回车去那一周，esc 取消拖动或收起那张纸。
        private var keys: some View {
            Group {
                Button("取消") { if drag.item != nil { drag.item = nil } else { (desk.open, listing) = (nil, nil) } }
                    .keyboardShortcut(.escape, modifiers: []).disabled(drag.item == nil && listing == nil)
                Group {
                    Button("前一天") { walk(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Button("后一天") { walk(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                    Button("上一周的这天") { walk(-7) }.keyboardShortcut(.upArrow, modifiers: [])
                    Button("下一周的这天") { walk(7) }.keyboardShortcut(.downArrow, modifiers: [])
                    Button("去这一周") { desk.show(.week) }.keyboardShortcut(.return, modifiers: [])
                }
                .disabled(!desk.isFree || drag.item != nil)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }

        private func walk(_ days: Int) {
            (desk.open, listing) = (nil, nil)
            desk.pick(model.chosen.adding(days: days))
        }

        // MARK: 拖：只改日期

        private func dragging(_ plan: WideMonthLayout) -> some Gesture {
            DragGesture(minimumDistance: 4, coordinateSpace: .named("month"))
                .onChanged { value in
                    if !isPressing {
                        isPressing = true
                        let onCard = desk.sketch.flatMap { sketch in
                            plan.cells.first { $0.day == model.ruler.monday.days(to: sketch.day) }
                        }.map { card($0).contains(value.startLocation) }
                        if onCard != true, desk.held == nil, desk.question == nil,
                            let entry = plan.entry(at: value.startLocation, scrolled: scrolled), !entry.item.id.isUnsaved,
                            let from = entry.isListed ? entry.day : plan.day(at: value.startLocation), desk.endSketch(),
                            desk.canMove(entry.item)
                        {
                            (desk.open, listing) = (nil, nil)
                            desk.hush()
                            drag.lift(entry.item, from: from, at: value.location)
                        }
                    }
                    guard drag.item != nil else { return }
                    drag.pointer = value.location
                    // 出了月历就停在最后经过的那天。
                    if let day = plan.day(at: value.location), day != drag.day { drag.day = day }
                }
                .onEnded { value in
                    isPressing = false
                    guard let item = drag.item else { return }
                    drag.item = nil
                    // 在月历外面放下，不算。
                    if plan.day(at: value.location) != nil {
                        desk.drop(item, at: item.span(dragging: .whole, days: drag.days, within: nil))
                    }
                }
        }
    }

    /// 手里拿着的那一件。单独放：指针每动一下，只有跟着指针的那张重画。
    @Observable
    private final class MonthDrag {
        var item: DayItem?
        /// 按住的是它的哪一天，现在在哪一天上面。
        private(set) var from = 0
        var day = 0
        var pointer = CGPoint.zero

        func lift(_ item: DayItem, from: Int, at point: CGPoint) {
            (self.from, day, pointer) = (from, from, point)
            self.item = item
        }

        /// 挪了几天。几点不变。
        var days: Int { day - from }

        /// 放下的话，会落在这一天。
        func isAiming(at day: Int) -> Bool {
            guard let item else { return false }
            return item.days.contains(day - self.day + from)
        }
    }

    /// 一天的底。点一下选中，双击就在这天写名字新建。
    private struct Ground: View {
        @Bindable var desk: Desk
        let drag: MonthDrag
        let cell: Cell
        let isPicked: Bool
        let isWide: Bool
        let click: () -> Void

        var body: some View {
            let isTarget = drag.isAiming(at: cell.day)
            Button(action: click) {
                Color.under.opacity(isTarget || isPicked && drag.item == nil ? 1 : 0)
                    .overlay { if isTarget { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.soft, lineWidth: 1) } }
                    .clipShape(.rect(cornerRadius: 6))
                    .padding(.vertical, 2)
                    .frame(width: cell.frame.width + 12, height: cell.frame.height)
            }
            .buttonStyle(Bare())
            .popover(isPresented: isAsking, arrowEdge: isWide ? .trailing : .leading) { AskBox(desk: desk, width: 340) }
            .offset(x: cell.frame.minX - 8, y: cell.frame.minY + 1)
            // 选中和新建，旁白在日期上做。
            .accessibilityHidden(true)
        }

        private var isAsking: Binding<Bool> {
            let isHere = desk.model.ruler.monday.days(to: desk.model.chosen) == cell.day
            return Binding(get: { isHere && desk.asking == .day }, set: { if !$0, isHere { desk.asking[is: .day] = false } })
        }
    }

    /// 日期和这一天的时间条。点一下去那天的当天视图。
    private struct DateButton: View {
        let desk: Desk
        let drag: MonthDrag
        let cell: Cell
        let date: CalendarDay
        /// 有几件，哪段有空。
        let load: String
        let number: CGFloat
        let height: CGFloat
        let isPicked: Bool

        var body: some View {
            let isToday = cell.day == desk.today
            Button {
                desk.visit(date)
            } label: {
                ZStack(alignment: .topLeading) {
                    Number(desk: desk, day: cell.day, date: date, size: number, height: height)
                    DayBarView(
                        desk: desk, bar: cell.bar, size: cell.barFrame.size,
                        isPicked: isPicked && drag.item == nil || drag.isAiming(at: cell.day)
                    )
                    .offset(x: cell.barFrame.minX - cell.frame.minX, y: (height - cell.barFrame.height) / 2 - 1)
                }
                .frame(width: cell.frame.width, height: height, alignment: .topLeading)
            }
            .buttonStyle(Bare())
            .offset(x: cell.frame.minX, y: cell.barFrame.midY + 1 - height / 2)
            .help("看这一天")
            .accessibilityLabel(Text(verbatim: isToday ? String(localized: "今天，\(spoken)") : spoken))
            .accessibilityValue(load)
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityHint("看这一天")
            .accessibilityAction(named: "在这天新建") {
                desk.begin(Placement.firstHour(on: cell.day, among: desk.items, now: desk.now))
            }
            .accessibilityAction(named: "去到这一周") { desk.visit(date, in: .week) }
        }

        private var spoken: String { "\(Say.monthDay(date)) \(Say.weekday(date))" }
    }

    private struct Number: View {
        let desk: Desk
        let day: Int
        let date: CalendarDay
        let size: CGFloat
        let height: CGFloat

        var body: some View {
            let isToday = day == desk.today
            Text(String(date.day)).font(.song(isToday ? size + 4 : size, bold: isToday))
                .foregroundStyle(isToday ? Color.nowRed : day < desk.today ? .pastInk : .ink)
                .fixedSize().frame(height: height)
        }
    }

    /// 月历里的一件。
    private struct EntryButton: View {
        let desk: Desk
        let drag: MonthDrag
        let entry: Entry

        var body: some View {
            OpenButton(desk: desk, item: entry.item, id: entry.id, size: entry.frame.size, isCut: entry.isCut) { isOpen in
                EntryFace(desk: desk, entry: entry, isOpen: isOpen)
            }
            .opacity(drag.item?.id == entry.item.id ? 0.28 : 1)
            .offset(x: entry.frame.minX, y: entry.frame.minY)
        }
    }

    /// 一行的样子。跨天的有底色，当天的只有色条和名字。
    private struct EntryFace: View {
        let desk: Desk
        let entry: Entry
        var isOpen = false
        var isMoving = false

        var body: some View {
            let item = entry.item
            let isPast = item.isPast(at: desk.now)
            let isPreview = item.id == .preview
            let tone = isPast ? .past : desk.tone(item)
            let isFilled = item.isStrip && !entry.isListed || isMoving
            let (left, right): (CGFloat, CGFloat) = (entry.isBefore ? 0 : 4, entry.isAfter ? 0 : 4)
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right)
            HStack(alignment: .firstTextBaseline, spacing: WideMonthLayout.gap) {
                Text(entry.name).font(.system(size: 12, weight: isPast ? .regular : .medium)).fixedSize()
                if entry.isListed { Spacer(minLength: 0) }
                if !entry.time.isEmpty {
                    Text(entry.time).font(.system(size: 11)).monospacedDigit().foregroundStyle(isFilled ? tone.text : .soft)
                        .fixedSize()
                }
            }
            .padding(.leading, WideMonthLayout.lead)
            .padding(.trailing, entry.isListed ? 8 : 0)
            .frame(width: entry.frame.width, height: entry.frame.height, alignment: .leading)
            .background(alignment: .leading) {
                if !isFilled {
                    tone.bar.frame(width: 3, height: 12).clipShape(.capsule)
                } else if !entry.isBefore {
                    // 断在上一周的，左边不画色条，一看就是接着来的。
                    tone.bar.frame(width: 3)
                }
            }
            .background(isPreview ? .paper : isFilled || isOpen ? tone.back : .clear)
            .clipShape(shape)
            .overlay {
                if isPreview || isOpen || isMoving {
                    shape.strokeBorder(tone.bar, lineWidth: 1).padding(.trailing, entry.isAfter ? -1 : 0)
                }
            }
            .foregroundStyle(tone.text)
            .shadow(color: .black.opacity(isMoving ? 0.18 : 0), radius: isMoving ? 14 : 0, y: isMoving ? 8 : 0)
        }
    }

    /// 那天的全部，盖在原来的格子上。点别处或按 esc 收起。
    private struct ListSheet: View {
        let desk: Desk
        let drag: MonthDrag
        let sheet: WideMonthLayout.Sheet
        let plan: WideMonthLayout
        let date: CalendarDay
        @Binding var scrolled: CGFloat
        let close: () -> Void

        var body: some View {
            ZStack(alignment: .topLeading) {
                Button(action: close) { Color.clear.frame(width: plan.size.width, height: plan.size.height) }
                    .buttonStyle(Bare()).accessibilityLabel("收起")
                RoundedRectangle(cornerRadius: 10).fill(Color.float)
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.14), radius: 16, y: 8)
                    .frame(width: sheet.frame.width, height: sheet.frame.height)
                    .offset(x: sheet.frame.minX, y: sheet.frame.minY)
                    .accessibilityHidden(true)
                Number(desk: desk, day: sheet.day, date: date, size: plan.number, height: plan.head)
                    .offset(x: sheet.barFrame.minX - WideMonthLayout.date, y: sheet.barFrame.midY + 1 - plan.head / 2)
                    .accessibilityLabel(Text(verbatim: "\(Say.monthDay(date)) \(Say.weekday(date))"))
                    .accessibilityAddTraits(.isHeader)
                DayBarView(desk: desk, bar: sheet.bar, size: sheet.barFrame.size)
                    .offset(x: sheet.barFrame.minX, y: sheet.barFrame.minY)
                ScrollView {
                    ZStack(alignment: .topLeading) { ForEach(sheet.entries) { EntryButton(desk: desk, drag: drag, entry: $0) } }
                        .frame(width: sheet.list.width, height: sheet.height, alignment: .topLeading)
                }
                .scrollDisabled(!sheet.isScrolling)
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: CGFloat.self) {
                    $0.contentOffset.y
                } action: {
                    scrolled = $1
                }
                .frame(width: sheet.list.width, height: sheet.list.height)
                .offset(x: sheet.list.minX, y: sheet.list.minY)
            }
        }
    }

    /// 拿在手里的那一件，跟着指针走。
    private struct Lifted: View {
        let desk: Desk
        let drag: MonthDrag

        var body: some View {
            if let item = drag.item {
                let entry = Entry(carrying: item)
                EntryFace(desk: desk, entry: entry, isMoving: true)
                    .offset(
                        x: drag.pointer.x - min(24, entry.frame.width / 2), y: drag.pointer.y - entry.frame.height / 2
                    )
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
#endif
