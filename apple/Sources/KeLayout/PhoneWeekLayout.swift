import CoreGraphics
import KeCore

/// A week on the iPhone, to look around in: seven rows of the same height. Each has a bar that shows how busy the day is,
/// and the events in order, as many as fit.
public struct PhoneWeekLayout: Equatable {
    public struct Line: Identifiable, Equatable {
        public let item: DayItem
        public let time: String
        public let name: String
        public let origin: CGPoint
        public var id: EventID { item.id }
    }

    public struct Row: Identifiable, Equatable {
        public let day: Int
        public let bar: DayBar
        public fileprivate(set) var lines: [Line] = []
        /// How many did not fit, and where to say so.
        public fileprivate(set) var rest = 0
        public fileprivate(set) var more = CGPoint.zero
        public let height: CGFloat
        public var id: Int { day }
    }

    public private(set) var rows: [Row] = []
    public let scale: CGFloat
    /// Width of the bar, and of the column with the time in front of the names.
    public let room: CGFloat
    public let side: CGFloat
    public let line: CGFloat
    public let font: CGFloat
    public let small: CGFloat

    /// The dates, left of everything.
    public static let column: CGFloat = 60
    public static let top: CGFloat = 9, bar: CGFloat = 8, gap: CGFloat = 6
    /// The colour in front of a line, with the space behind it.
    public static let mark: CGFloat = 8
    /// Between the two columns of a full day.
    private static let between: CGFloat = 10

    /// - height: for the seven rows together. With large letters, or when it is too low, they take what they need and scroll.
    public init(_ items: [DayItem], now: Int, width: CGFloat, height: CGFloat, scale: CGFloat) {
        self.scale = min(1.9, scale)
        room = width - Self.column - Phone.margin
        (line, font, small) = (20 * self.scale, 14 * self.scale, 12 * self.scale)
        side = Words.width("20:00", small) + 6
        let above = Self.top + Self.bar + Self.gap
        let even = (height / 7).rounded(.down)
        let isEven = scale <= 1.3 && even >= above + line + 2
        for day in 0..<7 {
            let all = items.on(day)
            let fit = isEven ? max(1, Int((even - above - 2) / line)) : max(1, all.count)
            var row = Row(
                day: day, bar: DayBar(items, on: day, now: now, width: room, out: 4),
                height: isEven ? even : above + CGFloat(fit) * line + 10)
            // One column as long as it holds them. Otherwise two, the left one first.
            let isDouble = all.count > fit
            let column = isDouble ? (room - Self.between) / 2 : room
            let shown = all.count > 2 * fit ? Array(all.prefix(2 * fit - 1)) : all
            row.rest = all.count - shown.count
            row.more = CGPoint(x: column + Self.between, y: CGFloat(fit - 1) * line)
            row.lines = shown.enumerated().map { index, item in
                Line(
                    item: item, time: item.isStrip ? String(localized: "全天") : Say.clock(item.start),
                    name: Words.fit(Say.title(item), font, column - Self.mark - side),
                    origin: CGPoint(x: index < fit ? 0 : column + Self.between, y: CGFloat(index % fit) * line))
            }
            rows.append(row)
        }
    }
}
