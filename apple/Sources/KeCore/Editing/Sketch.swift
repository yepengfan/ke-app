import Foundation

/// A new event while its name is being written straight on the calendar. It is not an event until it is saved.
/// It keeps the day and the time on the clock, so what was pointed at stays put when the time zone changes.
public struct Sketch: Hashable, Codable, Sendable {
    /// Exactly what was typed.
    public var title: String
    public private(set) var day: CalendarDay
    /// Minutes from 0:00 of that day.
    public private(set) var span: Range<Int>

    public init(title: String = "", day: CalendarDay, span: Range<Int>) {
        (self.title, self.day, self.span) = (title, day, span)
    }

    /// - span: minutes of this ruler.
    public init(_ span: Range<Int>, in ruler: DayRuler) {
        let index = DayRuler.dayIndex(span.lowerBound)
        let start = span.lowerBound - index * DayRuler.day
        self.init(day: ruler.day(index), span: start..<start + span.count)
    }

    public var isNamed: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The moments it stands for. On the day the clocks go forward an hour is missing, and the sketch skips it too.
    public func time(in zone: TimeZone) -> EventTime {
        let midnight = WallTime(day: day, hour: 0, minute: 0)
        let start = midnight.adding(minutes: span.lowerBound).date(in: zone)
        let end = midnight.adding(minutes: span.upperBound).date(in: zone)
        let isSquashed = end.timeIntervalSince(start) < Double(Placement.step * 60)
        return .timed(start, isSquashed ? start.addingTimeInterval(Double(span.count) * 60) : end, zone)
    }

    public func fields(calendar: String, zone: TimeZone) -> EventFields {
        EventFields(title: title.trimmingCharacters(in: .whitespacesAndNewlines), time: time(in: zone), calendar: calendar)
    }

    /// Dragged from what it was: all of it, maybe to another day, or one edge. It never leaves its day.
    public func dragged(_ part: Placement.Part, days: Int = 0, minutes: Int) -> Sketch {
        var new = self
        new.day = day.adding(days: days)
        if part != .whole {
            new.span = Placement.stretched(span, part, by: minutes)
        } else if abs(minutes) >= Placement.slack {
            let start = max(0, min(DayRuler.day - span.count, Placement.snap(span.lowerBound + minutes)))
            new.span = start..<start + span.count
        }
        return new
    }

    /// Another stretch of the day, while it is still being drawn.
    public func spanning(_ span: Range<Int>) -> Sketch { Sketch(title: title, day: day, span: span) }
}
