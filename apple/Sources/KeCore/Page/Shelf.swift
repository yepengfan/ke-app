import Foundation

/// What was read last time: a page together with its neighbours.
/// Turning to one of them has something to show at once, and a page being pulled in by a finger is not empty.
struct Shelf: Equatable, Sendable {
    private let ruler: DayRuler
    private let days: Range<Int>
    private let items: [DayItem]

    /// The stretch of whole weeks to read for a page.
    struct Stretch: Sendable {
        let first: Week
        let count: Int
        let zone: TimeZone

        init(around page: Page, in zone: TimeZone) {
            let (before, after) =
                switch page {
                case .day, .week: (page.weeks[0].adding(weeks: -1), page.weeks[0].adding(weeks: 1))
                case .month: (page.adding(-1).weeks[0], page.adding(1).weeks.last ?? page.weeks[0])
                }
            (first, count, self.zone) = (before, before.monday.days(to: after.monday) / 7 + 1, zone)
        }

        var interval: DateInterval {
            DateInterval(start: first.monday.start(in: zone), end: first.adding(weeks: count).monday.start(in: zone))
        }
    }

    init(_ stretch: Stretch, _ events: [Event]) {
        ruler = DayRuler(week: stretch.first, zone: stretch.zone)
        days = 0..<stretch.count * 7
        items = events.map(ruler.item).sorted(by: DayItem.inOrder)
    }

    func covers(_ page: Page, in zone: TimeZone) -> Bool {
        let first = offset(of: page)
        return zone == ruler.zone && days.contains(first + page.days.lowerBound) && days.contains(first + page.days.upperBound)
    }

    /// The events of one page, placed by that page's own ruler.
    func items(on page: Page) -> [DayItem] {
        let first = offset(of: page)
        let shown = first + page.days.lowerBound...first + page.days.upperBound
        let shift = first * DayRuler.day
        return items.filter { $0.days.overlaps(shown) }
            .map { DayItem(event: $0.event, start: $0.start - shift, end: $0.end - shift) }
    }

    private func offset(of page: Page) -> Int { ruler.monday.days(to: page.weeks[0].monday) }
}
