import Foundation

/// 一个月。
public struct Month: Hashable, Sendable {
    public let first: CalendarDay

    public init(containing day: CalendarDay) {
        first = CalendarDay(year: day.year, month: day.month, day: 1)
    }

    public func has(_ day: CalendarDay) -> Bool { (day.year, day.month) == (first.year, first.month) }

    public func adding(months: Int) -> Month {
        Month(containing: CalendarDay(year: first.year, month: first.month + months, day: 1))
    }

    public func months(to other: Month) -> Int {
        (other.first.year - first.year) * 12 + other.first.month - first.month
    }

    /// 月历上占的几周，头尾补满：四到六周。
    public var weeks: [Week] {
        let (start, end) = (Week(containing: first), Week(containing: adding(months: 1).first.adding(days: -1)))
        return (0...start.monday.days(to: end.monday) / 7).map(start.adding(weeks:))
    }
}
