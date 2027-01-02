import Foundation
import KeCore

/// 日期和时间怎么说。两个平台、画面和旁白都用这一份。
public enum Say {
    /// “9:05”。给的是分钟数，多少天以外都行。
    public static func clock(_ minutes: Int) -> String {
        let own = minutes - DayRuler.dayIndex(minutes) * DayRuler.day
        return "\(own / 60):" + String(format: "%02d", own % 60)
    }

    public static func monthDay(_ day: CalendarDay) -> String {
        String(localized: "\(String(day.month)) 月 \(String(day.day)) 日")
    }

    /// 离得远的写上年份，免得看成最近的那一天。
    public static func date(_ day: CalendarDay, today: CalendarDay) -> String {
        abs(today.days(to: day)) > 180 ? String(localized: "\(String(day.year)) 年 \(monthDay(day))") : monthDay(day)
    }

    public static func weekday(_ day: CalendarDay) -> String {
        switch day.weekday {
        case 1: String(localized: "周一")
        case 2: String(localized: "周二")
        case 3: String(localized: "周三")
        case 4: String(localized: "周四")
        case 5: String(localized: "周五")
        case 6: String(localized: "周六")
        default: String(localized: "周日")
        }
    }

    /// 旁白念一个日期：“今天，12 月 30 日 周三”。
    public static func spoken(_ day: CalendarDay, today: CalendarDay) -> String {
        let date = "\(monthDay(day)) \(weekday(day))"
        return day == today ? String(localized: "今天，\(date)") : date
    }

    public static func relative(_ day: CalendarDay, today: CalendarDay) -> String? {
        switch today.days(to: day) {
        case -1: String(localized: "昨天")
        case 0: String(localized: "今天")
        case 1: String(localized: "明天")
        case 2: String(localized: "后天")
        default: nil
        }
    }

    /// 这周说“周五”，下周说“下周五”，再远说日期。
    public static func near(_ day: CalendarDay, today: CalendarDay) -> String {
        if let relative = relative(day, today: today) { return relative }
        switch weeks(to: Week(containing: day), today: today) {
        case 0: return weekday(day)
        case 1: return String(localized: "下\(weekday(day))")
        default: return monthDay(day)
        }
    }

    public static func span(_ minutes: Int) -> String {
        let (hours, rest) = (String(minutes / 60), String(minutes % 60))
        if minutes < 60 { return String(localized: "\(rest) 分钟") }
        return minutes % 60 == 0 ? String(localized: "\(hours) 小时") : String(localized: "\(hours) 小时 \(rest) 分钟")
    }

    // MARK: 一周

    private static func weeks(to week: Week, today: CalendarDay) -> Int {
        Week(containing: today).monday.days(to: week.monday) / 7
    }

    /// “下周”“3 周后”。
    public static func week(_ week: Week, today: CalendarDay) -> String {
        let count = weeks(to: week, today: today)
        switch count {
        case 0: return String(localized: "这周")
        case 1: return String(localized: "下周")
        case -1: return String(localized: "上周")
        case let count where count > 0: return String(localized: "\(String(count)) 周后")
        default: return String(localized: "\(String(-count)) 周前")
        }
    }

    /// “1 月 4 日到 10 日”。
    public static func dates(_ week: Week) -> String {
        let last = week.monday.adding(days: 6)
        let end = last.month == week.monday.month ? String(localized: "\(String(last.day)) 日") : monthDay(last)
        return String(localized: "\(monthDay(week.monday))到 \(end)")
    }

    /// “2026 年 12 月到 2027 年 1 月”。
    public static func months(_ week: Week) -> String {
        let (first, last) = (week.monday, week.monday.adding(days: 6))
        let start = title(Month(containing: first))
        if first.month == last.month { return start }
        let end =
            first.year == last.year
            ? String(localized: "\(String(last.month)) 月") : title(Month(containing: last))
        return String(localized: "\(start)到 \(end)")
    }

    // MARK: 一个月

    /// “下个月”“3 个月后”。
    public static func month(_ month: Month, today: CalendarDay) -> String {
        let count = Month(containing: today).months(to: month)
        switch count {
        case 0: return String(localized: "这个月")
        case 1: return String(localized: "下个月")
        case -1: return String(localized: "上个月")
        case let count where count > 0: return String(localized: "\(String(count)) 个月后")
        default: return String(localized: "\(String(-count)) 个月前")
        }
    }

    /// “2026 年 12 月”。
    public static func title(_ month: Month) -> String {
        String(localized: "\(String(month.first.year)) 年 \(String(month.first.month)) 月")
    }

    /// 后天以内说“明天”，再远说“12 天后”“3 天前”。
    static func away(_ day: CalendarDay, today: CalendarDay) -> String {
        let count = today.days(to: day)
        return relative(day, today: today)
            ?? (count > 0 ? String(localized: "\(String(count)) 天后") : String(localized: "\(String(-count)) 天前"))
    }

    /// 旁白念一天：“3 件日程，下午有空”。
    public static func load(_ items: [DayItem], on day: Int) -> String {
        let count = items.on(day).count
        let all = count == 0 ? String(localized: "没有日程") : String(localized: "\(String(count)) 件日程")
        return [all, DayBar.free(items, on: day)].compactMap { $0 }.joined(separator: "，")
    }

    /// 旁白念一天里有什么：“2 件日程，下午有空，9:30 晨会，看牙”。
    public static func contents(_ items: [DayItem], on day: Int) -> String {
        ([load(items, on: day)] + items.on(day).map { $0.isStrip ? title($0) : "\(clock($0.start)) \(title($0))" })
            .joined(separator: "，")
    }

    // MARK: 一件日程

    public static func title(_ item: DayItem) -> String {
        let title = item.title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? String(localized: "没有名字") : title
    }

    /// 结束在后一天时写明“次日”。正好零点结束的不算跨天。
    public static func end(_ item: DayItem) -> String {
        let clock = clock(item.end)
        return item.days.count > 1 ? String(localized: "次日 \(clock)") : clock
    }

    /// “11:00 到 11:45”。没有长度的只说一个钟点。
    public static func range(_ item: DayItem) -> String {
        item.start == item.end ? clock(item.start) : String(localized: "\(clock(item.start)) 到 \(end(item))")
    }

    /// 跨天的事里，这是第几天。
    static func part(_ item: DayItem, on day: Int) -> String {
        String(localized: "第 \(String(day - item.days.lowerBound + 1)) 天")
    }

    /// 横条在某一天里写什么：“第 2 天”；有钟点的，头一天说几点起，最后一天说到几点。只有一天的不写。
    static func part(_ item: DayItem, seenOn day: Int) -> String {
        if item.days.count == 1 { return "" }
        if !item.isAllDay, day == item.days.lowerBound { return String(localized: "\(clock(item.start)) 起") }
        if !item.isAllDay, day == item.days.upperBound { return String(localized: "到 \(clock(item.end))") }
        return part(item, on: day)
    }

    /// 某一天的单子上写什么时间：“9:30 到 10:00”“全天”“第 2 天，共 3 天”。
    static func time(_ item: DayItem, on day: Int) -> String {
        if !item.isStrip { return range(item) }
        let count = item.days.count
        return count == 1 ? String(localized: "全天") : String(localized: "\(part(item, on: day))，共 \(String(count)) 天")
    }

    /// “12 月 30 日 周三，11:00 到 11:45”。
    public static func when(_ item: DayItem, in ruler: DayRuler) -> String {
        let (first, last) = (ruler.day(item.days.lowerBound), ruler.day(item.days.upperBound))
        let start = "\(monthDay(first)) \(weekday(first))"
        if !item.isStrip { return String(localized: "\(start)，\(range(item))") }
        if !item.isAllDay {
            return String(localized: "\(start) \(clock(item.start)) 到 \(monthDay(last)) \(weekday(last)) \(clock(item.end))")
        }
        let count = item.days.count
        return count > 1
            ? String(localized: "\(monthDay(first)) 到 \(monthDay(last))，共 \(String(count)) 天") : String(localized: "\(start)，全天")
    }

    /// 旁白念的：名字、时间、地点。
    public static func spoken(_ item: DayItem, in ruler: DayRuler) -> String {
        [title(item), when(item, in: ruler), item.place].filter { !$0.isEmpty }.joined(separator: "，")
    }
}
