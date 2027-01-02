import KeCore

/// 全画面唯一的大字。当天和周视图说“接下来”，月视图说远一点最近的一件跨天的事；翻到别处时说这是哪里，点一下回来。
public struct Headline: Equatable {
    /// 标红的开头：“40 分钟后”“明天 9:30”“下周”。
    public private(set) var when = ""
    public private(set) var name: String
    /// 大字下面的小字。
    public private(set) var detail = ""
    /// 点一下去看哪件；翻到别处时是空的，点一下回到今天。
    public private(set) var item: DayItem?
    public private(set) var isAway = false

    /// - ruler: 今天所在那一周的尺子，`next` 按它算。
    public init(week: Week, isEmpty: Bool, next: NextUp, ruler: DayRuler, now: Int) {
        let today = ruler.day(DayRuler.dayIndex(now))
        guard Week(containing: today) == week else {
            self.init(away: Say.week(week, today: today), Say.dates(week))
            return
        }
        self.init(isEmpty ? String(localized: "这周没有安排") : String(localized: "这周没有别的事了"))
        guard let first = next.items.first else { return }
        let day = ruler.day(first.days.lowerBound)
        when =
            day == today
            ? String(localized: "\(Say.span(first.start - now))后") : "\(Say.near(day, today: today)) \(Say.clock(first.start))"
        tell(next.items, first.isStrip ? Say.when(first, in: ruler) : Say.range(first))
    }

    /// Today says what comes next, another day says which one it is.
    public init(day: CalendarDay, next: NextUp, ruler: DayRuler, now: Int) {
        let today = ruler.day(DayRuler.dayIndex(now))
        guard day == today else {
            self.init(away: Say.away(day, today: today), "\(Say.date(day, today: today)) \(Say.weekday(day))")
            return
        }
        self.init(String(localized: "往后没有安排"))
        guard let first = next.items.first else { return }
        let date = ruler.day(first.days.lowerBound)
        when =
            date == today
            ? String(localized: "\(Say.span(first.start - now))后")
            : "\(Say.away(date, today: today)) \(Say.clock(first.start))"
        tell(next.items, first.isStrip ? Say.when(first, in: ruler) : Say.range(first))
    }

    public init(month: Month, ahead: FarAhead, ruler: DayRuler, now: Int) {
        let today = ruler.day(DayRuler.dayIndex(now))
        guard month.has(today) else {
            self.init(away: Say.month(month, today: today), Say.title(month))
            return
        }
        self.init(String(localized: "往后没有安排"))
        guard let first = ahead.items.first else { return }
        let far = Say.away(ruler.day(first.days.lowerBound), today: today)
        when = first.isStrip ? far : "\(far) \(Say.clock(first.start))"
        tell(ahead.items, Say.when(first, in: ruler))
    }

    private init(_ name: String) { self.name = name }

    private init(away: String, _ name: String) {
        (when, self.name, detail, isAway) = (away, name, String(localized: "点一下回到今天"), true)
    }

    /// 就说这几件。
    private mutating func tell(_ items: [DayItem], _ range: String) {
        item = items.first
        name = items.map(Say.title).joined(separator: "、")
        detail = [range, item?.place ?? ""].filter { !$0.isEmpty }.joined(separator: "，")
    }

    public var isEnabled: Bool { item != nil || isAway }
    public var spoken: String { [when, name, detail].filter { !$0.isEmpty }.joined(separator: "，") }
}

/// The one line on top of the iPhone. Today says what comes next; anywhere else it says where that is.
public struct TopLine: Equatable {
    /// In red: “40 分钟后”“下周”.
    public private(set) var when: String
    public private(set) var name: String
    public private(set) var time = ""
    /// The event it talks about.
    public private(set) var item: DayItem?
    public let isAway: Bool

    /// - ruler: of the week today is in, which `next` is counted by.
    public init(_ page: Page, next: NextUp, ruler: DayRuler, now: Int) {
        let today = ruler.day(DayRuler.dayIndex(now))
        isAway = !page.has(today)
        switch page {
        case .day(let day) where isAway:
            when = Say.away(day, today: today)
            name = "\(Say.date(day, today: today)) \(Say.weekday(day))"
        case .day:
            (when, name) = ("", String(localized: "往后没有安排"))
            guard let first = next.items.first else { return }
            let day = ruler.day(first.days.lowerBound)
            when = day == today ? String(localized: "\(Say.span(first.start - now))后") : Say.near(day, today: today)
            (name, time, item) = (next.items.map(Say.title).joined(separator: "、"), Say.clock(first.start), first)
        case .week(let week): (when, name) = (Say.week(week, today: today), Say.dates(week))
        case .month(let month): (when, name) = (Say.month(month, today: today), Say.title(month))
        }
    }

    public var spoken: String { [when, name, time].filter { !$0.isEmpty }.joined(separator: "，") }
}
