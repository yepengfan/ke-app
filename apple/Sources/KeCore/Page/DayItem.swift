import Foundation

/// 一页的尺子：所有时间都换成“从这一页的第一个周一 0:00 起，钟面上走了几分钟”。
/// 每小时一样长，夏令时切换那天也按 24 格算。更早的事是负数。
public struct DayRuler: Hashable, Sendable {
    public static let day = 24 * 60

    public let monday: CalendarDay
    public let zone: TimeZone

    public init(week: Week, zone: TimeZone) {
        monday = week.monday
        self.zone = zone
    }

    /// 第几天，周一是 0。
    public static func dayIndex(_ minutes: Int) -> Int { Int((Double(minutes) / Double(day)).rounded(.down)) }

    public func minutes(_ date: Date) -> Int { minutes(WallTime(date, in: zone)) }
    public func date(_ minutes: Int) -> Date {
        WallTime(day: monday, hour: 0, minute: 0).adding(minutes: minutes).date(in: zone)
    }
    public func day(_ index: Int) -> CalendarDay { monday.adding(days: index) }

    public func item(_ event: Event) -> DayItem {
        let (start, end) =
            switch event.fields.time {
            case .zoned(let start, let end, _): (minutes(start), minutes(end))
            case .floating(let start, let end): (minutes(start), minutes(end))
            case .allDay(let first, let last):
                (monday.days(to: first) * Self.day, (monday.days(to: last) + 1) * Self.day)
            }
        // 夏令时往回拨的那一小时里，结束的钟点可能比开始还早。
        return DayItem(event: event, start: start, end: max(start, end))
    }

    private func minutes(_ time: WallTime) -> Int {
        Int((time.wall.timeIntervalSince(monday.wall) / 60).rounded(.down))
    }
}

/// 一件日程在这一页里的位置，按 `DayRuler` 的分钟数。
public struct DayItem: Identifiable, Hashable, Sendable {
    public let event: Event
    public let start: Int
    public let end: Int

    public init(event: Event, start: Int, end: Int) { (self.event, self.start, self.end) = (event, start, end) }

    public var id: EventID { event.id }
    public var title: String { event.fields.title }
    public var place: String { event.fields.place?.name ?? "" }
    public var isAllDay: Bool { event.fields.time.isAllDay }
    /// 画成横条，不占钟点：全天的，和一口气超过一天的。
    public var isStrip: Bool { isAllDay || end - start >= DayRuler.day }
    /// 从哪天到哪天，周一是 0。正好零点结束的，不算进后一天。
    public var days: ClosedRange<Int> {
        DayRuler.dayIndex(start)...DayRuler.dayIndex(max(start, end - 1))
    }

    /// 先看开始，再把长的放前面，最后按名字，保证每次顺序一样。
    static func inOrder(_ left: DayItem, _ right: DayItem) -> Bool {
        if left.start != right.start { return left.start < right.start }
        if left.end != right.end { return left.end > right.end }
        return (left.title, left.id.series) < (right.title, right.id.series)
    }

    public func isPast(at now: Int) -> Bool { end <= now }
    public func isLive(at now: Int) -> Bool { start <= now && end > now && !isStrip }

    /// 跨过两天以上的横条。
    public var isLong: Bool { isStrip && days.count > 1 }

    /// 说好了不去，或者标成“空闲”的，不算接下来的事。
    var isSkipped: Bool { event.fields.availability == .free || isDeclined }
    fileprivate var isDeclined: Bool { event.attendees.contains { $0.isMe && $0.status == .declined } }

    // MARK: 拖动

    /// 拖了几天、几分钟，新的开始是哪一刻。没有上下拖就不动钟点；动了就对齐到整 15 分钟。留在 page 这几天里，nil 是哪天都行。
    public func start(movedBy days: Int, minutes: Int = 0, within page: ClosedRange<Int>?) -> Int {
        let (first, last) = (self.days.lowerBound, self.days.upperBound)
        let page = page ?? min(first, first + days)...max(last, last + days)
        if isStrip { return start + max(page.lowerBound - last, min(page.upperBound - first, days)) * DayRuler.day }
        let day = max(min(page.lowerBound, first), min(max(page.upperBound, first), first + days))
        let old = start - first * DayRuler.day
        let clock = abs(minutes) < Placement.slack ? old : Placement.snap(old + minutes)
        return day * DayRuler.day + max(0, min(DayRuler.day - Placement.step, clock))
    }

    /// Dragged up or down on the time axis of one day, lined up with the quarters. What began the evening before
    /// can be pulled over midnight into this day, and everything else stays in it.
    public func span(draggedOn day: Int, minutes: Int) -> Range<Int> {
        guard !isStrip, abs(minutes) >= Placement.slack else { return start..<end }
        let first = min(days.lowerBound, day) * DayRuler.day
        let start = max(first, min((day + 1) * DayRuler.day - Placement.step, Placement.snap(self.start + minutes)))
        return start..<start + end - self.start
    }

    /// From when to when it would be after dragging all of it, or only one edge.
    public func span(
        dragging part: Placement.Part, days: Int = 0, minutes: Int = 0, within page: ClosedRange<Int>?
    ) -> Range<Int> {
        guard part == .whole else { return Placement.stretched(start..<end, part, by: minutes) }
        let start = start(movedBy: days, minutes: minutes, within: page)
        return start..<start + end - self.start
    }
}

extension [DayItem] {
    /// 某一天里有什么：横条在前，其余按开始时间。横条每天都算；跨夜的只算在开始那天，从上一页跨过来的算在第一天。
    public func on(_ day: Int) -> [DayItem] {
        filter { $0.isStrip ? $0.days.contains(day) : Swift.max(0, $0.days.lowerBound) == day && $0.end >= 0 }
            .sorted {
                if $0.isStrip != $1.isStrip { return $0.isStrip }
                return $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end
            }
    }
}

/// 从现在看，远一点最近的一件跨天的事；没有，就是下一件事。同时开始的一起说。
/// 整天的事系统默认标成“空闲”，所以跨天的和全天的只跳过说好了不去的。
public struct FarAhead: Hashable, Sendable {
    public let items: [DayItem]

    public init(_ all: [DayItem], now: Int) {
        let later = all.filter { $0.start > now && !($0.isStrip ? $0.isDeclined : $0.isSkipped) }
        let long = later.filter(\.isLong)
        let pool = long.isEmpty ? later : long
        let soonest = pool.map(\.start).min()
        items = pool.filter { $0.start == soonest }
    }
}

/// 从现在看，接下来是什么，手头有没有撞着的。
public struct NextUp: Hashable, Sendable {
    public struct Clash: Hashable, Sendable {
        public let items: [DayItem]
        /// 到这一刻，就只剩一件了。
        public let until: Int
    }

    /// 同一刻开始的几件一起说。全天的不算。
    public let items: [DayItem]
    public let clash: Clash?

    public init(_ all: [DayItem], now: Int) {
        let real = all.filter { !$0.isSkipped }
        let later = real.filter { !$0.isAllDay && $0.start > now }
        let soonest = later.map(\.start).min()
        items = later.filter { $0.start == soonest }
        let live = real.filter { $0.isLive(at: now) }
        clash = live.count > 1 ? Clash(items: live, until: live.map(\.end).sorted()[live.count - 2]) : nil
    }
}
