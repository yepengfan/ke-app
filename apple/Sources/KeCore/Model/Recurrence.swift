import Foundation

/// 重复规则。字段和系统日历一一对应，读出来再写回去不会丢东西。
public struct Recurrence: Hashable, Sendable {
    public enum Frequency: Hashable, Sendable { case daily, weekly, monthly, yearly }

    public enum End: Hashable, Sendable {
        case never
        /// 一共几次，中间删掉的也算。
        case count(Int)
        /// 最后一次不晚于这一刻。
        case until(Date)
    }

    public struct Weekday: Hashable, Sendable {
        /// 周一是 1，周日是 7。
        public var day: Int
        /// 第几个，-1 是最后一个，0 是每个。
        public var ordinal: Int

        public init(_ day: Int, ordinal: Int = 0) {
            self.day = day
            self.ordinal = ordinal
        }
    }

    public var frequency: Frequency
    public var interval: Int
    public var end: End
    public var weekdays: [Weekday]
    public var daysOfMonth: [Int]
    public var months: [Int]
    public var weeksOfYear: [Int]
    public var daysOfYear: [Int]
    public var positions: [Int]
    /// 一周从星期几算起，周一是 1。只有从别的日子算、而且会影响是哪几天时才记；别处建的日程才会有，系统不让 app 写。
    public private(set) var weekStart: Int?

    public init(
        _ frequency: Frequency, interval: Int = 1, end: End = .never, weekdays: [Weekday] = [], daysOfMonth: [Int] = [],
        months: [Int] = [], weeksOfYear: [Int] = [], daysOfYear: [Int] = [], positions: [Int] = [], weekStart: Int = 1
    ) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.end = end
        self.weekdays = weekdays
        self.daysOfMonth = daysOfMonth
        self.months = months
        self.weeksOfYear = weeksOfYear
        self.daysOfYear = daysOfYear
        self.positions = positions
        // “每两周的周一和周日”：从周日算起和从周一算起，是不同的日子。列出的日子都在分界的同一边，就没有区别。
        let isSplit = weekdays.contains { $0.day < weekStart } && weekdays.contains { $0.day >= weekStart }
        self.weekStart = frequency == .weekly && self.interval > 1 && isSplit ? weekStart : nil
    }

    /// app 写进系统日历以后剩下的样子。
    var written: Recurrence {
        var rule = self
        rule.weekStart = nil
        return rule
    }

    /// “每月”从 29、30、31 日开始时，没有那天的月份排在月底。系统日历存的时候会改写成这样，这里先写好，两边就一致。
    func fitted(to day: CalendarDay) -> Recurrence {
        guard frequency == .monthly, day.day > 28, weekdays.isEmpty, daysOfMonth.isEmpty, months.isEmpty, positions.isEmpty
        else { return self }
        var rule = self
        rule.daysOfMonth = Array(28...day.day)
        rule.positions = [-1]
        return rule
    }

    /// 整组从一天挪到另一天时，规则里写的星期几、几号也要跟着走，不然只有第一次挪了。
    /// 说不准该怎么挪的规则返回 nil。
    func shifted(from old: CalendarDay, to new: CalendarDay) -> Recurrence? {
        guard old != new else { return self }
        var plain = self
        plain.daysOfMonth = []
        plain.positions = []
        if plain != self, plain.fitted(to: old) == self { return plain.fitted(to: new) }
        guard weeksOfYear.isEmpty, daysOfYear.isEmpty, positions.isEmpty else { return nil }
        var rule = self
        if !weekdays.isEmpty {
            let matches = weekdays.indices.filter { weekdays[$0].day == old.weekday }
            guard matches.count == 1, let index = matches.first else { return nil }
            let ordinal = weekdays[index].ordinal
            if ordinal == 0 {
                // “每周一三五”只挪其中一天；挪到已经有的那天，就会少一次，不替用户决定。
                guard frequency != .monthly, frequency != .yearly,
                    !weekdays.contains(where: { $0.day == new.weekday }) || old.weekday == new.weekday
                else { return nil }
            } else {
                guard weekdays.count == 1, frequency == .monthly || months.count <= 1 else { return nil }
            }
            rule.weekdays[index].day = new.weekday
            if ordinal > 0 { rule.weekdays[index].ordinal = (new.day - 1) / 7 + 1 }
            if ordinal < 0 {
                let isLast = new.adding(days: 7).month != new.month
                guard isLast, ordinal == -1 else { return nil }
            }
        }
        if !daysOfMonth.isEmpty {
            guard daysOfMonth == [old.day] else { return nil }
            rule.daysOfMonth = [new.day]
        }
        if !months.isEmpty, old.month != new.month {
            guard months == [old.month] else { return nil }
            rule.months = [new.month]
        }
        return rule.fitted(to: new)
    }
}
