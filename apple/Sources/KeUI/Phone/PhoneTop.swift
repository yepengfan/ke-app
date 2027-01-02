#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 最上面的一行。看今天说接下来是什么；看别的日子说这是哪里，右边能回今天。
    struct PhoneTop: View {
        let desk: Desk
        let scale: CGFloat
        let width: CGFloat
        /// 点了“接下来”的那件。
        let show: (DayItem) -> Void

        var body: some View {
            let big = min(1.5, scale)
            let top = desk.topLine
            HStack(spacing: 8 * big) {
                Button {
                    if let item = top.item { show(item) }
                } label: {
                    // 放大的字写不下时，先缩回去一点，还不够才省略。
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array(stride(from: big, to: 1, by: -0.1)), id: \.self) { words(top, $0).fixedSize() }
                        words(top, 1)
                    }
                    .frame(height: Phone.line(scale))
                }
                .buttonStyle(Bare())
                .disabled(top.item == nil)
                .accessibilityLabel(top.spoken)
                .accessibilityHint(top.item == nil ? "" : "看细节")
                .accessibilityIdentifier("top")
                Spacer(minLength: 0)
                if top.isAway {
                    Button {
                        withAnimation { desk.showToday() }
                    } label: {
                        Text("今天").font(.system(size: 16 * big, weight: .medium)).foregroundStyle(Color.nowRed).fixedSize()
                            .padding(.horizontal, 12).frame(maxHeight: .infinity).contentShape(.rect)
                    }
                    .buttonStyle(Bare())
                    .padding(.trailing, -12)
                    .accessibilityHint("回到今天")
                }
            }
            .padding(.horizontal, Phone.margin)
            .frame(width: width, height: Phone.line(scale))
            .overlay(alignment: .topTrailing) {
                if desk.isSample {
                    Text("虚构数据").font(.system(size: 10)).foregroundStyle(Color.soft).padding(.trailing, Phone.margin)
                        .offset(y: -9).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }

        private func words(_ top: TopLine, _ big: CGFloat) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 8 * big) {
                if !top.when.isEmpty { Text(top.when).foregroundStyle(Color.nowRed).fixedSize() }
                Text(top.name).foregroundStyle(Color.ink).lineLimit(1)
                // 没有时间也留着这一格，换天时这行字才不会上下跳。
                Text(top.time.isEmpty ? " " : top.time).font(.system(size: 15 * big)).monospacedDigit()
                    .foregroundStyle(Color.soft).fixedSize()
            }
            .font(.song(20 * big, bold: true))
        }
    }

    /// 一周的日期。红字是今天，圆底是选中的那天。
    struct DayStrip: View {
        let desk: Desk
        let carry: Carry
        let scale: CGFloat
        let width: CGFloat
        let gutter: CGFloat
        let choose: (CalendarDay) -> Void

        private var model: CalendarModel { desk.model }
        private var big: CGFloat { min(1.35, scale) }
        static func height(_ scale: CGFloat) -> CGFloat { 58 * min(1.35, scale) }
        private static func cell(_ width: CGFloat, _ gutter: CGFloat) -> CGFloat { (width - gutter - 8) / 7 }

        /// 手指在周几上，周一是 0。左右边上的也算最近的那天。
        static func weekday(at x: CGFloat, gutter: CGFloat, width: CGFloat) -> Int {
            max(0, min(6, Int(((x - gutter) / cell(width, gutter)).rounded(.down))))
        }

        var body: some View {
            let (page, chosen) = (model.page, model.chosen)
            let number = Numbered.week(Week(containing: chosen))
            Pager(current: number, width: width, isStill: carry.lift != nil) {
                desk.turn(($0 - number) * 7, from: page, on: chosen)
            } page: { index in
                let monday = Numbered.week(index).monday
                HStack(spacing: 0) {
                    Text("\(String((index == number ? chosen : monday).month))月").font(.system(size: 13 * big))
                        .foregroundStyle(Color.soft).fixedSize()
                        .frame(width: gutter - 8, height: 34 * big, alignment: .trailing).padding(.trailing, 8)
                        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
                        .accessibilityHidden(true)
                    ForEach(0..<7, id: \.self) { cell(monday.adding(days: $0)).frame(width: Self.cell(width, gutter)) }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: Self.height(scale))
        }

        private func cell(_ day: CalendarDay) -> some View {
            let isToday = day == model.today
            let aim = carry.lift?.over.map(model.ruler.day)
            let isPicked = day == (aim ?? model.chosen)
            let isAimed = aim != nil && isPicked
            return Button {
                choose(day)
            } label: {
                VStack(spacing: 2) {
                    Text(Say.weekday(day)).font(.system(size: 11 * big)).foregroundStyle(isToday ? Color.nowRed : .soft)
                        .fixedSize().frame(height: 14 * big)
                    Text(String(day.day)).font(.song(20 * big, bold: isToday || isPicked))
                        .foregroundStyle(
                            isPicked && !isAimed ? Color.paper : isToday ? .nowRed : day < model.today ? .pastInk : .ink
                        )
                        .frame(width: 34 * big, height: 34 * big)
                        .background {
                            if isAimed {
                                Circle().strokeBorder(Color.ink, lineWidth: 1.5)
                            } else if isPicked {
                                (isToday ? Color.nowRed : .ink).clipShape(.circle)
                            }
                        }
                }
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .buttonStyle(Bare())
            .accessibilityLabel(Say.spoken(day, today: model.today))
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityIdentifier("strip-\(day.month)-\(day.day)")
        }
    }

    /// Pages by number, the way a `Pager` counts them.
    enum Numbered {
        private static let origin = CalendarDay(year: 2024, month: 1, day: 1)

        static func day(_ day: CalendarDay) -> Int { origin.days(to: day) }
        static func day(_ number: Int) -> CalendarDay { origin.adding(days: number) }
        static func week(_ week: Week) -> Int { origin.days(to: week.monday) / 7 }
        static func week(_ number: Int) -> Week { Week(containing: origin).adding(weeks: number) }
        static func month(_ month: Month) -> Int { Month(containing: origin).months(to: month) }
        static func month(_ number: Int) -> Month { Month(containing: origin).adding(months: number) }
    }

    /// 底下：日、周、月和加号。刚改过什么，上面多一条撤销。
    struct PhoneBar: View {
        let desk: Desk
        let scale: CGFloat
        /// 屏幕下边系统留了多少。没有圆角的屏幕是 0，按钮自己离下边留一点。
        let safe: CGFloat
        var isHidden = false
        @Environment(\.accessibilityReduceMotion) private var isCalm

        static let height: CGFloat = 50
        private static func foot(_ safe: CGFloat) -> CGFloat { safe == 0 ? 10 : 0 }
        /// 周和月给它留的地方。
        static func room(_ safe: CGFloat) -> CGFloat { height + foot(safe) + 16 }

        var body: some View {
            VStack(spacing: 8) {
                if let toast = desk.toast { paper(toast) }
                HStack(spacing: 10) {
                    HStack(spacing: 0) { ForEach(Page.Kind.allCases, id: \.self, content: tab) }
                        .padding(4)
                        .glassEffect(.regular, in: .capsule)
                    Spacer(minLength: 0)
                    Button {
                        desk.ask()
                    } label: {
                        Image(systemName: "plus").font(.system(size: 21)).foregroundStyle(Color.ink).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityShowsLargeContentViewer { Label("新建日程", systemImage: "plus") }
                    .accessibilityLabel("新建日程")
                    .accessibilitySortPriority(last)
                }
                // 按钮不跟着字变；大字时按住，系统会放大显示。
                .dynamicTypeSize(.large)
                .frame(height: Self.height)
            }
            .padding(.horizontal, Phone.margin)
            .padding(.top, 8)
            .padding(.bottom, Self.foot(safe))
            // 时间轴从按钮后面淡出去，不和按钮叠在一起。
            .background {
                LinearGradient(
                    stops: [
                        .init(color: .paper.opacity(0), location: 0), .init(color: .paper.opacity(0.94), location: 0.4),
                        .init(color: .paper, location: 1),
                    ], startPoint: .top, endPoint: .bottom
                )
                .padding(.bottom, -40)
                .allowsHitTesting(false)
            }
            .opacity(isHidden ? 0 : 1)
        }

        /// 排在时间轴后面，旁白点按钮才不会点到它底下的空白。
        private var last: Double { -Double(7 * DayRuler.day) }

        private func tab(_ kind: Page.Kind) -> some View {
            let isPicked = desk.model.page.kind == kind
            let name = kind.spoken
            return Button {
                desk.show(kind)
            } label: {
                Text(kind.name).font(.system(size: 17, weight: isPicked ? .semibold : .regular)).foregroundStyle(Color.ink)
                    .frame(width: 62, height: 42).background(isPicked ? Color.tabPicked : .clear, in: .capsule)
                    .contentShape(.rect)
            }
            .buttonStyle(Bare())
            .accessibilityLabel(name)
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilitySortPriority(last)
            .accessibilityShowsLargeContentViewer { Text(name) }
        }

        private func paper(_ toast: Desk.Toast) -> some View {
            HStack(spacing: 0) {
                // A change is one line, an explanation as long as it needs.
                Text(toast.text).lineLimit(toast.next == nil ? 4 : scale > 1.2 ? 2 : 1).truncationMode(.middle)
                    .padding(.vertical, 12).padding(.trailing, toast.next == nil ? 18 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("toast")
                if toast.next == .undo {
                    Button("撤销") { Task { await desk.undo() } }
                        .fontWeight(.semibold).padding(.horizontal, 18).frame(minHeight: 46).contentShape(.rect)
                        .buttonStyle(Bare())
                }
            }
            .font(.system(size: 15 * min(1.4, scale)))
            .foregroundStyle(Color.ink)
            .padding(.leading, 18)
            .background(Color.float, in: .rect(cornerRadius: 23))
            .overlay { RoundedRectangle(cornerRadius: 23).strokeBorder(Color.line, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
            .transition(.opacity)
        }
    }
#endif
