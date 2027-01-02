import Foundation

/// 画面上的一页：一天，一周，或者一个月。月历头尾补满整周，位置都从第一个周一数起。
public enum Page: Hashable, Sendable {
    case day(CalendarDay)
    case week(Week)
    case month(Month)

    public enum Kind: String, CaseIterable, Hashable, Sendable { case day, week, month }

    public init(_ kind: Kind, containing day: CalendarDay) {
        switch kind {
        case .day: self = .day(day)
        case .week: self = .week(Week(containing: day))
        case .month: self = .month(Month(containing: day))
        }
    }

    public var kind: Kind {
        switch self {
        case .day: .day
        case .week: .week
        case .month: .month
        }
    }

    /// 占了哪几周。一天的那一页，是它所在的那一周。
    public var weeks: [Week] {
        switch self {
        case .day(let day): [Week(containing: day)]
        case .week(let week): [week]
        case .month(let month): month.weeks
        }
    }

    /// 没有选哪天时，从哪天看起：那一天，周一，或者 1 号。
    public var first: CalendarDay {
        switch self {
        case .day(let day): day
        case .week(let week): week.monday
        case .month(let month): month.first
        }
    }

    /// 画出来的日子，第一个周一是 0。
    public var days: ClosedRange<Int> {
        if case .day(let day) = self { return day.weekday - 1...day.weekday - 1 }
        return 0...weeks.count * 7 - 1
    }

    /// 画面上有没有这一天。月历头尾补上的也算。
    public func shows(_ day: CalendarDay) -> Bool { days.contains(weeks[0].monday.days(to: day)) }

    /// 正在说的就是这几天。月历头尾补上的不算。
    public func has(_ day: CalendarDay) -> Bool {
        switch self {
        case .day(let own): own == day
        case .week(let week): Week(containing: day) == week
        case .month(let month): month.has(day)
        }
    }

    public func adding(_ count: Int) -> Page {
        switch self {
        case .day(let day): .day(day.adding(days: count))
        case .week(let week): .week(week.adding(weeks: count))
        case .month(let month): .month(month.adding(months: count))
        }
    }

    /// Where `day` ends up after turning `count` pages: the same weekday, or the same date of another month.
    /// A month without that date gives its last day.
    public func turned(_ count: Int, from day: CalendarDay) -> CalendarDay {
        switch self {
        case .day: return day.adding(days: count)
        case .week: return day.adding(days: count * 7)
        case .month(let month):
            let first = month.adding(months: count).first
            return min(first.adding(days: day.day - 1), month.adding(months: count + 1).first.adding(days: -1))
        }
    }

    func interval(in zone: TimeZone) -> DateInterval {
        let weeks = weeks
        return DateInterval(
            start: weeks[0].monday.start(in: zone), end: weeks[weeks.count - 1].adding(weeks: 1).monday.start(in: zone))
    }
}
