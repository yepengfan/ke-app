#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// Mac 的一周。从上到下：月份、接下来、日期、全天、时间。
    struct MacWeekPage: View {
        @Bindable var desk: Desk
        /// 点开细节的是哪一块。
        @State private var open: ColumnLayout.BlockID?

        /// 工具栏的高度，月份就写在这一条里。
        private static let bar: CGFloat = 52
        private var model: WeekModel { desk.model }

        var body: some View {
            GeometryReader { geo in
                let width = geo.size.width
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        Text(Say.months(model.week)).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                        if desk.isSample { Text("虚构的示例数据").foregroundStyle(Color.soft) }
                    }
                    .font(.system(size: 13)).frame(height: 16)
                    .padding(.leading, ColumnLayout.left).padding(.top, 18)
                    .frame(height: Self.bar, alignment: .top)
                    headline.padding(.top, 14).overlay(alignment: .topLeading) { clash.offset(y: -3) }
                        .padding(.leading, ColumnLayout.left).padding(.trailing, 40)
                    dates(width).padding(.top, 26)
                    BandRow(desk: desk, width: width, open: $open)
                    TimeGrid(desk: desk, width: width, hour: ColumnLayout.hour(window: geo.size.height), open: $open)
                }
                .overlay(alignment: .topTrailing) { toast.padding(.trailing, ColumnLayout.right).padding(.top, 58) }
            }
            .ignoresSafeArea(edges: .top)
            .foregroundStyle(Color.ink)
            // 加上工具栏，最小窗口是 900x600。
            .frame(minWidth: 900, minHeight: 600 - Self.bar)
            .background { keys }
            .navigationTitle("刻")
            // 月份写在页面里，和下面的字左对齐。
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .toolbar { tools }
            .containerBackground(Color.paper, for: .window)
            .onChange(of: model.week) { open = nil }
        }

        // MARK: 接下来

        /// 全画面唯一的大字。点一下看细节。
        private var headline: some View {
            let headline = Headline(desk)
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
            if let clash = desk.next.clash {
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
            ToolbarItemGroup(placement: .primaryAction) {
                Button("上一周", systemImage: "chevron.left") { step(-1) }.help("上一周（⌘←）")
                Button("下一周", systemImage: "chevron.right") { step(1) }.help("下一周（⌘→）")
            }
            .sharedBackgroundVisibility(.hidden)
            // 单独一项：新建的小窗要指着它。
            ToolbarItem(placement: .primaryAction) {
                Button("新建日程", systemImage: "plus") { desk.isAsking.toggle() }
                    .help("新建日程（⌘K 或 N）")
                    .popover(isPresented: $desk.isAsking, arrowEdge: .leading) { AskBox(desk: desk) }
            }
            .sharedBackgroundVisibility(.hidden)
        }

        private func step(_ weeks: Int) { Task { await model.step(weeks: weeks) } }

        /// 单独一个字母的快捷键，和拖动时的 esc。菜单里已经有 ⌘K。
        private var keys: some View {
            Group {
                Button("新建日程") { desk.isAsking = true }.keyboardShortcut("n", modifiers: []).disabled(!isFree)
                Button("新建日程") { desk.isAsking = true }.keyboardShortcut("n").disabled(!isFree)
                Button("取消拖动") { desk.letGo() }.keyboardShortcut(.escape, modifiers: []).disabled(
                    desk.held == nil || desk.question != nil)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        private var isFree: Bool {
            !desk.isAsking && desk.editing == nil && desk.question == nil && model.notice?.isFailure != true
        }
    }
#endif
