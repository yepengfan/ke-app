import KeCore
import KeLayout
import SwiftUI

/// 全画面唯一的大字。看着这一周时说“接下来”；翻到别的周时说这是哪一周，点一下回来。
struct Headline: Equatable {
    /// 标红的开头：“40 分钟后”“明天 9:30”“下周”。
    var when = ""
    var name: String
    /// 大字下面的小字。
    var detail = ""
    /// 点一下去看哪件；翻到别的周时是空的，点一下回到今天。
    var item: DayItem?
    var isAway = false

    init(_ desk: Desk) {
        let model = desk.model
        if case .week(let week) = model.page, !model.isHome {
            (when, name) = (Say.week(week, today: model.today), Say.dates(week))
            (detail, isAway) = (String(localized: "点一下回到今天"), true)
            return
        }
        guard let first = desk.next.items.first else {
            name = desk.items.isEmpty ? String(localized: "这周没有安排") : String(localized: "这周没有别的事了")
            return
        }
        let ruler = model.homeRuler
        let now = ruler.minutes(model.now)
        let day = ruler.day(first.days.lowerBound)
        when =
            day == model.today
            ? String(localized: "\(Say.span(first.start - now))后")
            : "\(Say.near(day, today: model.today)) \(Say.clock(first.start))"
        name = desk.next.items.map(Say.title).joined(separator: "、")
        let range = first.isStrip ? Say.when(first, in: ruler) : Say.range(first)
        detail = [range, first.place].filter { !$0.isEmpty }.joined(separator: "，")
        item = first
    }

    var isEnabled: Bool { item != nil || isAway }
    var spoken: String { [when, name, detail].filter { !$0.isEmpty }.joined(separator: "，") }
}
