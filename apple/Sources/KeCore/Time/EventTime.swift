import Foundation

/// 一件日程占的时间。三种情况分开写，避免把“全天”当成 24 小时。
public enum EventTime: Hashable, Sendable {
    /// 某个时区里的具体时刻。换到别的时区看，钟点会变。
    case zoned(start: Date, end: Date, zone: TimeZone)
    /// 浮动时间：不管人在哪个时区，都是这个钟点。
    case floating(start: WallTime, end: WallTime)
    /// 全天，first 和 last 两天都算在内。
    case allDay(first: CalendarDay, last: CalendarDay)

    /// 系统日历只精确到秒。
    public static func timed(_ start: Date, _ end: Date, _ zone: TimeZone) -> EventTime {
        func whole(_ date: Date) -> Date {
            Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded())
        }
        return .zoned(start: whole(start), end: whole(end), zone: TimeZone(identifier: zone.identifier) ?? zone)
    }

    public var isAllDay: Bool {
        if case .allDay = self { true } else { false }
    }

    public var isValid: Bool {
        switch self {
        case .zoned(let start, let end, _): start <= end
        case .floating(let start, let end): start <= end
        case .allDay(let first, let last): first <= last
        }
    }

    /// 在某个时区里看，从哪一刻到哪一刻。
    public func interval(in zone: TimeZone) -> DateInterval {
        let (start, end) =
            switch self {
            case .zoned(let start, let end, _): (start, end)
            case .floating(let start, let end): (start.date(in: zone), end.date(in: zone))
            case .allDay(let first, let last): (first.start(in: zone), last.adding(days: 1).start(in: zone))
            }
        return DateInterval(start: start, end: max(start, end))
    }

    /// 是否落在这段时间里。正好在边界上结束的不算；没有长度的日程看它在哪一刻。
    public func overlaps(_ range: DateInterval, in zone: TimeZone) -> Bool {
        let own = interval(in: zone)
        if own.duration == 0 { return own.start >= range.start && own.start < range.end }
        return own.start < range.end && own.end > range.start
    }

    /// 拖动：按看到的钟面移动几天、几分钟。时长不变；跨过夏令时切换时，实际时长也不变。
    public func moved(days: Int = 0, minutes: Int = 0, seenIn zone: TimeZone) -> EventTime {
        switch self {
        case .zoned(let start, let end, let own):
            let newStart = WallTime(start, in: zone).adding(days: days, minutes: minutes).date(in: zone)
            return .timed(newStart, newStart.addingTimeInterval(end.timeIntervalSince(start)), own)
        case .floating(let start, let end):
            return .floating(
                start: start.adding(days: days, minutes: minutes), end: end.adding(days: days, minutes: minutes))
        case .allDay(let first, let last):
            return .allDay(first: first.adding(days: days), last: last.adding(days: days))
        }
    }

    /// 拖动下边缘：只改结束。全天日程按天算。
    public func resized(days: Int = 0, minutes: Int = 0, seenIn zone: TimeZone) -> EventTime {
        switch self {
        case .zoned(let start, let end, let own):
            let newEnd = WallTime(end, in: zone).adding(days: days, minutes: minutes).date(in: zone)
            return .timed(start, max(start, newEnd), own)
        case .floating(let start, let end):
            return .floating(start: start, end: max(start, end.adding(days: days, minutes: minutes)))
        case .allDay(let first, let last):
            return .allDay(first: first, last: max(first, last.adding(days: days)))
        }
    }

    /// 开始在自己时区里的钟面时间。重复规则按它推算。
    var ownStart: WallTime {
        switch self {
        case .zoned(let start, _, let zone): WallTime(start, in: zone)
        case .floating(let start, _): start
        case .allDay(let first, _): WallTime(wall: first.wall)
        }
    }

    /// 是不是同一个钟点、同样长，不管哪一天。
    func hasSameClock(as other: EventTime) -> Bool {
        starting(at: ownStart.adding(days: ownStart.day.days(to: other.ownStart.day))) == other
    }

    /// 重复日程里这一次的标记。
    var key: OccurrenceKey {
        switch self {
        case .zoned(let start, _, _): .instant(start)
        case .floating(let start, _): .wall(start)
        case .allDay(let first, _): .wall(WallTime(wall: first.wall))
        }
    }

    /// 同样的长度，放到另一次的开始上。
    public func starting(at start: WallTime) -> EventTime {
        switch self {
        case .zoned(let oldStart, let end, let zone):
            let date = start.date(in: zone)
            return .timed(date, date.addingTimeInterval(end.timeIntervalSince(oldStart)), zone)
        case .floating(let oldStart, let end):
            return .floating(start: start, end: WallTime(wall: start.wall + end.wall.timeIntervalSince(oldStart.wall)))
        case .allDay(let first, let last):
            return .allDay(first: start.day, last: start.day.adding(days: first.days(to: last)))
        }
    }
}

/// 重复日程里，这一次原本排在什么时候。全天和浮动的不能存成时刻，否则换个时区就对不上了。
public enum OccurrenceKey: Hashable, Sendable {
    case instant(Date)
    case wall(WallTime)

    public func date(in zone: TimeZone) -> Date {
        switch self {
        case .instant(let date): date
        case .wall(let time): time.date(in: zone)
        }
    }

    /// 这一次在日程自己的时区里是几点。
    public func wall(in time: EventTime, seenIn zone: TimeZone) -> WallTime {
        switch (self, time) {
        case (.wall(let wall), _): wall
        case (.instant(let date), .zoned(_, _, let own)): WallTime(date, in: own)
        case (.instant(let date), _): WallTime(date, in: zone)
        }
    }
}
