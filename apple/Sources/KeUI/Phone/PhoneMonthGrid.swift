#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 上半：整月。每一天是一个真正的按钮，点一下换下半的内容。
    struct PhoneMonthGrid: View {
        let desk: Desk
        let carry: Carry
        let month: Month
        let layout: NarrowMonthLayout
        let chosen: Int
        let tap: (Int) -> Void

        var body: some View {
            let ruler = desk.model.ruler
            let items = desk.items
            // 正拖到月历上面：放下会落在哪几天。
            let target = carry.isOver ? carry.block?.item.days.count : nil
            let first = DayRuler.dayIndex(carry.to ?? 0)
            let isTarget = { (day: Int) in target.map { (first..<first + $0).contains(day) } ?? false }
            ZStack(alignment: .topLeading) {
                ForEach(0..<layout.weeks, id: \.self) { week in
                    Color.hair.frame(height: 1).padding(.horizontal, RowLayout.margin).offset(y: CGFloat(week) * layout.row)
                }
                .accessibilityHidden(true)
                ForEach(layout.cells) { cell in
                    let date = ruler.day(cell.day)
                    Button {
                        tap(cell.day)
                    } label: {
                        Face(
                            desk: desk, layout: layout, cell: cell, date: date, isPicked: chosen == cell.day && target == nil,
                            isTarget: isTarget(cell.day), isFaint: isFaint(date))
                    }
                    .buttonStyle(Bare())
                    .offset(x: cell.frame.minX - 4, y: cell.frame.minY)
                    .accessibilityLabel(spoken(date))
                    .accessibilityValue(value(cell.day, items))
                    .accessibilityHint("在下半看这一天")
                    .accessibilityAddTraits(chosen == cell.day ? .isSelected : [])
                    .accessibilitySortPriority(-Double(cell.day))
                    .accessibilityIdentifier("date-\(date.month)-\(date.day)")
                }
                // 横条只是看的，名字在日期那里念。
                ForEach(layout.bands) { band in
                    BandFace(desk: desk, band: band, scale: layout.scale)
                        .opacity(isFaint(ruler.day(band.days.lowerBound)) && isFaint(ruler.day(band.days.upperBound)) ? 0.6 : 1)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                // 框画在最上面，不被横条盖住。
                ForEach(layout.cells.filter { isTarget($0.day) }) { cell in
                    RoundedRectangle(cornerRadius: 7).strokeBorder(Color.ink, lineWidth: 1.5)
                        .padding(.vertical, 1.5)
                        .frame(width: cell.frame.width + 8, height: cell.frame.height)
                        .offset(x: cell.frame.minX - 4, y: cell.frame.minY)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: layout.height, maxHeight: layout.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
        }

        /// 前后月的日子变淡。今天除外。
        private func isFaint(_ date: CalendarDay) -> Bool { !month.has(date) && date != desk.model.today }

        private func spoken(_ date: CalendarDay) -> String {
            let day = "\(Say.monthDay(date)) \(Say.weekday(date))"
            return date == desk.model.today ? String(localized: "今天，\(day)") : day
        }

        private func value(_ day: Int, _ items: [DayItem]) -> String {
            let strips = items.on(day).filter(\.isStrip).map(Say.title)
            return ([Say.load(items, on: day)] + strips).joined(separator: "，")
        }
    }

    /// 周一到周日。
    struct PhoneWeekdays: View {
        let scale: CGFloat
        let width: CGFloat

        var body: some View {
            let monday = CalendarDay(year: 2026, month: 1, day: 5)
            ZStack(alignment: .topLeading) {
                ForEach(0..<7, id: \.self) { index in
                    Text(Say.weekday(monday.adding(days: index))).font(.system(size: 12 * scale)).foregroundStyle(Color.soft)
                        .fixedSize().offset(x: RowLayout.margin + CGFloat(index) * NarrowMonthLayout.column(width))
                }
            }
            .frame(width: width, alignment: .topLeading)
            .accessibilityHidden(true)
        }
    }

    /// 一天：日期和时间条。
    private struct Face: View {
        let desk: Desk
        let layout: NarrowMonthLayout
        let cell: NarrowMonthLayout.Cell
        let date: CalendarDay
        let isPicked: Bool
        let isTarget: Bool
        let isFaint: Bool

        var body: some View {
            let isToday = cell.day == desk.today
            let above = NarrowMonthLayout.above
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 7).fill(Color.under.opacity(isPicked || isTarget ? 1 : 0))
                    .padding(.vertical, 1.5)
                Group {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(date.day)).font(.song(isToday ? layout.number + 3 : layout.number, bold: isToday))
                            .foregroundStyle(isToday ? Color.nowRed : cell.day < desk.today ? .pastInk : .ink)
                        // 每个月的 1 号写上几月，翻到哪里都知道。
                        if date.day == 1 {
                            Text("\(String(date.month))月").font(.system(size: 11 * layout.scale)).foregroundStyle(Color.soft)
                        }
                    }
                    .fixedSize().frame(height: layout.bar.minY - above).offset(y: above)
                    DayBarView(desk: desk, bar: cell.bar, size: layout.bar.size, isPicked: isPicked || isTarget)
                        .offset(y: layout.bar.minY)
                }
                .padding(.leading, 4)
                .opacity(isFaint ? 0.55 : 1)
            }
            .frame(width: cell.frame.width + 8, height: cell.frame.height, alignment: .topLeading)
        }
    }

    /// 跨天的一条。断在前后一周的那边一直伸到屏幕边上。
    private struct BandFace: View {
        let desk: Desk
        let band: NarrowMonthLayout.Band
        let scale: CGFloat

        var body: some View {
            let isPast = band.item.isPast(at: desk.now)
            let tone = isPast ? .past : desk.tone(band.item)
            let radius = min(4, band.frame.height / 2)
            let (left, right) = (band.isBefore ? 0 : radius, band.isAfter ? 0 : radius)
            let isNamed = !band.name.isEmpty
            HStack(spacing: 0) {
                Text(band.name).font(.system(size: 11 * scale, weight: isPast ? .regular : .medium)).foregroundStyle(tone.text)
                    .fixedSize()
            }
            .padding(.leading, band.isBefore ? RowLayout.margin : 7)
            .frame(width: band.frame.width, height: band.frame.height, alignment: .leading)
            .background(alignment: .leading) { if isNamed, !band.isBefore { tone.bar.frame(width: 3) } }
            .background(isNamed ? tone.back : isPast ? .pastBar : tone.bar)
            .clipShape(
                .rect(
                    topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right)
            )
            .offset(x: band.frame.minX, y: band.frame.minY)
        }
    }
#endif
