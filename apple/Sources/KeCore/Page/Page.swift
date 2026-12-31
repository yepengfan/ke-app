import Foundation

/// 画面上的一页：一周，或者一个月。月历头尾补满整周，所以每一页都从周一开始。
public enum Page: Hashable, Sendable {
    case week(Week)
    case month(Month)

    public enum Kind: Hashable, Sendable { case week, month }

    public init(_ kind: Kind, containing day: CalendarDay) {
        switch kind {
        case .week: self = .week(Week(containing: day))
        case .month: self = .month(Month(containing: day))
        }
    }

    public var kind: Kind {
        switch self {
        case .week: .week
        case .month: .month
        }
    }

    public var weeks: [Week] {
        switch self {
        case .week(let week): [week]
        case .month(let month): month.weeks
        }
    }

    /// 没有选哪天时，从哪天看起：周一，或者 1 号。
    public var first: CalendarDay {
        switch self {
        case .week(let week): week.monday
        case .month(let month): month.first
        }
    }

    /// 画出来的日子，周一是 0。
    public var days: ClosedRange<Int> { 0...weeks.count * 7 - 1 }

    /// 画面上有没有这一天。月历头尾补上的也算。
    public func shows(_ day: CalendarDay) -> Bool { days.contains(weeks[0].monday.days(to: day)) }

    /// 正在说的就是这几天。月历头尾补上的不算。
    public func has(_ day: CalendarDay) -> Bool {
        switch self {
        case .week(let week): Week(containing: day) == week
        case .month(let month): month.has(day)
        }
    }

    public func adding(_ count: Int) -> Page {
        switch self {
        case .week(let week): .week(week.adding(weeks: count))
        case .month(let month): .month(month.adding(months: count))
        }
    }

    func interval(in zone: TimeZone) -> DateInterval {
        let weeks = weeks
        return DateInterval(
            start: weeks[0].monday.start(in: zone), end: weeks[weeks.count - 1].adding(weeks: 1).monday.start(in: zone))
    }
}
