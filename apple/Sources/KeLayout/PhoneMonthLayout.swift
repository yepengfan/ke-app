import CoreGraphics
import KeCore

/// A month on the iPhone, to look around in, as high as the screen: a date, a bar that shows how busy the day is,
/// and as many names as fit. Events over several days run across.
public struct PhoneMonthLayout: Equatable {
    public struct Name: Identifiable, Equatable {
        public let item: DayItem
        /// The cell is narrow: as many letters as fit, without an ellipsis.
        public let text: String
        public var id: EventID { item.id }
    }

    public struct Cell: Identifiable, Equatable {
        public let day: Int
        public let frame: CGRect
        public let bar: DayBar
        public fileprivate(set) var names: [Name] = []
        /// Where the names start, below the bands.
        public fileprivate(set) var top: CGFloat = 0
        public fileprivate(set) var rest = 0
        /// The bands took all the lines, so what is left is counted beside the date.
        public fileprivate(set) var isRestBeside = false
        public var id: Int { day }
    }

    public struct Band: Identifiable, Equatable {
        public let item: DayItem
        public let days: ClosedRange<Int>
        public let frame: CGRect
        public let text: String
        public let lead: CGFloat
        /// Cut by the week before, by the week after.
        public let isBefore: Bool
        public let isAfter: Bool
        public var id: BlockID { BlockID(event: item.id, day: days.lowerBound) }
    }

    public private(set) var cells: [Cell] = []
    public private(set) var bands: [Band] = []
    public let scale: CGFloat
    public let row: CGFloat
    public let head: CGFloat
    public let line: CGFloat
    public let font: CGFloat
    /// The bar inside a cell.
    public let bar: CGRect

    public static let side: CGFloat = 8
    /// The colour in front of a name, with the space behind it.
    public static let mark: CGFloat = 5
    /// From the bar to the first line.
    private static let under: CGFloat = 13

    public init(_ items: [DayItem], weeks: Int, now: Int, width: CGFloat, height: CGFloat, scale: CGFloat) {
        self.scale = min(1.25, scale)
        row = (height / CGFloat(weeks)).rounded(.down)
        (head, line, font) = (31 * self.scale, 16 * self.scale, 11 * self.scale)
        let column = (width - 2 * Self.side) / 7
        bar = CGRect(x: 4, y: head, width: column - 8, height: 6)
        let lines = max(0, Int((row - head - Self.under) / line))
        for week in 0..<weeks {
            let y = CGFloat(week) * row
            let strips = Strip.month(items, week: week)
            for day in week * 7..<week * 7 + 7 {
                let frame = CGRect(x: Self.side + CGFloat(day % 7) * column, y: y, width: column, height: row)
                var cell = Cell(
                    day: day, frame: frame, bar: DayBar(items, on: day, now: now, width: bar.width, out: 2))
                let used = (strips.filter { $0.days.contains(day) }.map(\.lane).max() ?? -1) + 1
                let hidden = strips.count { $0.days.contains(day) && $0.lane >= lines }
                let timed = items.on(day).filter { !$0.isStrip }
                let left = max(0, lines - used)
                let isCut = timed.count > left || hidden > 0
                let shown = isCut ? Array(timed.prefix(max(0, left - 1))) : timed
                cell.rest = timed.count - shown.count + hidden
                cell.isRestBeside = left == 0 && cell.rest > 0
                cell.top = head + Self.under + CGFloat(min(used, lines)) * line
                cell.names = shown.map { Name(item: $0, text: Words.trim(Say.title($0), font, column - 4 - Self.mark - 2)) }
                cells.append(cell)
            }
            for strip in strips where strip.lane < lines {
                let (first, last) = (strip.days.lowerBound % 7, strip.days.upperBound % 7)
                let left = strip.isBefore ? 0 : Self.side + CGFloat(first) * column + 2
                let right = strip.isAfter ? width : Self.side + CGFloat(last + 1) * column - 2
                let lead = strip.isBefore ? Self.side + Self.mark : Self.mark
                bands.append(
                    Band(
                        item: strip.item, days: strip.days,
                        frame: CGRect(
                            x: left, y: y + head + Self.under + CGFloat(strip.lane) * line, width: right - left, height: line - 2),
                        text: Words.trim(Say.title(strip.item), font, right - left - lead - 2), lead: lead,
                        isBefore: strip.isBefore, isAfter: strip.isAfter))
            }
        }
    }
}
