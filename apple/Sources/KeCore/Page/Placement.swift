import Foundation

/// Where a new event goes when it is made straight on the calendar, and how a drag changes one.
/// The iPhone and the Mac share these rules. Everything is counted in minutes of a `DayRuler`.
public enum Placement {
    /// Everything lines up with a quarter of an hour, and nothing gets shorter than that.
    public static let step = 15
    /// One slot of the time axis.
    public static let slot = 30
    /// How long a new event is when nobody says.
    public static let length = 60
    /// Smaller movements are a shaky hand, not a change of time.
    static let slack = 8

    static func snap(_ minutes: Int) -> Int { Int((Double(minutes) / Double(step)).rounded()) * step }

    /// Nothing covers all of this half hour, so there is a place to point at.
    public static func isFree(_ slot: Int, among items: [DayItem]) -> Bool {
        !items.contains { !$0.isStrip && $0.start <= slot && $0.end >= slot + Self.slot }
    }

    /// Pointing at a half hour: an hour from there, shortened to fit before the next event.
    public static func gap(at slot: Int, among items: [DayItem]) -> Range<Int> {
        let day = DayRuler.dayIndex(slot)
        let (timed, midnight) = (items.timed(on: day), (day + 1) * DayRuler.day)
        var start = slot
        // An event that ends within this half hour pushes the start to its end, and so does the one right after it.
        while let busy = timed.filter({ $0.start <= start && $0.end > start }).map(\.end).max() {
            let next = (busy + step - 1) / step * step
            // The whole half hour is taken, so it was the empty column beside it: start there and overlap.
            guard next < slot + Self.slot else {
                start = slot
                break
            }
            start = next
        }
        let following = timed.map(\.start).filter { $0 > start }.min() ?? midnight
        return start..<min(midnight, max(start + step, min(start + length, following)))
    }

    /// Drawing a stretch: from the quarter that was pressed to the one let go of, up or down, never into another day.
    public static func drawn(from pressed: Int, to released: Int) -> Range<Int> {
        let start = DayRuler.dayIndex(pressed) * DayRuler.day
        let (end, base) = (start + DayRuler.day, start + (pressed - start) / step * step)
        let to = max(start, min(end, snap(released)))
        return to > base ? base..<to : min(to, base)..<min(end, base + step)
    }

    /// No hour was pointed at, only a day: the first free hour from nine on, or from the next full hour today.
    /// Nothing free before nine in the evening: just that first hour.
    public static func firstHour(on day: Int, among items: [DayItem], now: Int) -> Range<Int> {
        let midnight = day * DayRuler.day
        var from = midnight + 9 * 60
        if day == DayRuler.dayIndex(now) { from = max(from, midnight + ((now - midnight) / 60 + 1) * 60) }
        let timed = items.timed(on: day)
        let free = stride(from: from, through: midnight + 20 * 60, by: slot).first { start in
            !timed.contains { $0.start < start + length && $0.end > start }
        }
        let start = min(free ?? from, midnight + DayRuler.day - length)
        return start..<start + length
    }

    /// What of an event is being dragged.
    public enum Part: Hashable, Sendable { case whole, top, bottom }

    /// One edge moves, the other stays. The edge keeps to its own day, and a quarter of an hour always remains.
    static func stretched(_ span: Range<Int>, _ part: Part, by minutes: Int) -> Range<Int> {
        guard abs(minutes) >= slack else { return span }
        switch part {
        case .whole: return span
        case .top:
            let first = DayRuler.dayIndex(span.lowerBound) * DayRuler.day
            return min(span.upperBound - step, max(first, snap(span.lowerBound + minutes)))..<span.upperBound
        case .bottom:
            let last = (DayRuler.dayIndex(max(span.lowerBound, span.upperBound - 1)) + 1) * DayRuler.day
            return span.lowerBound..<max(span.lowerBound + step, min(last, snap(span.upperBound + minutes)))
        }
    }
}

extension [DayItem] {
    /// What the time axis of a day shows, in the order it is drawn. Last night's event that runs on counts too.
    public func timed(on day: Int) -> [DayItem] { filter { !$0.isStrip && $0.days.contains(day) }.sorted(by: DayItem.inOrder) }
}
