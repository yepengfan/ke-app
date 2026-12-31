#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 七天，从上到下。一天打开，按真实时间排；其余六天收着。月视图的下半只有打开的那一天。
    struct WeekCanvas: View {
        let desk: Desk
        let layout: RowLayout
        let carry: Carry
        let isEarlyShown: Bool
        /// 没有自己打开哪天时，打开的是哪天。
        let home: Int
        let tap: (Int) -> Void
        let show: (DayItem) -> Void
        @Environment(\.accessibilityReduceMotion) private var isStill

        private typealias Row = RowLayout.Row

        var body: some View {
            let ruler = desk.model.ruler
            ZStack(alignment: .topLeading) {
                // 底下一层：分隔线、小时线、空白处。空白点一下就打开那天。
                ForEach(layout.rows) { Ground(row: $0, scale: layout.scale, carry: carry, tap: tap) }
                ForEach(layout.rows) { row in
                    ZStack(alignment: .topLeading) {
                        date(row, ruler.day(row.day))
                        ForEach(row.blocks) { block in
                            PhoneBlock(
                                desk: desk, block: block, ruler: ruler, isFaded: carry.block?.item.id == block.item.id, show: show
                            )
                            .equatable()
                            .offset(x: block.touch.minX, y: block.touch.minY)
                            .transition(.opacity)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(spoken(ruler.day(row.day)))
                    .accessibilitySortPriority(-Double(row.day))
                }
                ForEach(layout.rows) { row in ForEach(Array(row.marks.enumerated()), id: \.offset) { _, mark in line(mark) } }
            }
            .frame(maxWidth: .infinity, minHeight: layout.height, maxHeight: layout.height, alignment: .topLeading)
            .animation(isStill ? nil : .smooth(duration: 0.35), value: layout)
        }

        // MARK: 日期

        /// “3 件已过”“收起”。
        private func tag(_ row: Row) -> String {
            if row.past == 0 { return "" }
            return row.isOpen && isEarlyShown ? String(localized: "收起") : String(localized: "\(String(row.past)) 件已过")
        }

        private func date(_ row: Row, _ day: CalendarDay) -> some View {
            let isToday = row.day == desk.today
            let tint: Color = isToday ? .nowRed : row.day < desk.today ? .pastInk : .ink
            let tag = tag(row)
            let more = tag.isEmpty && row.hidden > 0 ? " +\(row.hidden)" : ""
            let (number, weekday, scale) = (String(day.day), Say.weekday(day), layout.scale)
            return Button {
                tap(row.day)
            } label: {
                Group {
                    if layout.isRoomy {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(number).font(.song(26 * min(1.6, scale))).foregroundStyle(tint)
                            Text(weekday).foregroundStyle(isToday ? Color.nowRed : .soft)
                            Text(tag.isEmpty ? more : tag).foregroundStyle(Color.soft)
                        }
                        .font(.system(size: 12 * scale))
                        .frame(
                            width: row.frame.width - 2 * RowLayout.margin, height: max(1, row.list.minY - row.frame.minY),
                            alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(number).font(.song(26 * scale)).foregroundStyle(tint).frame(height: 24 * scale)
                            HStack(spacing: 0) {
                                Text(weekday).foregroundStyle(isToday ? Color.nowRed : .soft)
                                Text(more).foregroundStyle(Color.soft)
                            }
                            .frame(height: 14 * scale)
                            if !tag.isEmpty {
                                // 细一点的空格，窄栏里才写得下。
                                Text(tag.replacingOccurrences(of: " ", with: "\u{2009}")).foregroundStyle(Color.soft).frame(
                                    height: 14 * scale)
                            }
                        }
                        .font(.system(size: 12 * scale))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.top, row.list.minY - row.frame.minY)
                        .frame(width: RowLayout.column, height: row.frame.height, alignment: .topLeading)
                    }
                }
                .contentShape(.rect)
                .geometryGroup()
            }
            .buttonStyle(Bare())
            .geometryGroup()
            .offset(x: RowLayout.margin, y: row.frame.minY)
            .accessibilityLabel(isToday ? String(localized: "今天，\(spoken(day))") : spoken(day))
            .accessibilityValue(value(row))
            .accessibilityHint(hint(row, isToday: isToday))
            .accessibilityAddTraits(row.isOpen ? .isSelected : [])
            .accessibilityIdentifier("day-\(row.day)")
        }

        private func spoken(_ day: CalendarDay) -> String { "\(Say.monthDay(day)) \(Say.weekday(day))" }

        private func value(_ row: Row) -> String {
            [
                row.isOpen ? String(localized: "已打开") : nil,
                row.count == 0 ? String(localized: "没有日程") : String(localized: "\(String(row.count)) 件日程"),
                row.hidden > 0 ? String(localized: "\(String(row.hidden)) 件没露出来") : nil,
            ].compactMap { $0 }.joined(separator: "，")
        }

        private func hint(_ row: Row, isToday: Bool) -> String {
            if !row.isOpen { return String(localized: "按真实时间打开这一天") }
            if isToday {
                return row.past == 0 ? "" : isEarlyShown ? String(localized: "收起已过的") : String(localized: "露出已过的")
            }
            return row.day == home ? "" : String(localized: "收起")
        }

        // MARK: 现在

        private func line(_ mark: RowLayout.NowMark) -> some View {
            ZStack(alignment: .topLeading) {
                ForEach(Array(mark.lines.enumerated()), id: \.offset) { _, line in
                    Color.nowRed.frame(width: line.width, height: 1).offset(x: line.minX, y: line.minY)
                }
                Color.nowRed.frame(width: 8, height: 8).clipShape(.circle).offset(x: mark.dot.x - 4, y: mark.dot.y - 4)
                if let right = mark.label {
                    Text(Say.clock(desk.now)).font(.system(size: 11 * layout.scale, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Color.nowRed).fixedSize()
                        .frame(width: 100, height: 20, alignment: .trailing).offset(x: right.x - 100, y: right.y - 10)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }

    /// 一天的底：拖到这天时变色，点空白处打开这天。
    private struct Ground: View {
        let row: RowLayout.Row
        let scale: CGFloat
        let carry: Carry
        let tap: (Int) -> Void

        var body: some View {
            Button {
                tap(row.day)
            } label: {
                Color.under.opacity(isTarget ? 1 : 0).frame(width: row.frame.width, height: row.frame.height)
            }
            .buttonStyle(Bare())
            .disabled(row.isOpen)
            .accessibilityHidden(true)
            .offset(y: row.frame.minY)
            if row.frame.minY > 0 {
                Color.line.frame(width: row.frame.width - 2 * RowLayout.margin, height: 1)
                    .offset(x: RowLayout.margin, y: row.frame.minY).accessibilityHidden(true)
            }
            ForEach(row.hours) { hour in
                ZStack(alignment: .trailing) {
                    Color.hair.frame(width: row.list.width, height: 1)
                    if let label = hour.label {
                        Text(label).font(.system(size: 11 * scale)).monospacedDigit().foregroundStyle(Color.soft).fixedSize()
                            .offset(x: -row.list.width - 8)
                    }
                }
                .frame(width: row.list.width, height: 1)
                .geometryGroup()
                .offset(x: row.list.minX, y: hour.y - 0.5)
                .transition(.opacity)
                .accessibilityHidden(true)
            }
        }

        private var isTarget: Bool {
            guard let block = carry.block, carry.to != nil else { return false }
            return carry.day == row.day && (!row.isOpen || block.item.isStrip)
        }
    }
#endif
