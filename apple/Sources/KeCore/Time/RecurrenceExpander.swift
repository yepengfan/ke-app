import Foundation

extension Recurrence {
    /// 到 end 为止，是不是每一次都已经排完了。没有尽头的永远不算。
    func isFinished(from first: EventTime, before end: Date, seenIn zone: TimeZone) -> Bool {
        switch self.end {
        case .never: false
        case .until(let date): date < end
        case .count(let count): RecurrenceExpander.times(of: first, self, before: end, seenIn: zone).count == count
        }
    }
}

/// 按规则推算每一次原本排在什么时候，不管有没有被删掉或单独改过。
///
/// 不用 Foundation 的 Calendar.RecurrenceRule：实测“每月的每个周五”只给第一个，有的规则还会直接崩溃。
/// 这里一天一天往后看，合不合规则一目了然。
enum RecurrenceExpander {
    /// 从第一次到 end 之前，每一次的时间。钟面时间在日程自己的时区里推算，所以夏令时前后都是同一个钟点。
    static func times(of first: EventTime, _ rule: Recurrence, before end: Date, seenIn zone: TimeZone) -> [EventTime] {
        starts(of: first, rule, before: end, seenIn: zone).map(first.starting(at:))
    }

    private static func starts(
        of first: EventTime, _ rule: Recurrence, before end: Date, seenIn zone: TimeZone
    ) -> [WallTime] {
        let start = first.ownStart
        // 全天和浮动的按人所在的时区算；有时区的按自己的。
        let own = if case .zoned(_, _, let own) = first { own } else { zone }
        let limit = WallTime(end, in: own)
        guard start < limit else { return [] }
        let clock = (hour: start.hour, minute: start.minute, second: Calendar.wall.component(.second, from: start.wall))
        var most = Int.max
        var until: WallTime?
        switch rule.end {
        case .never: break
        case .count(let count): most = count
        case .until(let date): until = WallTime(date, in: own)
        }
        // 第一次永远算数，哪怕它自己不符合规则。
        var result = [start]
        var walk = Walk(from: rule.firstDay(containing: start.day))
        var period: [CalendarDay] = []
        var current: Int?
        /// 一段（周、月、年）看完了，按“第几个”挑，再收进结果。返回 false 就是到头了。
        func close() -> Bool {
            let picked =
                rule.positions.isEmpty
                ? period
                : rule.positions.map { $0 > 0 ? $0 - 1 : period.count + $0 }.filter(period.indices.contains).sorted()
                    .map { period[$0] }
            period = []
            for day in picked {
                let time = WallTime(day: day, hour: clock.hour, minute: clock.minute, second: clock.second)
                guard time > start else { continue }
                guard result.count < most, time < limit, until.map({ time <= $0 }) ?? true else { return false }
                result.append(time)
            }
            return true
        }
        while true {
            let index = rule.period(of: walk, since: start.day)
            if index != current {
                guard close() else { break }
                // 这一段从头到尾都在范围外面，不用再看。
                if walk.day > limit.day { break }
                current = index
            }
            if index % rule.interval == 0, rule.matches(walk, start.day) { period.append(walk.day) }
            walk.advance()
        }
        return result
    }

    /// 往后走的一天，带着判断规则要用的数字。每个月只问一次 Calendar。
    struct Walk {
        private(set) var day: CalendarDay
        /// 从起点走了几天。
        private(set) var count = 0
        private(set) var weekday: Int
        private(set) var dayOfYear: Int
        private(set) var daysInMonth: Int
        private(set) var daysInYear: Int

        init(from day: CalendarDay) {
            self.day = day
            weekday = day.weekday
            let january = CalendarDay(year: day.year, month: 1, day: 1)
            dayOfYear = january.days(to: day) + 1
            daysInMonth = Self.length(day)
            daysInYear = january.days(to: CalendarDay(year: day.year + 1, month: 1, day: 1))
        }

        private static func length(_ day: CalendarDay) -> Int {
            Calendar.wall.range(of: .day, in: .month, for: day.wall)?.count ?? 30
        }

        mutating func advance() {
            count += 1
            weekday = weekday % 7 + 1
            dayOfYear += 1
            guard day.day == daysInMonth else {
                day = CalendarDay(checkedYear: day.year, month: day.month, day: day.day + 1)
                return
            }
            day = day.adding(days: 1)
            daysInMonth = Self.length(day)
            if day.month == 1 {
                dayOfYear = 1
                daysInYear = day.days(to: CalendarDay(year: day.year + 1, month: 1, day: 1))
            }
        }
    }
}

extension Recurrence {
    /// 第一次所在的那一段从哪天开始。要从头数，才知道是第几个。
    fileprivate func firstDay(containing day: CalendarDay) -> CalendarDay {
        switch frequency {
        case .daily: day
        case .weekly: day.adding(days: -((day.weekday - (weekStart ?? 1) + 7) % 7))
        case .monthly: CalendarDay(year: day.year, month: day.month, day: 1)
        case .yearly: CalendarDay(year: day.year, month: 1, day: 1)
        }
    }

    /// 从第一次那一段起，这一天在第几段。
    fileprivate func period(of walk: RecurrenceExpander.Walk, since start: CalendarDay) -> Int {
        switch frequency {
        case .daily: walk.count
        case .weekly: walk.count / 7
        case .monthly: (walk.day.year - start.year) * 12 + walk.day.month - start.month
        case .yearly: walk.day.year - start.year
        }
    }

    fileprivate func matches(_ walk: RecurrenceExpander.Walk, _ start: CalendarDay) -> Bool {
        let day = walk.day
        func has(_ list: [Int], _ value: Int, of total: Int) -> Bool { list.contains(value) || list.contains(value - total - 1) }
        if !months.isEmpty, !months.contains(day.month) { return false }
        if !daysOfMonth.isEmpty, !has(daysOfMonth, day.day, of: walk.daysInMonth) { return false }
        if !daysOfYear.isEmpty, !has(daysOfYear, walk.dayOfYear, of: walk.daysInYear) { return false }
        if !weeksOfYear.isEmpty {
            let week = Calendar.wall.component(.weekOfYear, from: day.wall)
            let total = Calendar.wall.range(of: .weekOfYear, in: .yearForWeekOfYear, for: day.wall)?.count ?? 52
            if !has(weeksOfYear, week, of: total) { return false }
        }
        if !weekdays.isEmpty {
            // “第几个”：每年的规则没写月份时按全年数，其他按当月数。
            let isYear = frequency == .yearly && months.isEmpty
            let (place, total) = isYear ? (walk.dayOfYear, walk.daysInYear) : (day.day, walk.daysInMonth)
            let isOne = weekdays.contains { weekday in
                guard weekday.day == walk.weekday else { return false }
                if weekday.ordinal == 0 || frequency == .daily || frequency == .weekly { return true }
                return weekday.ordinal == (place - 1) / 7 + 1 || weekday.ordinal == -((total - place) / 7 + 1)
            }
            if !isOne { return false }
        }
        // 规则没写明的部分，跟着第一次。
        let isPlain = weekdays.isEmpty && daysOfMonth.isEmpty && daysOfYear.isEmpty
        switch frequency {
        case .daily: return true
        case .weekly: return !weekdays.isEmpty || walk.weekday == start.weekday
        case .monthly: return !isPlain || day.day == start.day
        case .yearly:
            if !isPlain { return true }
            if !weeksOfYear.isEmpty { return walk.weekday == start.weekday }
            return day.day == start.day && (!months.isEmpty || day.month == start.month)
        }
    }
}
