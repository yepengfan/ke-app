import Foundation

/// 编辑页手里的一份草稿。界面用时刻来选时间，这里负责换回“有时区、浮动、全天”三种写法。
public struct EventDraft: Hashable, Sendable {
    public var title: String
    public var place: String
    public var notes: String
    public var isAllDay: Bool {
        // An event that never had hours gets one in the morning, not midnight to midnight.
        didSet { if oldValue, !isAllDay, isWholeDays { (start, end) = (hour(9), hour(10)) } }
    }
    public private(set) var start: Date
    public var end: Date
    public var calendar: String
    public var recurrence: Recurrence?
    private let original: Event
    private let zone: TimeZone

    public init(_ event: Event, zone: TimeZone) {
        let time = event.fields.time
        title = event.fields.title
        place = event.fields.place?.name ?? ""
        notes = event.fields.notes ?? ""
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

    public var canSave: Bool { isNamed && time.isValid }
    public var isNamed: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var isWholeDays: Bool { start == hour(0) && end == CalendarDay(end, in: zone).start(in: zone) }
    private func hour(_ hour: Int) -> Date { WallTime(day: CalendarDay(start, in: zone), hour: hour, minute: 0).date(in: zone) }

    private var time: EventTime {
        if isAllDay { return .allDay(first: CalendarDay(start, in: zone), last: CalendarDay(end, in: zone)) }
        switch original.fields.time {
        case .floating: return .floating(start: WallTime(start, in: zone), end: WallTime(end, in: zone))
        case .zoned(_, _, let own): return .timed(start, end, own)
        case .allDay: return .timed(start, end, zone)
        }
    }

    public var fields: EventFields {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var fields = original.fields
        fields.title = title
        fields.time = time
        // Untouched words keep what came with them: the point on the map, blank lines at the end.
        if place != original.fields.place?.name ?? "" {
            let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
            fields.place = place.isEmpty ? nil : Place(place)
        }
        if notes != original.fields.notes ?? "" { fields.notes = notes.isEmpty ? nil : notes }
        fields.calendar = calendar
        fields.recurrence = recurrence
        return fields
    }
}
