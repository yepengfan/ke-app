import Foundation

extension Calendar {
    /// “刻”里所有日期计算用的日历：公历，一周从周一开始。
    public static func ke(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// 只用来推算年月日和钟面时间，没有夏令时。
    static let wall = Calendar.ke(.gmt)
}

/// 日历上的一天，和时区无关。
public struct CalendarDay: Hashable, Comparable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.init(wall: Calendar.wall.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast)
    }

    /// 已经知道是存在的一天，不用再问 Calendar。
    init(checkedYear year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, in zone: TimeZone) {
        let parts = Calendar.ke(zone).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 0
        month = parts.month ?? 0
        day = parts.day ?? 0
    }

    init(wall: Date) {
        self.init(wall, in: .gmt)
    }

    var wall: Date {
        Calendar.wall.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// 这一天在某个时区里从哪一刻开始。有的地方夏令时在零点切换，那天没有 0:00，所以从中午往回找。
    public func start(in zone: TimeZone) -> Date {
        let calendar = Calendar.ke(zone)
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? wall
        return calendar.startOfDay(for: noon)
    }

    public func adding(days: Int) -> CalendarDay {
        CalendarDay(wall: Calendar.wall.date(byAdding: .day, value: days, to: wall) ?? wall)
    }

    public func days(to other: CalendarDay) -> Int {
        Calendar.wall.dateComponents([.day], from: wall, to: other.wall).day ?? 0
    }

    /// 周一是 1，周日是 7。
    public var weekday: Int {
        let sundayFirst = Calendar.wall.component(.weekday, from: wall)
        return sundayFirst == 1 ? 7 : sundayFirst - 1
    }

    public static func < (left: CalendarDay, right: CalendarDay) -> Bool {
        (left.year, left.month, left.day) < (right.year, right.month, right.day)
    }
}

/// 钟面上的时间，和时区无关：“3 月 5 日 9:00”。
public struct WallTime: Hashable, Comparable, Sendable {
    /// 假装在格林尼治时区里的那一刻，只用来推算。
    let wall: Date

    init(wall: Date) {
        self.wall = wall
    }

    public init(day: CalendarDay, hour: Int, minute: Int, second: Int = 0) {
        let parts = DateComponents(
            year: day.year, month: day.month, day: day.day, hour: hour, minute: minute, second: second)
        wall = Calendar.wall.date(from: parts) ?? day.wall
    }

    public init(_ date: Date, in zone: TimeZone) {
        let parts = Calendar.ke(zone).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        wall = Calendar.wall.date(from: parts) ?? date
    }

    public var day: CalendarDay { CalendarDay(wall: wall) }
    public var hour: Int { Calendar.wall.component(.hour, from: wall) }
    public var minute: Int { Calendar.wall.component(.minute, from: wall) }

    /// 夏令时跳过的时间按跳之前的时差算（2:30 变成 3:30）；重复的时间取第一次。
    public func date(in zone: TimeZone) -> Date {
        let parts = Calendar.wall.dateComponents([.year, .month, .day, .hour, .minute, .second], from: wall)
        return Calendar.ke(zone).date(from: parts) ?? wall
    }

    public func adding(days: Int = 0, minutes: Int = 0) -> WallTime {
        WallTime(wall: Calendar.wall.date(byAdding: DateComponents(day: days, minute: minutes), to: wall) ?? wall)
    }

    public static func < (left: WallTime, right: WallTime) -> Bool {
        left.wall < right.wall
    }
}
