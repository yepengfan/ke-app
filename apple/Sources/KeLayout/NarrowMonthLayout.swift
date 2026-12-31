import CoreGraphics
import KeCore

/// iPhone 月视图上半的整月。每格是日期和时间条，跨天的画成横条。只有数字，不碰界面；尺寸都来自定稿。
public struct NarrowMonthLayout: Equatable {
    public struct Cell: Identifiable, Equatable {
        public let day: Int
        public var frame: CGRect
        public var bar: DayBar
        public var id: Int { day }
    }

    public struct Band: Identifiable, Equatable {
        public let item: DayItem
        public let days: ClosedRange<Int>
        public var frame: CGRect
        /// 放得下才写名字，放不下只画一条细线，名字在下半。
        public var name: String
        /// 断在前一周、后一周的那边。
        public var isBefore: Bool
        public var isAfter: Bool
        public var id: BlockID { BlockID(event: item.id, day: days.lowerBound) }
    }

    public private(set) var cells: [Cell] = []
    public private(set) var bands: [Band] = []
    /// 一周多高。
    public let row: CGFloat
    public let weeks: Int
    /// 时间条在格子里的位置。
    public let bar: CGRect
    /// 日期的字号，和字放大几倍。上半不滚动，字最多放大到 1.25 倍。
    public let number: CGFloat
    public let scale: CGFloat
    private let column: CGFloat

    public var height: CGFloat { row * CGFloat(weeks) }

    /// 格子之间的空，和格子上边到日期的空。
    public static let tail: CGFloat = 8, above: CGFloat = 4
    private static let out: CGFloat = 3, thick: CGFloat = 7

    public static func column(_ width: CGFloat) -> CGFloat { (width - 2 * RowLayout.margin + tail) / 7 }

    /// - room: 大字和周几下面，最多能给上半多高。
    public init(_ items: [DayItem], weeks: Int, now: Int, width: CGFloat, room: CGFloat, scale: CGFloat) {
        self.weeks = weeks
        self.scale = min(1.25, scale)
        let strips = (0..<weeks).map { Strip.month(items, week: $0) }
        let lanes = CGFloat((strips.joined().map(\.lane).max() ?? -1) + 1)
        let (head, line) = (25 * self.scale, 14 * self.scale)
        let base = Self.above + head + Self.thick + 4
        // 每个月每行一样高；有跨天的事就高一点，写得下它的名字。再小的屏幕也留得下几条细线。
        row = max(base + 7, min(max(base + 10, base + max(1, lanes) * (line + 2) + 3), (room / CGFloat(weeks)).rounded(.down)))
        number = 20 * self.scale
        column = Self.column(width)
        bar = CGRect(x: 0, y: Self.above + head, width: column - Self.tail, height: Self.thick)
        for day in 0..<weeks * 7 {
            let place = CGPoint(x: RowLayout.margin + CGFloat(day % 7) * column, y: CGFloat(day / 7) * row)
            let size = CGSize(width: bar.width, height: row)
            cells.append(
                Cell(
                    day: day, frame: CGRect(origin: place, size: size),
                    bar: DayBar(items, on: day, now: now, width: bar.width, out: Self.out)))
        }
        for (week, strips) in strips.enumerated() {
            let count = max(1, CGFloat((strips.map(\.lane).max() ?? -1) + 1))
            let space = max(0, row - base - 1)
            let each = min(line, space / count - 2)
            let isNamed = each >= 13 * self.scale
            let height = isNamed ? each : max(1, min(5, space / count - 1))
            let pitch = isNamed ? height + 2 : min(height + 2, space / count)
            for strip in strips {
                bands.append(band(strip, y: CGFloat(week) * row + base + CGFloat(strip.lane) * pitch, height, isNamed, width))
            }
        }
    }

    private func band(_ strip: Strip, y: CGFloat, _ height: CGFloat, _ isNamed: Bool, _ width: CGFloat) -> Band {
        let start = RowLayout.margin + CGFloat(strip.days.lowerBound % 7) * column
        let end = RowLayout.margin + CGFloat(strip.days.upperBound % 7 + 1) * column - Self.tail
        // 断在前后一周的那边一直伸到屏幕边上。
        let (left, right) = (strip.isBefore ? 0 : start, strip.isAfter ? width : end)
        let room = right - (strip.isBefore ? start : start + 7) - (strip.isAfter ? RowLayout.margin : 3)
        return Band(
            item: strip.item, days: strip.days, frame: CGRect(x: left, y: y, width: right - left, height: height),
            name: isNamed ? Words.fit(Say.title(strip.item), 11 * scale, room) : "", isBefore: strip.isBefore,
            isAfter: strip.isAfter)
    }

    /// 手指在哪一天上。左右边上的也算最近的那天；在月历上面、下面就是 nil。
    public func day(at point: CGPoint) -> Int? {
        guard point.y >= 0, point.y < height else { return nil }
        let index = ((point.x - RowLayout.margin + Self.tail / 2) / column).rounded(.down)
        return Int(point.y / row) * 7 + Int(max(0, min(6, index)))
    }
}
