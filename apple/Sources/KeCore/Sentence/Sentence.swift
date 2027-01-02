import Foundation

/// 一句话新建：“明天下午 3 点 看牙 @仁和口腔”。只认中文说法。
/// 做法是一样一样地从句子里取走：哪天、多久、几点、在哪，剩下的就是名字。
public enum Sentence {
    /// - picked: 在画面上选中的那天。没说哪天，就是它；不给就是最近的那个钟点。
    public static func hear(_ text: String, now: Date, zone: TimeZone, picked: CalendarDay? = nil) -> Heard {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .nothing }
        do {
            var parser = Parser(text: text, now: WallTime(now, in: zone), picked: picked)
            return try parser.parse()
        } catch {
            return .unclear(error)
        }
    }

    /// A name typed on a day of the month, which may say when: “下午 3 点 看牙”.
    /// It stays on that day even when the hour has passed. nil when no time was said: then it is only a name.
    public static func hear(named text: String, on day: CalendarDay, now: Date, zone: TimeZone) -> SpokenEvent? {
        if case .event(let event, _, false) = hear(text, now: now, zone: zone, picked: day) { return event }
        return hear("\(day.month) 月 \(day.day) 日 \(text)", now: now, zone: zone, picked: day).event
    }
}

private struct Parser {
    var text: String
    let now: WallTime
    /// 选中的那天。选中今天，和没有选一样。
    let picked: CalendarDay?
    private var today: CalendarDay { now.day }
    private var minuteNow: Int { now.hour * 60 + now.minute }

    init(text: String, now: WallTime, picked: CalendarDay?) {
        self.text = text
        self.now = now
        self.picked = picked == now.day ? nil : picked
    }

    private static let number = "(\\d{1,2}|[二三四五]?十[一二三四五六七八九]?|[零一二两三四五六七八九])"

    mutating func parse() throws(Doubt) -> Heard {
        if Match.first("每(天|日|周|个?月|年|隔)|工作日", in: text) != nil { throw .repeating }
        let said = try takeDay()
        let isAllDay = take("全天|一整天") != nil
        let length = try takeLength()
        let clocks = try takeClocks()
        let place = take("[@＠]\\s*([^\\s，,]+)")?[1] ?? ""
        let title = rest
        let day = said ?? picked

        if isAllDay {
            if !clocks.isEmpty { throw .allDayWithClock }
            guard let day else { throw .allDayWithoutDay }
            if title.isEmpty { throw .missingTitle(day: day, start: nil) }
            return .event(
                SpokenEvent(title: title, place: place, day: day, isAllDay: true), isPast: day < today, isTomorrow: false)
        }
        guard let first = clocks.first else { throw said.map(Doubt.missingClock) ?? .missingTime }

        var start = first.minutes()
        // “10 点”已过，按晚上算。
        if day == nil || day == today, first.isVague, first.hour < 12, start < 720, start <= minuteNow, start + 720 > minuteNow {
            start += 720
        }
        let isTomorrow = day == nil && start <= minuteNow
        let date = day ?? today.adding(days: isTomorrow ? 1 : 0)
        var end = clocks.count == 2 ? clocks[1].minutes(after: start) : start + (length ?? 60)
        // 跨过零点的，多半从晚上开始。白天开始的，当作写反了。
        let isOvernight = end <= start
        if isOvernight { end += DayRuler.day }
        if end - start > DayRuler.day || clocks.count == 2 && (end - start > 16 * 60 || isOvernight && start < 18 * 60) {
            throw .backwards
        }
        if title.isEmpty { throw .missingTitle(day: date, start: start) }
        let event = SpokenEvent(title: title, place: place, day: date, start: start, length: end - start)
        return .event(event, isPast: today.days(to: date) * DayRuler.day + end <= minuteNow, isTomorrow: isTomorrow)
    }

    // MARK: 哪一天

    private mutating func takeDay() throws(Doubt) -> CalendarDay? {
        let date = try takeDate()
        let weekday = try takeWeekday()
        let relative = takeRelative()
        if let date, let weekday {
            // “1 月 4 日周一”是同一天说了两遍，对得上就行。
            guard date.weekday == weekday.weekday, relative == nil || relative == date else { throw .twoDates }
            return date
        }
        let days = [date, weekday, relative].compactMap { $0 }
        if let first = days.first, days.contains(where: { $0 != first }) { throw .twoDates }
        return days.first
    }

    /// “1 月 3 日”“下个月 5 号”“3 号”。没写年份和月份的，取接下来最近的一天。
    private mutating func takeDate() throws(Doubt) -> CalendarDay? {
        let number = Self.number
        if let found = take("(?:(\\d{4})\\s*年\\s*)?\(number)\\s*月\\s*\(number)\\s*[日号]?") {
            let (month, date) = (found.number(2), found.number(3))
            if let year = found[1].flatMap({ Int($0) }) { return try day(year, month, date) }
            let days = (-1...1).compactMap { try? day(today.year + $0, month, date) }
            // 刚过去几天的，多半是补记；再早就是说明年的。2 月 29 日要往后找到有的那年。
            guard let next = days.first(where: { today.days(to: $0) >= -7 }) ?? leapDay(month, date) else {
                throw .noSuchDate(month: month, day: date)
            }
            return next
        }
        if let found = take("下个?月\\s*\(number)\\s*[号日]?(?![线楼])") {
            let next = CalendarDay(year: today.year, month: today.month + 1, day: 1)
            return try day(next.year, next.month, found.number(1))
        }
        // “5 号线”“两日游”里的不是日期。
        if let found = take("(?!两)\(number)\\s*[号日](?![线楼游])") {
            let date = found.number(1)
            // 看着别的月份说“5 号”，就是那个月的。
            if let picked, !Month(containing: today).has(picked) { return try self.day(picked.year, picked.month, date) }
            for offset in 0...2 {
                let month = CalendarDay(year: today.year, month: today.month + offset, day: 1)
                if let day = try? day(month.year, month.month, date), day >= today { return day }
            }
            throw .noSuchDate(month: today.month, day: date)
        }
        return nil
    }

    private func day(_ year: Int, _ month: Int, _ date: Int) throws(Doubt) -> CalendarDay {
        let day = CalendarDay(year: year, month: month, day: date)
        guard (day.year, day.month, day.day) == (year, month, date) else { throw .noSuchDate(month: month, day: date) }
        return day
    }

    private func leapDay(_ month: Int, _ date: Int) -> CalendarDay? {
        guard month == 2, date == 29 else { return nil }
        return (2...8).lazy.compactMap { try? day(today.year + $0, month, date) }.first
    }

    /// “周五”已经过了就是下周五；说了“这周”就是这周。
    private mutating func takeWeekday() throws(Doubt) -> CalendarDay? {
        let week = "个?(?:周|星期|礼拜)"
        if let found = take("(下+|这|本|上)?\(week)([一二三四五六日天末])") {
            let names = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "日": 7, "天": 7, "末": 6]
            let day = Week(containing: today).monday.adding(days: (names[found[2] ?? ""] ?? 1) - 1)
            switch found[1] {
            case nil: return day < today ? day.adding(days: 7) : day
            case "这", "本": return day
            case "上": return day.adding(days: -7)
            case let next?: return day.adding(days: 7 * next.count)
            }
        }
        if let found = Match.first("(下+)\(week)", in: text) { throw .missingWeekday(found.text) }
        return nil
    }

    private mutating func takeRelative() -> CalendarDay? {
        guard let found = Match.first("大后天|后天|明天|今天|昨天|前天|明早|今早|明晚|今晚", in: text) else { return nil }
        let word = found.text
        let days = ["大后天": 3, "后天": 2, "明天": 1, "明早": 1, "明晚": 1, "昨天": -1, "前天": -2]
        // “明早”“今晚”里的早晚还要用来听几点。
        let left = word.hasSuffix("早") ? "早上" : word.hasSuffix("晚") ? "晚上" : " "
        text = (text as NSString).replacingCharacters(in: found.range, with: left)
        return today.adding(days: days[word] ?? 0)
    }

    // MARK: 多久

    private mutating func takeLength() throws(Doubt) -> Int? {
        let number = Self.number
        guard
            let found = take(
                "\(number)\\s*个?半小时|半个?小时|(\\d+\\.5|\(number))\\s*个?(?:小时|钟头)|(\\d{1,3}|\(number))\\s*分钟|一刻钟")
        else { return nil }
        let length: Int =
            if found.text.hasPrefix("半") {
                30
            } else if found.text == "一刻钟" {
                15
            } else if found[1] != nil {
                found.number(1) * 60 + 30
            } else if let hours = found[2] {
                Double(hours).map { Int($0 * 60) } ?? found.number(2) * 60
            } else {
                found.number(4)
            }
        guard length > 0, length <= DayRuler.day else { throw .unclearLength }
        return length
    }

    // MARK: 几点

    private struct Clock {
        /// “上午”“晚上”，没说就是空的。
        var part: String
        let hour: Int
        let minute: Int
        /// 写成 15:00 这样，不用猜上午下午。
        let isExact: Bool
        var isVague: Bool { part.isEmpty && !isExact }

        /// 从 0:00 起的分钟数。after：另一头的时间，用来猜上午还是下午。
        func minutes(after other: Int? = nil) -> Int {
            var hour = hour
            if part == "下午" || part == "傍晚" || part.contains("晚") {
                if hour < 12 { hour += 12 } else if hour == 12, part.contains("晚") { hour = 24 }
            } else if part == "中午" {
                if hour < 11 { hour += 12 }
            } else if part == "凌晨" {
                if hour == 12 { hour = 0 }
            } else if isVague {
                if let other {
                    // “晚上十一点半到 1 点”：下午 1 点也不够晚，那就是次日 1 点。
                    if hour < 12, hour * 60 + minute <= other, (hour + 12) * 60 + minute > other { hour += 12 }
                } else if (1...7).contains(hour) {
                    hour += 12
                }
            }
            return hour * 60 + minute
        }
    }

    private mutating func takeClocks() throws(Doubt) -> [Clock] {
        let number = Self.number
        let part = "(凌晨|早上|早晨|上午|中午|下午|傍晚|晚上)?"
        let pattern =
            "\(part)\\s*(?:\(number)\\s*[点時时](?!间)\\s*(?:(半|一刻|三刻)|\(number)(?!\\d|\\s*[点時时:：])\\s*分?)?|(\\d{1,2})[:：](\\d{2}))"
        // 取走的地方留个记号，好看出中间是不是只隔着一个“到”。
        let mark = "\u{1}"
        var clocks: [Clock] = []
        for found in Match.all(pattern, in: text).reversed() {
            let hour = found[5] == nil ? found.number(2) : found.number(5)
            let minute =
                switch found[3] {
                case "半": 30
                case "一刻": 15
                case "三刻": 45
                default: found[6] == nil ? found.number(4) : found.number(6)
                }
            clocks.insert(.init(part: found[1] ?? "", hour: hour, minute: minute, isExact: found[5] != nil && hour > 12), at: 0)
            text = (text as NSString).replacingCharacters(in: found.range, with: mark)
        }
        let isJoined = take("\(mark)\\s*(到|至|-|~|－|～)\\s*\(mark)") != nil
        text = text.replacingOccurrences(of: mark, with: " ")

        if let bad = clocks.first(where: { $0.hour > 24 || $0.minute > 59 || $0.hour == 24 && $0.minute > 0 }) {
            throw .noSuchClock(hour: bad.hour, minute: bad.minute)
        }
        if clocks.count > 2 || clocks.count == 2 && !isJoined { throw .manyClocks }
        // “3 点到下午 5 点”，前一个也是下午。
        if clocks.count == 2, clocks[0].part.isEmpty, ["下午", "晚上"].contains(clocks[1].part), clocks[0].hour <= clocks[1].hour {
            clocks[0].part = clocks[1].part
        }
        return clocks
    }

    // MARK: 剩下的是名字

    private var rest: String {
        text.replacingOccurrences(of: "^[\\s，,。、的]+|[\\s，,。、]+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            // 中间取走了几个字，两边的中文接回去。
            .replacingOccurrences(of: "([\\u4e00-\\u9fff]) (?=[\\u4e00-\\u9fff])", with: "$1", options: .regularExpression)
    }

    /// 找到第一处，从句子里取走。
    private mutating func take(_ pattern: String) -> Match? {
        guard let found = Match.first(pattern, in: text) else { return nil }
        text = (text as NSString).replacingCharacters(in: found.range, with: " ")
        return found
    }
}

private struct Match {
    let range: NSRange
    let text: String
    private let groups: [String?]

    subscript(_ group: Int) -> String? { group < groups.count ? groups[group] : nil }

    /// “12”“十二”“两”都是数。没有这一组是 0。
    func number(_ group: Int) -> Int {
        guard let text = self[group] else { return 0 }
        if let value = Int(text) { return value }
        let digits: [Character: Int] = [
            "零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        let parts = text.split(separator: "十", omittingEmptySubsequences: false).map { $0.first.flatMap { digits[$0] } }
        guard parts.count == 2 else { return parts.first.flatMap { $0 } ?? 0 }
        return (parts[0] ?? 1) * 10 + (parts[1] ?? 0)
    }

    static func first(_ pattern: String, in text: String) -> Match? { all(pattern, in: text).first }

    static func all(_ pattern: String, in text: String) -> [Match] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { preconditionFailure("写错了：\(pattern)") }
        let whole = text as NSString
        return expression.matches(in: text, range: NSRange(location: 0, length: whole.length)).map { found in
            Match(
                range: found.range, text: whole.substring(with: found.range),
                groups: (0..<found.numberOfRanges).map {
                    found.range(at: $0).location == NSNotFound ? nil : whole.substring(with: found.range(at: $0))
                })
        }
    }
}
