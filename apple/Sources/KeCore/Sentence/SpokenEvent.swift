import Foundation

/// 从一句话里听出来的日程。
public struct SpokenEvent: Hashable, Sendable {
    public var title: String
    public var place = ""
    public var day: CalendarDay
    public var isAllDay = false
    /// 从那天 0:00 起的分钟数。“晚上 12 点”是 1440。
    public var start = 0
    public var length = 0

    public func time(in zone: TimeZone) -> EventTime {
        if isAllDay { return .allDay(first: day, last: day) }
        let from = WallTime(day: day, hour: 0, minute: 0).adding(minutes: start)
        return .timed(from.date(in: zone), from.adding(minutes: length).date(in: zone), zone)
    }

    public func fields(calendar: String, zone: TimeZone) -> EventFields {
        EventFields(title: title, time: time(in: zone), calendar: calendar, place: place.isEmpty ? nil : Place(place))
    }
}

/// 听懂了多少。听不懂就说原因，不乱加。
public enum Heard: Hashable, Sendable {
    case nothing
    case unclear(Doubt)
    /// isPast：这个时间已经过去。isTomorrow：今天已过，按明天算。
    case event(SpokenEvent, isPast: Bool, isTomorrow: Bool)

    public var event: SpokenEvent? { if case .event(let event, _, _) = self { event } else { nil } }
}

/// 没听懂的原因。怎么说由界面决定。
public enum Doubt: Error, Hashable, Sendable {
    /// “每周三”这样的重复。
    case repeating
    /// 只说了“下周”，没说周几。
    case missingWeekday(String)
    case noSuchDate(month: Int, day: Int)
    case twoDates
    case unclearLength
    case noSuchClock(hour: Int, minute: Int)
    case manyClocks
    case allDayWithClock
    case allDayWithoutDay
    case missingTitle(day: CalendarDay, start: Int?)
    /// 听到了哪天，没听到几点。
    case missingClock(CalendarDay)
    case missingTime
    case backwards
}
