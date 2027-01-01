import CoreGraphics
import KeCore

/// Mac 的一周：一天一列，时间等距。只算位置和每行写什么字，不管怎么画。尺寸都来自定稿。
public enum ColumnLayout {
    public static let left: CGFloat = 92, right: CGFloat = 32, gap: CGFloat = 8
    static let bandRow: CGFloat = 28
    /// 露出这么多分钟，才写得下一行名字。
    static let strip = 30

    /// 每小时多高。900 高的窗口是 44；更高的窗口把时间拉开，仍然等距。4 的倍数，所以 15 分钟总是整数。
    public static func hour(window: CGFloat) -> CGFloat {
        let room = max(1, min(1.7, (window - 256) / (900 - 256)))
        return (44 * room / 4).rounded(.down) * 4
    }
    public static func column(_ width: CGFloat) -> CGFloat { (width - left - right) / 7 }

    public struct BlockID: Hashable, Sendable {
        public let event: EventID
        public let day: Int
    }

    /// 一件日程在某一天里的样子：在哪里，写哪几行字。
    public struct Block: Identifiable, Equatable {
        public enum Time: Equatable, Sendable { case none, beside, below }
        public let item: WeekItem
        public let day: Int
        public var frame: CGRect
        public var font: CGFloat = 12
        public var line: CGFloat = 16
        public var lead: CGFloat = 10
        public var top: CGFloat = 4
        public var lines: [String] = []
        public var time = Time.none
        /// 叠在另一件上面。
        public var isRaised = false
        /// “现在”的线从这一块的哪里画到哪里。
        public var now: ClosedRange<CGFloat>?

        public var id: BlockID { BlockID(event: item.id, day: day) }
        /// 是从前一天延续过来的。
        public var isContinued: Bool { day > item.days.lowerBound }
        /// 名字有没有写全。
        public var isCut: Bool { lines.joined().filter { $0 != " " } != Say.title(item).filter { $0 != " " } }
    }

    /// 有钟点的日程。跨过零点的，每天一段。moving：正在拖的那件，钟点要一直写着。
    public static func blocks(_ items: [WeekItem], width: CGFloat, hour: CGFloat, now: Int, moving: EventID? = nil) -> [Block] {
        let column = column(width)
        return (0..<7).flatMap { day in
            slices(items, on: day).map { slice in
                let unit = (column - gap) / CGFloat(slice.place.columns)
                let inset = CGFloat(slice.depth) * 8
                let isLast = slice.place.column + slice.place.span == slice.place.columns
                let y = CGFloat(slice.span.lowerBound - day * WeekRuler.day) * hour / 60 + 1
                let frame = CGRect(
                    x: left + CGFloat(day) * column + CGFloat(slice.place.column) * unit + inset, y: y,
                    width: unit * CGFloat(slice.place.span) - (isLast ? 0 : 3) - inset,
                    height: CGFloat(slice.span.count) * hour / 60 - 2)
                let isWhole = slice.shown == slice.span.count
                var block = Block(item: slice.item, day: day, frame: frame, isRaised: slice.depth > 0)
                let isNarrow = slice.place.columns > 1 && slice.place.span == 1 && frame.width < 70
                let edges: Edges = isNarrow ? .narrow : slice.isStacked ? .stacked : .plain
                write(
                    &block, room: isWhole ? frame.height : CGFloat(slice.shown) * hour / 60 - 2, edges,
                    isMoving: moving == slice.item.id)
                // 被盖住的地方不画线，免得穿过上面那一件的字。
                if day == WeekRuler.dayIndex(now), slice.item.isLive(at: now),
                    isWhole || now < slice.span.lowerBound + slice.shown
                {
                    drawNow(&block, at: (CGFloat(now - day * WeekRuler.day) * hour / 60 - y).rounded(), trail: edges.trail)
                }
                return block
            }
        }
    }

    /// 横条：几天就横跨几列，撞了就换一行。
    public static func band(_ items: [WeekItem], width: CGFloat) -> [Block] {
        let column = column(width)
        var rowEnds: [Int] = []
        return items.filter { $0.isStrip && $0.days.overlaps(0...6) }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
            .map { item in
                let days = item.days.clamped(to: 0...6)
                let row = rowEnds.firstIndex { $0 < days.lowerBound } ?? rowEnds.count
                if row == rowEnds.count { rowEnds.append(days.upperBound) } else { rowEnds[row] = days.upperBound }
                let frame = CGRect(
                    x: left + CGFloat(days.lowerBound) * column, y: CGFloat(row) * bandRow,
                    width: CGFloat(days.count) * column - gap, height: 24)
                var block = Block(item: item, day: days.lowerBound, frame: frame)
                write(&block, room: 24, .plain, isMoving: false)
                return block
            }
    }

    // MARK: 重叠

    /// 某一天里的一段。
    private struct Slice {
        let item: WeekItem
        let span: Range<Int>
        var place = Overlap()
        /// 叠了几层，以及被上面的盖住之前露出多少分钟。
        var depth = 0
        var shown: Int
        var isStacked = false
    }

    private static func slices(_ items: [WeekItem], on day: Int) -> [Slice] {
        let whole = day * WeekRuler.day..<(day + 1) * WeekRuler.day
        let slices = items.compactMap { item -> Slice? in
            guard !item.isStrip, item.days.contains(day) else { return nil }
            // 太短的也画出二十分钟，不然看不见。
            let from = max(item.start, whole.lowerBound)
            let span = from..<max(min(item.end, whole.upperBound), from + 20)
            return Slice(item: item, span: span, shown: span.count)
        }
        .sorted { ($0.span.lowerBound, -$0.span.upperBound) < ($1.span.lowerBound, -$1.span.upperBound) }

        let spans = slices.map(\.span)
        return Overlap.groups(spans).flatMap { group in
            let own = group.map { index, place in
                var slice = slices[index]
                slice.place = place
                return slice
            }
            // 同时有三件以上才叠起来。
            return (own.first?.place.columns ?? 0) > 2 ? stacked(own) : own
        }
    }

    /// 三件以上：只分两列，后开始的叠在先开始的上面，缩进一点。先开始的露出开头那一段，正好写名字；
    /// 左边的色条也露着，所以看得出它到几点。开始得太近、写不下名字时，才再加一列。
    private static func stacked(_ group: [Slice]) -> [Slice] {
        var out: [Slice] = []
        var columns = 0
        for var slice in group {
            slice.isStacked = true
            slice.shown = slice.span.count
            var free: Int?
            var best: (column: Int, loss: CGFloat)?
            for column in 0..<columns {
                let under = out.filter { $0.place.column == column && $0.span.upperBound > slice.span.lowerBound }
                guard let latest = under.map(\.span.lowerBound).max() else {
                    free = free ?? column
                    continue
                }
                guard slice.span.lowerBound - latest >= strip else { continue }
                // 盖住名字最短的那一件，长名字留着整块地方。
                let loss = under.map { Words.width(Say.title($0.item), 12) }.max() ?? 0
                if best.map({ loss < $0.loss }) ?? true { best = (column, loss) }
            }
            if let free {
                slice.place = Overlap(column: free)
            } else if columns >= 2, let best {
                slice.place = Overlap(column: best.column)
                for index in out.indices
                where out[index].place.column == best.column && out[index].span.upperBound > slice.span.lowerBound {
                    out[index].shown = min(out[index].shown, slice.span.lowerBound - out[index].span.lowerBound)
                    slice.depth = max(slice.depth, out[index].depth + 1)
                }
            } else {
                slice.place = Overlap(column: columns)
                columns += 1
            }
            out.append(slice)
        }
        let places = Overlap.widened(out.indices.map { ($0, out[$0].place) }, out.map(\.span))
        for (index, place) in places { out[index].place = place }
        return out
    }

    // MARK: 一块里的字

    /// 字离左右两边多远。
    private struct Edges: Equatable {
        let lead: CGFloat
        let trail: CGFloat
        static let plain = Edges(lead: 10, trail: 6), stacked = Edges(lead: 8, trail: 3), narrow = Edges(lead: 7, trail: 2)
    }

    /// 地方不够时先收起时间，名字留到最后。
    private static func write(_ block: inout Block, room: CGFloat, _ edges: Edges, isMoving: Bool) {
        let isNarrow = edges == .narrow
        let item = block.item
        let title = Say.title(item)
        let font: CGFloat = isNarrow ? 11 : 12
        var line: CGFloat = isNarrow ? 15 : 16
        let inner = block.frame.width - edges.lead - edges.trail
        var top: CGFloat = isNarrow ? 3 : 4
        var most = max(1, Int((room - top) / line))
        var rows = Words.rows(title, font, inner)
        if isNarrow, rows.count > most { (line, most) = (13, max(1, Int((room - top) / 13))) }
        // 按词断行写不全、按字断行写得全时，按字断。
        if rows.count > most {
            let tight = Words.rows(title, font, inner, .byLetter)
            if tight.count <= most { rows = tight }
        }
        let need = rows.count
        var count = min(need, most)
        // 横条里不另起一行。从别的周延续过来的，不写钟点，免得看成这周的。
        let hasClock = !item.isAllDay && !(item.isStrip && item.start < 0)
        let isBelow =
            hasClock && !item.isStrip && (isMoving && room >= top + 2 * line - 2 || CGFloat(need + 1) * line <= room - top)
        let isBeside =
            hasClock && !isBelow && need == 1 && Words.width(title, font) + 7 + Words.width(Say.clock(item.start), 11) <= inner
        if isBelow, CGFloat(need + 1) * line > room - top { count = max(1, most - 1) }
        if count == 1, !isBelow || room < 36, room < 30 { top = (room - line) / 2 }
        if line == 13 { top = max(top, min(5, room - CGFloat(count) * line - (isBelow ? 15 : 0))) }

        (block.font, block.line, block.lead, block.top) = (font, line, edges.lead, top)
        block.lines = Words.cut(rows, to: count, font, inner)
        block.time = isBelow ? .below : isBeside ? .beside : .none
    }

    /// 线碰到字，就从字后面开始画。
    private static func drawNow(_ block: inout Block, at y: CGFloat, trail: CGFloat) {
        let width = block.frame.width
        let bottom = block.top + CGFloat(block.lines.count) * block.line + (block.time == .below ? 15 : 0)
        guard y > block.top + 1, y < bottom - 1 else {
            block.now = 0...width
            return
        }
        // 名字有好几行时，当它占满整行。
        let text = block.lines.count > 1 ? width - block.lead - trail : Words.width(block.lines.first ?? "", block.font)
        let name = block.lead + text + 8
        var from = name + (block.time == .beside ? 7 + Words.width(Say.clock(block.item.start), 11) : 0)
        // 字后面没有地方了：先收起时间，再不行就只在色条上留一小段，不划过名字。
        if block.time == .beside, from > width - 12 { (block.time, from) = (.none, name) }
        block.now = from > width - 8 ? 0...(block.lead - 2) : from...width
    }
}
