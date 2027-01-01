import Foundation

/// 一周的尺子：所有时间都换成“从这周一 0:00 起，钟面上走了几分钟”。
/// 每小时一样长，夏令时切换那天也按 24 格算。上一周的事是负数。
public struct WeekRuler: Hashable, Sendable {
    public static let day = 24 * 60
    public static let week = 7 * day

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

    public func item(_ event: Event) -> WeekItem {
        let (start, end) =
            switch event.fields.time {
            case .zoned(let start, let end, _): (minutes(start), minutes(end))
            case .floating(let start, let end): (minutes(start), minutes(end))
            case .allDay(let first, let last):
                (monday.days(to: first) * Self.day, (monday.days(to: last) + 1) * Self.day)
            }
        // 夏令时往回拨的那一小时里，结束的钟点可能比开始还早。
        return WeekItem(event: event, start: start, end: max(start, end))
    }

    private func minutes(_ time: WallTime) -> Int {
        Int((time.wall.timeIntervalSince(monday.wall) / 60).rounded(.down))
    }
}

/// 一件日程在这一周里的位置，按 `WeekRuler` 的分钟数。
public struct WeekItem: Identifiable, Hashable, Sendable {
    public let event: Event
    public let start: Int
    public let end: Int

    public init(event: Event, start: Int, end: Int) { (self.event, self.start, self.end) = (event, start, end) }

    public var id: EventID { event.id }
    public var title: String { event.fields.title }
    public var place: String { event.fields.place?.name ?? "" }
    public var isAllDay: Bool { event.fields.time.isAllDay }
    /// 画成横条，不占钟点：全天的，和一口气超过一天的。
    public var isStrip: Bool { isAllDay || end - start >= WeekRuler.day }
    /// 从哪天到哪天，周一是 0。正好零点结束的，不算进后一天。
    public var days: ClosedRange<Int> {
        WeekRuler.dayIndex(start)...WeekRuler.dayIndex(max(start, end - 1))
    }

    public func isPast(at now: Int) -> Bool { end <= now }
    public func isLive(at now: Int) -> Bool { start <= now && end > now && !isStrip }

    /// 说好了不去，或者标成“空闲”的，不算接下来的事。
    var isSkipped: Bool {
        event.fields.availability == .free || event.attendees.contains { $0.isMe && $0.status == .declined }
    }

    // MARK: 拖动

    /// 拖了几天、几分钟，新的开始是哪一刻。没有上下拖就不动钟点；动了就对齐到整 15 分钟。留在这一周里。
    public func start(movedBy days: Int, minutes: Int = 0) -> Int {
        let (first, last) = (self.days.lowerBound, self.days.upperBound)
        if isStrip { return start + max(-last, min(6 - first, days)) * WeekRuler.day }
        let day = max(min(0, first), min(max(6, first), first + days))
        let old = start - first * WeekRuler.day
        let clock = abs(minutes) < 8 ? old : Int((Double(old + minutes) / 15).rounded()) * 15
        return day * WeekRuler.day + max(0, min(WeekRuler.day - 15, clock))
    }
}

/// 从现在看，接下来是什么，手头有没有撞着的。
public struct NextUp: Hashable, Sendable {
    public struct Clash: Hashable, Sendable {
        public let items: [WeekItem]
        /// 到这一刻，就只剩一件了。
        public let until: Int
    }

    /// 同一刻开始的几件一起说。全天的不算。
    public let items: [WeekItem]
    public let clash: Clash?

    public init(_ all: [WeekItem], now: Int) {
        let real = all.filter { !$0.isSkipped }
        let later = real.filter { !$0.isAllDay && $0.start > now }
        let soonest = later.map(\.start).min()
        items = later.filter { $0.start == soonest }
        let live = real.filter { $0.isLive(at: now) }
        clash = live.count > 1 ? Clash(items: live, until: live.map(\.end).sorted()[live.count - 2]) : nil
    }
}
