import Foundation

/// 从周一到周日的一周。
public struct Week: Hashable, Sendable {
    public let monday: CalendarDay

    public init(containing day: CalendarDay) {
        monday = day.adding(days: 1 - day.weekday)
    }

    public init(containing date: Date, in zone: TimeZone) {
        self.init(containing: CalendarDay(date, in: zone))
    }

    public var days: [CalendarDay] { (0..<7).map { monday.adding(days: $0) } }

    public func adding(weeks: Int) -> Week { Week(containing: monday.adding(days: weeks * 7)) }

    /// 这一周的起止时刻。夏令时切换的那一周不是 168 小时。
    public func interval(in zone: TimeZone) -> DateInterval {
        DateInterval(start: monday.start(in: zone), end: monday.adding(days: 7).start(in: zone))
    }
}

/// 一周的日程按天排好：全天的横条，和有钟点的块。只有数字，不管怎么画。
public struct WeekAgenda: Sendable {
    /// 跨天的日程每天一段。
    public struct Block: Identifiable, Hashable, Sendable {
        public struct ID: Hashable, Sendable {
            public let event: EventID
            public let day: CalendarDay
        }
        public let event: Event
        public let day: CalendarDay
        public let start: Date
        public let end: Date
        public let continuesBefore: Bool
        public let continuesAfter: Bool
        /// 重叠时排第几列，和一共要几列。
        public fileprivate(set) var column = 0
        public fileprivate(set) var columns = 1
        public var id: ID { ID(event: event.id, day: day) }
    }

    /// 全天日程在这一周里占哪几天，排在第几行。
    public struct Bar: Identifiable, Hashable, Sendable {
        public let event: Event
        public let days: ClosedRange<Int>
        public let row: Int
        public let continuesBefore: Bool
        public let continuesAfter: Bool
        public var id: EventID { event.id }
    }

    public let week: Week
    public let bars: [Bar]
    public let blocks: [CalendarDay: [Block]]

    public init(week: Week, events: [Event], zone: TimeZone) {
        self.week = week
        let sorted = events.sorted(by: Event.inOrder(in: zone))
        bars = Self.bars(sorted, week)
        var blocks: [CalendarDay: [Block]] = [:]
        for day in week.days { blocks[day] = Self.blocks(sorted, day, zone) }
        self.blocks = blocks
    }

    private static func bars(_ events: [Event], _ week: Week) -> [Bar] {
        var rowEnds: [Int] = []
        return events.compactMap { event in
            guard case .allDay(let first, let last) = event.fields.time else { return nil }
            let from = week.monday.days(to: first)
            let to = week.monday.days(to: last)
            guard from < 7, to >= 0 else { return nil }
            let days = max(from, 0)...min(to, 6)
            let row = rowEnds.firstIndex { $0 < days.lowerBound } ?? rowEnds.count
            if row == rowEnds.count { rowEnds.append(days.upperBound) } else { rowEnds[row] = days.upperBound }
            return Bar(event: event, days: days, row: row, continuesBefore: from < 0, continuesAfter: to > 6)
        }
    }

    private static func blocks(_ events: [Event], _ day: CalendarDay, _ zone: TimeZone) -> [Block] {
        let whole = DateInterval(start: day.start(in: zone), end: day.adding(days: 1).start(in: zone))
        var blocks = events.filter { !$0.fields.time.isAllDay && $0.fields.time.overlaps(whole, in: zone) }.map { event in
            let own = event.fields.time.interval(in: zone)
            return Block(
                event: event, day: day, start: max(own.start, whole.start), end: min(own.end, whole.end),
                continuesBefore: own.start < whole.start, continuesAfter: own.end > whole.end)
        }
        // 互相连着重叠的算一组，组里每件放进第一个空出来的列。
        var group = 0
        var columnEnds: [Date] = []
        for index in blocks.indices {
            if columnEnds.allSatisfy({ $0 <= blocks[index].start }) {
                for member in group..<index { blocks[member].columns = columnEnds.count }
                group = index
                columnEnds = []
            }
            let column = columnEnds.firstIndex { $0 <= blocks[index].start } ?? columnEnds.count
            if column == columnEnds.count {
                columnEnds.append(blocks[index].end)
            } else {
                columnEnds[column] = blocks[index].end
            }
            blocks[index].column = column
        }
        for member in group..<blocks.count { blocks[member].columns = columnEnds.count }
        return blocks
    }
}
