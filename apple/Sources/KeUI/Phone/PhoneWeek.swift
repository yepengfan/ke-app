#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 一周：七天一样高，只用来浏览。每天一条时间条看忙不忙，下面按时间写有什么。点哪天去哪天。
    struct PhoneWeek: View {
        let desk: Desk
        let scale: CGFloat
        let show: (DayItem) -> Void
        @State private var bar: CGFloat = 0

        var body: some View {
            GeometryReader { geo in
                let (width, safe) = (geo.size.width, geo.safeAreaInsets.bottom)
                let axis = 18 * min(1.4, scale)
                let foot = PhoneBar.room(safe)
                let room = geo.size.height - Phone.line(scale) - axis - foot
                let (page, chosen) = (desk.model.page, desk.model.chosen)
                let number = Numbered.week(page.weeks[0])
                VStack(spacing: 0) {
                    PhoneTop(desk: desk, scale: scale, width: width, show: show)
                    WeekAxis(scale: min(1.4, scale), room: width - PhoneWeekLayout.column - Phone.margin)
                        .frame(width: width, height: axis, alignment: .topLeading)
                    Pager(current: number, width: width) {
                        desk.turn($0 - number, from: page, on: chosen)
                    } page: { index in
                        let week = Numbered.week(index)
                        let items = desk.drawn(on: .week(week))
                        let layout = PhoneWeekLayout(
                            items, now: desk.now(on: .week(week)), width: width, height: room, scale: scale)
                        // 大字放不下七天：照样一样的写法，往下滚。
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(layout.rows) { row in
                                    WeekRow(
                                        desk: desk, day: week.monday.adding(days: row.day), row: row, layout: layout,
                                        items: items, now: desk.now(on: .week(week)), width: width)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                        // 有提示时多留一截，周日不会被它盖住。
                        .contentMargins(.bottom, max(foot, bar), for: .scrollContent)
                    }
                }
                .overlay(alignment: .bottom) {
                    PhoneBar(desk: desk, scale: scale, safe: safe)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            bar = $0
                        }
                }
            }
            .ignoresSafeArea(.keyboard)
        }
    }

    /// 时间条上面的几点，整页只写一次。
    private struct WeekAxis: View {
        let scale: CGFloat
        let room: CGFloat

        var body: some View {
            let size = 11 * scale
            ZStack(alignment: .topLeading) {
                ForEach([8, 12, 18, 22], id: \.self) { hour in
                    let text = "\(hour):00"
                    let (width, x) = (Words.width(text, size), DayBar.x(hour * 60, room))
                    Text(verbatim: text).font(.system(size: size)).monospacedDigit().foregroundStyle(Color.soft).fixedSize()
                        .offset(x: PhoneWeekLayout.column + (hour == 8 ? 0 : hour == 22 ? x - width : x - width / 2))
                }
            }
            .accessibilityHidden(true)
        }
    }

    private struct WeekRow: View {
        let desk: Desk
        let day: CalendarDay
        let row: PhoneWeekLayout.Row
        let layout: PhoneWeekLayout
        let items: [DayItem]
        let now: Int
        let width: CGFloat

        var body: some View {
            let isToday = day == desk.model.today
            let isPicked = day == desk.model.chosen
            let big = min(1.3, layout.scale)
            Button {
                desk.visit(day)
            } label: {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(String(day.day)).font(.song(26 * big, bold: isToday))
                            .foregroundStyle(isToday ? Color.nowRed : day < desk.model.today ? .pastInk : .ink)
                            .frame(height: 27 * big)
                        Text(Say.weekday(day)).font(.system(size: 12 * big)).foregroundStyle(isToday ? Color.nowRed : .soft)
                    }
                    .fixedSize()
                    .padding(.leading, Phone.margin).padding(.top, 4)
                    .frame(width: PhoneWeekLayout.column, alignment: .leading)
                    VStack(alignment: .leading, spacing: PhoneWeekLayout.gap) {
                        DayBarView(
                            desk: desk, bar: row.bar, size: CGSize(width: layout.room, height: PhoneWeekLayout.bar),
                            isPicked: isPicked, now: now)
                        ZStack(alignment: .topLeading) {
                            ForEach(row.lines) { line($0).offset(x: $0.origin.x, y: $0.origin.y) }
                            if row.rest > 0 {
                                Text("还有 \(String(row.rest)) 件").font(.system(size: layout.small)).foregroundStyle(Color.soft)
                                    .fixedSize().frame(height: layout.line)
                                    .offset(x: row.more.x + PhoneWeekLayout.mark, y: row.more.y)
                            }
                        }
                    }
                    .padding(.top, PhoneWeekLayout.top)
                }
                .frame(width: width, height: row.height, alignment: .topLeading)
                // 切过来时，认得出刚才看的是哪天。
                .background(isPicked ? Color.under : .clear)
                .overlay(alignment: .top) { Color.line.frame(height: 0.5) }
            }
            .buttonStyle(Bare())
            .accessibilityLabel(Say.spoken(day, today: desk.model.today))
            .accessibilityValue(Say.contents(items, on: row.day))
            .accessibilityHint("去这一天")
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityIdentifier("week-\(day.month)-\(day.day)")
        }

        /// 一行一件：颜色，几点，名字。
        private func line(_ line: PhoneWeekLayout.Line) -> some View {
            let isPast = line.item.isPast(at: now)
            return HStack(spacing: 0) {
                (isPast ? Tone.past : desk.tone(line.item)).bar.frame(width: 3, height: 13 * layout.scale).clipShape(.capsule)
                    .frame(width: PhoneWeekLayout.mark, alignment: .leading)
                Text(line.time).font(.system(size: layout.small)).monospacedDigit().foregroundStyle(Color.soft).fixedSize()
                    .frame(width: layout.side, alignment: .leading)
                Text(line.name).font(.system(size: layout.font)).foregroundStyle(isPast ? Color.pastInk : .ink).fixedSize()
            }
            .frame(height: layout.line)
        }
    }
#endif
