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
