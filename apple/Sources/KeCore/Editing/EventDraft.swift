import Foundation

/// 编辑页手里的一份草稿。界面用时刻来选时间，这里负责换回“有时区、浮动、全天”三种写法。
public struct EventDraft: Hashable, Sendable {
    public var title: String
    public var isAllDay: Bool
    public private(set) var start: Date
    public var end: Date
    public var calendar: String
    public var recurrence: Recurrence?
    private let original: Event?
    private let zone: TimeZone

    /// 从下一个整点开始，一小时。
    public init(newIn calendar: String, on day: CalendarDay, now: Date, zone: TimeZone) {
        let clock = WallTime(now, in: zone)
        let next = WallTime(day: day, hour: clock.hour, minute: 0).adding(minutes: 60)
        title = ""
        isAllDay = false
        start = (next.day == day ? next : next.adding(minutes: -60)).date(in: zone)
        end = WallTime(start, in: zone).adding(minutes: 60).date(in: zone)
        self.calendar = calendar
        original = nil
        self.zone = zone
    }

    public init(_ event: Event, zone: TimeZone) {
        let time = event.fields.time
        title = event.fields.title
        isAllDay = time.isAllDay
        let interval = time.interval(in: zone)
        start = interval.start
        // 全天日程的最后一天，而不是第二天零点。
        if case .allDay(_, let last) = time { end = last.start(in: zone) } else { end = interval.end }
        calendar = event.fields.calendar
        recurrence = event.fields.recurrence
        original = event
        self.zone = zone
    }

    /// 改开始时间时，结束跟着走，时长不变。
    public mutating func setStart(_ date: Date) {
        if isAllDay {
            let length = CalendarDay(start, in: zone).days(to: CalendarDay(end, in: zone))
            end = CalendarDay(date, in: zone).adding(days: length).start(in: zone)
        } else {
            end = date.addingTimeInterval(end.timeIntervalSince(start))
        }
        start = date
    }

    public var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && time.isValid
    }

    private var time: EventTime {
        if isAllDay { return .allDay(first: CalendarDay(start, in: zone), last: CalendarDay(end, in: zone)) }
        switch original?.fields.time {
        case .floating: return .floating(start: WallTime(start, in: zone), end: WallTime(end, in: zone))
        case .zoned(_, _, let own): return .timed(start, end, own)
        default: return .timed(start, end, zone)
        }
    }

    public var fields: EventFields {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var fields = original?.fields else {
            return EventFields(title: title, time: time, calendar: calendar, recurrence: recurrence)
        }
        fields.title = title
        fields.time = time
        fields.calendar = calendar
        fields.recurrence = recurrence
        return fields
    }
}
