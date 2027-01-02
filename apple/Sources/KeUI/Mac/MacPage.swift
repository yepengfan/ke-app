#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// Mac 的画面。当天把地方都给时间；周和月上面一样高，来回切时不动。
    struct MacPage: View {
        @Bindable var desk: Desk
        @State private var swipes = SwipeWatch()

        /// 工具栏的高度，年月就写在这一条里。
        private static let bar: CGFloat = 52
        /// 从窗口顶到大字，大字连小字一共多高。
        private static let above: CGFloat = 14, headline: CGFloat = 68
        private var model: CalendarModel { desk.model }

        var body: some View {
            GeometryReader { geo in
                let size = geo.size
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                        if desk.isSample { Text("虚构的示例数据").foregroundStyle(Color.soft) }
                    }
                    .font(.system(size: 13)).frame(height: 16)
                    .padding(.leading, ColumnLayout.left).padding(.top, 18)
                    .frame(height: Self.bar, alignment: .top)
                    switch model.page {
                    case .day(let day):
                        let index = model.ruler.monday.days(to: day)
                        let lanes = Lanes.day(index, size)
                        TopButton(desk: desk) { DayLine(headline: $0) }
                            .padding(.leading, ColumnLayout.left).padding(.trailing, ColumnLayout.right).padding(.bottom, 12)
                        DayStrips(desk: desk, day: index, lanes: lanes).id(day)
                        TimeGrid(desk: desk, lanes: lanes)
                    case .week(let week):
                        headline
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { index in
                                DateHead(desk: desk, day: week.monday.adding(days: index), index: index)
                                    .frame(width: ColumnLayout.column(size.width), alignment: .leading)
                            }
                        }
                        .frame(height: 60, alignment: .top)
                        .padding(.leading, ColumnLayout.left).padding(.top, 26)
                        BandRow(desk: desk, width: size.width)
                        TimeGrid(desk: desk, lanes: .week(size))
                    case .month(let month):
                        headline
                        MonthGrid(
                            desk: desk, month: month,
                            size: CGSize(width: size.width, height: max(1, size.height - Self.bar - Self.above - Self.headline)))
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                // 点在什么都没有的地方，收起打开的东西。
                .background { Color.clear.contentShape(.rect).onTapGesture { desk.close() } }
                .overlay(alignment: .topTrailing) {
                    toast.padding(.trailing, ColumnLayout.right).padding(.top, model.page.kind == .day ? 54 : 58)
                }
            }
            .ignoresSafeArea(edges: .top)
            .foregroundStyle(Color.ink)
            // 加上工具栏，最小窗口是 900x600。
            .frame(minWidth: 900, minHeight: 600 - Self.bar)
            .background { keys }
            .onEscape(while: desk.isDrawing || desk.held != nil && desk.question == nil) { desk.cancel() }
            .toolbar { tools }
            .onAppear { swipes.start(desk) }
            .onDisappear { swipes.stop() }
            .onChange(of: model.page) { desk.open = nil }
            // 小窗指着的那块没了，小窗也跟着没了。存一下，存不进去会说为什么。
            .onChange(of: desk.isEditingLost) { if desk.isEditingLost { desk.finish() } }
        }

        /// 当天是今天时写全日期；别的日子大字已经写了是哪天，这里只说哪个月。
        private var title: String {
            switch model.page {
            case .day(let day):
                let month = Say.title(Month(containing: day))
                return day == model.today ? "\(month) \(String(localized: "\(String(day.day)) 日")) \(Say.weekday(day))" : month
            case .week(let week): return Say.months(week)
            case .month(let month): return Say.title(month)
            }
        }

        // MARK: 接下来

        private var headline: some View {
            TopButton(desk: desk) { headline in
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline.line).font(.song(36, bold: true)).lineLimit(1).frame(height: 46)
                    Text(headline.detail.isEmpty ? " " : headline.detail)
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1).frame(height: 18)
                }
            }
            .padding(.top, Self.above).overlay(alignment: .topLeading) { clash.offset(y: -3) }
            .padding(.leading, ColumnLayout.left).padding(.trailing, 40)
        }

        /// 现在正有几件事撞着时，才在大字上面多这一行小字。当天和月里都看得出来，不用说。
        @ViewBuilder private var clash: some View {
            if model.page.kind == .week, let clash = desk.next.clash {
                let names = clash.items.map(Say.title).joined(separator: "、")
                Text("现在\(Self.count(clash.items.count))件事撞着：\(names)，到 \(Say.clock(clash.until))")
                    .font(.system(size: 13, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Color.nowRed).lineLimit(1).frame(height: 18)
            }
        }

        private static func count(_ count: Int) -> String {
            switch count {
            case 2: String(localized: "两")
            case 3: String(localized: "三")
            case 4: String(localized: "四")
            case 5: String(localized: "五")
            default: " \(count) "
            }
        }

        // MARK: 短提示

        @ViewBuilder private var toast: some View {
            if let toast = desk.toast {
                HStack(spacing: 12) {
                    Text(toast.text)
                    switch toast.next {
                    case .undo: Text("⌘Z 撤销").foregroundStyle(Color.soft)
                    case .redo: Text("⇧⌘Z 重做").foregroundStyle(Color.soft)
                    case nil: EmptyView()
                    }
                }
                .font(.system(size: 13)).frame(height: 18)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Color.float, in: .rect(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("toast")
            }
        }

        // MARK: 按钮和快捷键

        @ToolbarContentBuilder private var tools: some ToolbarContent {
            let (back, on) = steps
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Picker("视图", selection: Binding(get: { model.page.kind }, set: { desk.show($0) })) {
                    ForEach(Page.Kind.allCases, id: \.self) { Text($0.name).accessibilityLabel(Text($0.spoken)) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .help("日（⌘1）、周（⌘2）、月（⌘3）")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItemGroup(placement: .primaryAction) {
                Button(back, systemImage: "chevron.left") { desk.step(-1) }.help("\(back)（⌘←）")
                Button(on, systemImage: "chevron.right") { desk.step(1) }.help("\(on)（⌘→）")
            }
            .sharedBackgroundVisibility(.hidden)
            // 单独一项：新建的小窗要指着它。
            ToolbarItem(placement: .primaryAction) {
                Button("一句话新建", systemImage: "plus") { desk.isAsking.toggle() }
                    .help("一句话新建（⌘N、⌘K 或 N）")
                    .popover(isPresented: $desk.asking[is: .plus], arrowEdge: .leading) { AskBox(desk: desk) }
            }
            .sharedBackgroundVisibility(.hidden)
        }

        private var steps: (String, String) {
            switch model.page.kind {
            case .day: (String(localized: "前一天"), String(localized: "后一天"))
            case .week: (String(localized: "上一周"), String(localized: "下一周"))
            case .month: (String(localized: "上个月"), String(localized: "下个月"))
            }
        }

        /// 不带 ⌘ 的键。正在写字、正在拖的时候都不管用。月视图里的方向键在 `MonthGrid`。
        private var keys: some View {
            Group {
                Button("一句话新建") { desk.ask() }.keyboardShortcut("n", modifiers: []).disabled(!desk.isFree)
                Button("取消") { desk.cancel() }.keyboardShortcut(.escape, modifiers: []).disabled(!desk.canCancel)
                if model.page.kind != .month {
                    Group {
                        Button("往前翻") { desk.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                        Button("往后翻") { desk.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                    }
                    .disabled(!desk.isFree)
                }
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    // MARK: 大字

    /// 全画面唯一的大字。点一下看细节；翻到别处时，点一下回今天。
    private struct TopButton<Label: View>: View {
        let desk: Desk
        @ViewBuilder let label: (Headline) -> Label

        var body: some View {
            let headline = desk.headline
            Button {
                if let item = headline.item { desk.go(to: item) } else { desk.showToday() }
            } label: {
                label(headline)
            }
            .buttonStyle(Bare())
            .disabled(!headline.isEnabled)
            .accessibilityLabel(headline.spoken)
            .accessibilityIdentifier("next")
        }
    }

    /// 当天的大字只占一行，时间和地点跟在后面，省下的地方都给时间。
    private struct DayLine: View {
        let headline: Headline

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(headline.line).font(.song(24, bold: true)).lineLimit(1).layoutPriority(1)
                Text(headline.detail).font(.system(size: 13)).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1)
            }
            .frame(height: 34)
        }
    }

    extension Headline {
        fileprivate var line: AttributedString {
            var when = AttributedString(when)
            when.foregroundColor = .nowRed
            return when + AttributedString(when.characters.isEmpty ? name : "，\(name)")
        }
    }

    // MARK: 日期

    /// 周里一列的日期。点一下去那天的当天视图。
    private struct DateHead: View {
        let desk: Desk
        let day: CalendarDay
        let index: Int
        @State private var isOver = false

        var body: some View {
            let isToday = index == desk.today
            Button {
                desk.visit(day)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(day.day)).font(.song(28))
                        .foregroundStyle(isToday ? Color.nowRed : index < desk.today ? .pastInk : .ink).frame(height: 30)
                    Text(Say.weekday(day)).font(.system(size: 12)).foregroundStyle(isToday ? Color.nowRed : .soft)
                        .frame(height: 16)
                }
                .padding(.trailing, 12)
                .background {
                    RoundedRectangle(cornerRadius: 6).fill(Color.under).padding(.horizontal, -8).padding(.vertical, -3)
                        .opacity(isOver ? 1 : 0)
                }
            }
            .buttonStyle(Bare())
            .onHover { isOver = $0 }
            .help("看这一天")
            .accessibilityLabel(Text(verbatim: "\(Say.monthDay(day)) \(Say.weekday(day))"))
            .accessibilityValue(isToday ? String(localized: "今天") : "")
            .accessibilityHint("看这一天")
            .accessibilityAddTraits(.isHeader)
        }
    }

    /// 当天的全天和跨天日程，一件一行，地点和备注写在旁边。最多占两行，多出来的收着。
    private struct DayStrips: View {
        let desk: Desk
        let day: Int
        let lanes: Lanes
        @State private var isUnfolded = false

        var body: some View {
            let all = ColumnLayout.strips(desk.drawn, on: day, width: lanes.usable)
            let few = all.count > 2 && !isUnfolded ? Array(all.prefix(1)) : all
            if !all.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(few) { block in
                        HStack(spacing: SideNote.gap) {
                            BlockButton(desk: desk, block: block, isMoving: false)
                            Text(SideNote.line(block.item)).font(.system(size: SideNote.font)).foregroundStyle(Color.soft)
                                .lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    if all.count > 2 { more(all.count - few.count) }
                }
                .overlay(alignment: .topLeading) {
                    Text("全天").font(.system(size: 11)).foregroundStyle(Color.soft).fixedSize()
                        .frame(width: ColumnLayout.left - 16, height: 24, alignment: .trailing).offset(x: -ColumnLayout.left)
                        .accessibilityHidden(true)
                }
                .padding(.leading, ColumnLayout.left).padding(.trailing, ColumnLayout.right).padding(.bottom, 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("全天")
                .onChange(of: desk.target) {
                    guard let target = desk.target, let index = all.firstIndex(where: { $0.item.id == target.id }) else { return }
                    if index >= few.count { isUnfolded = true }
                    if target.isOpening { Task { desk.open = all[index].id } }
                }
            }
        }

        private func more(_ rest: Int) -> some View {
            Button {
                isUnfolded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(isUnfolded ? "收起" : "还有 \(String(rest)) 件全天的")
                    Image(systemName: isUnfolded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.soft)
                .padding(.leading, 12).frame(height: 22)
            }
            .buttonStyle(Bare())
            .accessibilityIdentifier("more-all-day")
        }
    }

    extension Desk {
        /// 没在写字、没在拖，也没有别的小窗开着，单独一个键的快捷键才有用。
        var isFree: Bool {
            !isAsking && editing == nil && sketch == nil && held == nil && question == nil && model.notice?.isFailure != true
        }

        /// What esc does here: lets go of what is being drawn or dragged, or closes the details.
        /// While a name is being written the key belongs to the field.
        var canCancel: Bool { question == nil && editing == nil && (isDrawing || held != nil || open != nil && sketch == nil) }
        func cancel() {
            if isDrawing { dropSketch() } else if held != nil { letGo() } else { open = nil }
        }
    }

    extension Desk.AskPlace? {
        /// 小窗开没开在这里。关掉时，不碰已经开在别处的。
        subscript(is place: Desk.AskPlace) -> Bool {
            get { self == place }
            set { if newValue { self = place } else if self == place { self = nil } }
        }
    }
#endif
