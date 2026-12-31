import KeCore

/// 横条在某一周里的一段。撞了就换一行。
struct Strip: Equatable {
    let item: DayItem
    /// 从哪天画到哪天，都在这一周里。
    let days: ClosedRange<Int>
    /// 从上往下第几行。
    let lane: Int

    /// 前一周、后一周还有。
    var isBefore: Bool { item.days.lowerBound < days.lowerBound }
    var isAfter: Bool { item.days.upperBound > days.upperBound }

    /// 按给的顺序，一件一件放进第一个有空的行。
    static func lay(_ items: [DayItem], in week: ClosedRange<Int>) -> [Strip] {
        var ends: [Int] = []
        return items.map { item in
            let days = item.days.clamped(to: week)
            let lane = ends.firstIndex { $0 < days.lowerBound } ?? ends.count
            if lane == ends.count { ends.append(days.upperBound) } else { ends[lane] = days.upperBound }
            return Strip(item: item, days: days, lane: lane)
        }
    }

    /// 月视图的一周：先开始的在上面，同一天开始的长的在上面。
    static func month(_ items: [DayItem], week: Int) -> [Strip] {
        let days = week * 7...week * 7 + 6
        let mine = items.filter { $0.isStrip && $0.days.overlaps(days) }
        return lay(mine.sorted { ($0.start, $1.end) < ($1.start, $0.end) }, in: days)
    }
}
