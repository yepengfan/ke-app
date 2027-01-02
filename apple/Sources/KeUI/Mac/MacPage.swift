#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// Mac 的画面。上面是标题、按钮和大字，周和月都一样，来回切时不动；下面是一周或者整月。
    struct MacPage: View {
        @Bindable var desk: Desk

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
                    headline.padding(.top, Self.above).overlay(alignment: .topLeading) { clash.offset(y: -3) }
                        .padding(.leading, ColumnLayout.left).padding(.trailing, 40)
                    switch model.page {
                    case .day, .week:
                        dates(size.width).padding(.top, 26)
                        BandRow(desk: desk, width: size.width)
                        TimeGrid(desk: desk, width: size.width, hour: ColumnLayout.hour(window: size.height))
                    case .month(let month):
                        MonthGrid(
                            desk: desk, month: month,
                            size: CGSize(width: size.width, height: max(1, size.height - Self.bar - Self.above - Self.headline)))
                    }
                }
                .overlay(alignment: .topTrailing) { toast.padding(.trailing, ColumnLayout.right).padding(.top, 58) }
            }
            .ignoresSafeArea(edges: .top)
            .foregroundStyle(Color.ink)
            // 加上工具栏，最小窗口是 900x600。
            .frame(minWidth: 900, minHeight: 600 - Self.bar)
            .background { keys }
            .toolbar { tools }
            .onChange(of: model.page) { desk.open = nil }
        }

        private var title: String {
            switch model.page {
            case .day(let day): Say.months(Week(containing: day))
            case .week(let week): Say.months(week)
            case .month(let month): Say.title(month)
            }
        }
        private var isMonth: Bool { model.page.kind == .month }

        // MARK: 接下来

        /// 全画面唯一的大字。点一下看细节。
        private var headline: some View {
            let headline = desk.headline
            return Button {
                if let item = headline.item { desk.go(to: item) } else { Task { await model.showToday() } }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        "\(Text(headline.when).foregroundStyle(Color.nowRed))\(headline.when.isEmpty ? "" : "，")\(headline.name)"
                    )
                    .font(.song(36, bold: true)).lineLimit(1).frame(height: 46)
                    Text(headline.detail.isEmpty ? " " : headline.detail)
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1).frame(height: 18)
                }
            }
            .buttonStyle(Bare())
            .disabled(!headline.isEnabled)
            .accessibilityLabel(headline.spoken)
            .accessibilityIdentifier("next")
        }

        /// 现在正有几件事撞着时，才在大字上面多这一行小字。
        @ViewBuilder private var clash: some View {
            if !isMonth, let clash = desk.next.clash {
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

        // MARK: 日期

        private func dates(_ width: CGFloat) -> some View {
            ZStack(alignment: .topLeading) {
                ForEach(0..<7, id: \.self) { index in
                    let day = model.ruler.day(index)
                    let isToday = index == desk.today
                    VStack(alignment: .leading, spacing: 0) {
                        Text(String(day.day)).font(.song(28))
                            .foregroundStyle(isToday ? Color.nowRed : index < desk.today ? .pastInk : .ink).frame(height: 30)
                        Text(Say.weekday(day)).font(.system(size: 12)).foregroundStyle(isToday ? Color.nowRed : .soft).frame(
                            height: 16)
                    }
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: "\(Say.monthDay(day)) \(Say.weekday(day))"))
                    .accessibilityValue(isToday ? String(localized: "今天") : "")
                    .accessibilityAddTraits(.isHeader)
                    .offset(x: ColumnLayout.left + CGFloat(index) * ColumnLayout.column(width))
                }
            }
            .frame(width: width, height: 60, alignment: .topLeading)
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
            ToolbarSpacer(.flexible, placement: .primaryAction)
            // 写着要去的地方。
            ToolbarItem(placement: .primaryAction) {
                Button(isMonth ? "周" : "月") { desk.flip() }
                    .help(isMonth ? "看这一周（⌘2）" : "看整月（⌘3）")
                    .accessibilityLabel(isMonth ? "看这一周" : "看整月")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItemGroup(placement: .primaryAction) {
                Button(isMonth ? "上个月" : "上一周", systemImage: "chevron.left") { step(-1) }
                    .help(isMonth ? "上个月（⌘←）" : "上一周（⌘←）")
                Button(isMonth ? "下个月" : "下一周", systemImage: "chevron.right") { step(1) }
                    .help(isMonth ? "下个月（⌘→）" : "下一周（⌘→）")
            }
            .sharedBackgroundVisibility(.hidden)
            // 单独一项：新建的小窗要指着它。
            ToolbarItem(placement: .primaryAction) {
                Button("新建日程", systemImage: "plus") { desk.isAsking.toggle() }
                    .help("新建日程（⌘K 或 N）")
                    .popover(isPresented: $desk.asking[is: .plus], arrowEdge: .leading) { AskBox(desk: desk) }
            }
            .sharedBackgroundVisibility(.hidden)
        }

        private func step(_ pages: Int) { Task { await model.step(pages) } }

        /// 单独一个字母的快捷键，和拖动时的 esc。菜单里已经有 ⌘K。
        private var keys: some View {
            Group {
                Button("新建日程") { desk.ask() }.keyboardShortcut("n", modifiers: []).disabled(!desk.isFree)
                Button("新建日程") { desk.ask() }.keyboardShortcut("n").disabled(!desk.isFree)
                Button("取消拖动") { desk.letGo() }.keyboardShortcut(.escape, modifiers: []).disabled(
                    desk.held == nil || desk.question != nil)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    extension Desk {
        /// 没有别的小窗开着，单独一个键的快捷键才有用。
        var isFree: Bool { !isAsking && editing == nil && question == nil && model.notice?.isFailure != true }
    }

    extension Desk.AskPlace? {
        /// 小窗开没开在这里。关掉时，不碰已经开在别处的。
        subscript(is place: Desk.AskPlace) -> Bool {
            get { self == place }
            set { if newValue { self = place } else if self == place { self = nil } }
        }
    }
#endif
