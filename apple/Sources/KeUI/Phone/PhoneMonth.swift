#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 整月，占满屏幕，只用来浏览。格子里写得下几件就写几件。点哪天去哪天。
    struct PhoneMonth: View {
        let desk: Desk
        let scale: CGFloat
        let show: (DayItem) -> Void

        var body: some View {
            let big = min(1.25, scale)
            GeometryReader { geo in
                let (width, safe) = (geo.size.width, geo.safeAreaInsets.bottom)
                let room = geo.size.height - Phone.line(scale) - 20 * big - PhoneBar.room(safe)
                let (page, chosen) = (desk.model.page, desk.model.chosen)
                let number = Numbered.month(Month(containing: page.first))
                VStack(spacing: 0) {
                    PhoneTop(desk: desk, scale: scale, width: width, show: show)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { day in
                            Text(Say.weekday(page.weeks[0].monday.adding(days: day))).font(.system(size: 12 * big))
                                .foregroundStyle(Color.soft).fixedSize().padding(.leading, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, PhoneMonthLayout.side).frame(height: 20 * big, alignment: .top)
                    .accessibilityHidden(true)
                    Pager(current: number, width: width) {
                        desk.turn($0 - number, from: page, on: chosen)
                    } page: { index in
                        MonthGrid(
                            desk: desk, month: Numbered.month(index), isCurrent: index == number, width: width, height: room,
                            scale: scale)
                    }
                    .frame(height: room)
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .bottom) { PhoneBar(desk: desk, scale: scale, safe: safe) }
            }
            .ignoresSafeArea(.keyboard)
        }
    }

    private struct MonthGrid: View {
        let desk: Desk
        let month: Month
        /// 旁边的月只在划的时候看得见，只画不能点。
        let isCurrent: Bool
        let width: CGFloat
        let height: CGFloat
        let scale: CGFloat

        private var model: CalendarModel { desk.model }

        var body: some View {
            let page = Page.month(month)
            let (items, now) = (desk.drawn(on: page), desk.now(on: page))
            let layout = PhoneMonthLayout(
                items, weeks: month.weeks.count, now: now, width: width, height: height, scale: scale)
            ZStack(alignment: .topLeading) {
                ForEach(0..<month.weeks.count, id: \.self) { week in
                    Color.line.frame(width: width, height: 0.5).offset(y: CGFloat(week) * layout.row).accessibilityHidden(true)
                }
                ForEach(layout.cells) { cell in
                    let day = date(cell.day)
                    Group {
                        if isCurrent {
                            Button {
                                desk.visit(day)
                            } label: {
                                face(cell, day, layout, now)
                            }
                            .buttonStyle(Bare())
                            .accessibilityLabel(Say.spoken(day, today: model.today))
                            .accessibilityValue(Say.contents(items, on: cell.day))
                            .accessibilityHint("去这一天")
                            .accessibilityAddTraits(day == model.chosen ? .isSelected : [])
                            .accessibilityIdentifier("day-\(day.month)-\(day.day)")
                            .accessibilitySortPriority(-Double(cell.day))
                        } else {
                            face(cell, day, layout, now)
                        }
                    }
                    .offset(x: cell.frame.minX, y: cell.frame.minY)
                }
                ForEach(layout.bands) { band($0, layout, now).offset(x: $0.frame.minX, y: $0.frame.minY) }
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }

        private func date(_ index: Int) -> CalendarDay { month.weeks[0].monday.adding(days: index) }
        /// 月历头尾补上的别的月。
        private func isOutside(_ day: CalendarDay) -> Bool { !month.has(day) && day != model.today }

        private func face(_ cell: PhoneMonthLayout.Cell, _ day: CalendarDay, _ layout: PhoneMonthLayout, _ now: Int) -> some View
        {
            let isToday = day == model.today
            let isPicked = isCurrent && day == model.chosen
            let (scale, size) = (layout.scale, cell.frame.size)
            return ZStack(alignment: .topLeading) {
                if isPicked { Color.under }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(String(day.day)).font(.song((isToday ? 21 : 19) * scale, bold: isToday))
                        .foregroundStyle(isToday ? Color.nowRed : day < model.today ? .pastInk : .ink)
                    // 每个月的 1 号写上几月，翻到哪里都知道。
                    if day.day == 1, !cell.isRestBeside { small("\(String(day.month))月", layout) }
                    if cell.isRestBeside { small("+\(String(cell.rest))", layout) }
                }
                .fixedSize().frame(height: layout.head - 4).offset(x: 5, y: 3)
                DayBarView(desk: desk, bar: cell.bar, size: layout.bar.size, isPicked: isPicked, now: now)
                    .offset(x: layout.bar.minX, y: layout.bar.minY)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(cell.names) { name($0, size.width - 4, layout, now) }
                    if cell.rest > 0, !cell.isRestBeside {
                        small("+\(String(cell.rest))", layout).frame(height: layout.line).padding(.leading, PhoneMonthLayout.mark)
                    }
                }
                .offset(x: 2, y: cell.top)
            }
            .opacity(isOutside(day) ? 0.5 : 1)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .contentShape(.rect)
        }

        private func small(_ text: LocalizedStringKey, _ layout: PhoneMonthLayout) -> some View {
            Text(text).font(.system(size: layout.font)).foregroundStyle(Color.soft)
        }

        private func tone(_ item: DayItem, _ now: Int) -> Tone { item.isPast(at: now) ? .past : desk.tone(item) }

        private func name(_ name: PhoneMonthLayout.Name, _ width: CGFloat, _ layout: PhoneMonthLayout, _ now: Int) -> some View {
            let tone = tone(name.item, now)
            return Text(name.text).font(.system(size: layout.font)).foregroundStyle(tone.text).fixedSize()
                .padding(.leading, PhoneMonthLayout.mark).frame(width: width, height: layout.line - 2, alignment: .leading)
                .background(alignment: .leading) { tone.bar.frame(width: 2) }
                .background(tone.back).clipShape(.rect(cornerRadius: 2))
                .padding(.bottom, 2)
        }

        private func band(_ band: PhoneMonthLayout.Band, _ layout: PhoneMonthLayout, _ now: Int) -> some View {
            let tone = tone(band.item, now)
            let (left, right): (CGFloat, CGFloat) = (band.isBefore ? 0 : 3, band.isAfter ? 0 : 3)
            let isOutside = isOutside(date(band.days.lowerBound)) && isOutside(date(band.days.upperBound))
            return Text(band.text).font(.system(size: layout.font, weight: band.item.isPast(at: now) ? .regular : .medium))
                .foregroundStyle(tone.text).fixedSize()
                .padding(.leading, band.lead).frame(width: band.frame.width, height: band.frame.height, alignment: .leading)
                .background(alignment: .leading) { if !band.isBefore { tone.bar.frame(width: 3) } }
                .background(tone.back)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right)
                )
                .opacity(isOutside ? 0.5 : 1)
        }
    }
#endif
