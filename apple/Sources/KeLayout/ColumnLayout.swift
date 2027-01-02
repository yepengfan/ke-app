import CoreGraphics
import KeCore

/// Mac 的时间轴上有哪几天，每一列在哪里。一周是七列窄的；当天是一列宽的，右边留给旁注。
public struct Lanes: Equatable {
    public let days: ClosedRange<Int>
    /// Of the whole window, from one column to the next, and what can be drawn on in each.
    public let width: CGFloat
    public let column: CGFloat
    public let usable: CGFloat
    public let hour: CGFloat
    public let isWide: Bool

    public static func week(_ window: CGSize) -> Lanes {
        let column = ColumnLayout.column(window.width)
        return Lanes(
            days: 0...6, width: window.width, column: column, usable: column - ColumnLayout.gap,
            hour: ColumnLayout.hour(window: window.height), isWide: false)
    }

    /// Two thirds of the window for the time, and an hour that is a little higher than in the week.
    public static func day(_ day: Int, _ window: CGSize) -> Lanes {
        let column = min(1040, ((window.width - ColumnLayout.left - ColumnLayout.right) * 0.65).rounded())
        let hour = (52 * max(1, min(1.5, (window.height - 100) / 800)) / 4).rounded(.down) * 4
        return Lanes(days: day...day, width: window.width, column: column, usable: column, hour: hour, isWide: true)
    }

    public var height: CGFloat { hour * 24 }
    public func x(_ day: Int) -> CGFloat { ColumnLayout.left + CGFloat(day - days.lowerBound) * column }
    /// - minutes: from midnight.
    public func y(_ minutes: Int) -> CGFloat { CGFloat(minutes) * hour / 60 }
    /// How far down the page, in minutes, not lined up with anything.
    public func minutes(_ y: CGFloat) -> Int { Int((y / hour * 60).rounded()) }

    /// The moment at a point. Beside the columns it is the nearest day; the note column belongs to its day too.
    public func time(at point: CGPoint) -> Int {
        let column = isWide ? 0 : Int(((point.x - ColumnLayout.left) / column).rounded(.down))
        let day = max(days.lowerBound, min(days.upperBound, days.lowerBound + column))
        return day * DayRuler.day + max(0, min(DayRuler.day, minutes(point.y)))
    }
}

/// Mac 的时间轴：一天一列，时间等距。只算位置和每行写什么字，不管怎么画。尺寸都来自定稿。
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

    /// 一件日程在某一天里的样子：在哪里，写哪几行字。
    public struct Block: Identifiable, Equatable {
        public enum Time: Equatable, Sendable { case none, beside, below }
        public let item: DayItem
        public let day: Int
        public var frame: CGRect
        public var font: CGFloat = 12
        public var line: CGFloat = 16
        public var lead: CGFloat = 10
        public var top: CGFloat = 4
        public var lines: [String] = []
        public var time = Time.none
        /// How the time is written, and how large.
        public var stamp = ""
        public var small: CGFloat = 11
        /// How far behind the name, and how high when it has its own line.
        public var space: CGFloat = 7
        public var under: CGFloat = 15
        /// 叠在另一件上面。
        public var isRaised = false
        /// Nothing beside it.
        public var isAlone = true
        /// “现在”的线从这一块的哪里画到哪里。
        public var now: ClosedRange<CGFloat>?

        public var id: BlockID { BlockID(event: item.id, day: day) }
        /// 是从前一天延续过来的。
        public var isContinued: Bool { day > item.days.lowerBound }
        /// 名字有没有写全。
        public var isCut: Bool { lines.joined().filter { $0 != " " } != Say.title(item).filter { $0 != " " } }
    }

    /// 有钟点的日程。跨过零点的，每天一段。moving：正在拖的那件，钟点要一直写着。
    /// 当天的那一列宽：重叠的真的并排，不叠；字大一点，写全起止时间。
    public static func blocks(_ items: [DayItem], in lanes: Lanes, now: Int, moving: EventID? = nil) -> [Block] {
        lanes.days.flatMap { day in
            slices(items, on: day, isStacking: !lanes.isWide).map { slice in
                let unit = (lanes.usable + (lanes.isWide ? 3 : 0)) / CGFloat(slice.place.columns)
                let inset = CGFloat(slice.depth) * 8
                let isLast = slice.place.column + slice.place.span == slice.place.columns
                let y = lanes.y(slice.span.lowerBound - day * DayRuler.day) + 1
                let frame = CGRect(
                    x: lanes.x(day) + CGFloat(slice.place.column) * unit + inset, y: y,
                    width: unit * CGFloat(slice.place.span) - (isLast && !lanes.isWide ? 0 : 3) - inset,
                    height: lanes.y(slice.span.count) - 2)
                let isWhole = slice.shown == slice.span.count
                var block = Block(item: slice.item, day: day, frame: frame, isRaised: slice.depth > 0)
                block.isAlone = slice.place.columns == 1
                let isNarrow = !block.isAlone && slice.place.span == 1 && frame.width < 70
                let room = isWhole ? frame.height : lanes.y(slice.shown) - 2
                let style: Style =
                    isNarrow ? .narrow : slice.isStacked ? .stacked : lanes.isWide ? room >= 22 ? .wide : .low : .plain
                write(&block, room: room, style, isMoving: moving == slice.item.id)
                // 被盖住的地方不画线，免得穿过上面那一件的字。
                if day == DayRuler.dayIndex(now), slice.item.isLive(at: now),
                    isWhole || now < slice.span.lowerBound + slice.shown
                {
                    drawNow(&block, at: (lanes.y(now - day * DayRuler.day) - y).rounded(), style)
                }
                return block
            }
        }
    }

    /// 当天的全天日程，一件一行。跨天的写上第几天。位置从第一件算起。
    public static func strips(_ items: [DayItem], on day: Int, width: CGFloat) -> [Block] {
        items.on(day).filter(\.isStrip).enumerated().map { index, item in
            var block = Block(
                item: item, day: day, frame: CGRect(x: 0, y: CGFloat(index) * bandRow, width: width, height: 24))
            write(&block, room: 24, .wide, isMoving: false)
            block.stamp = Say.part(item, seenOn: day)
            block.time = block.stamp.isEmpty ? .none : .beside
            let room = width - Style.wide.lead - Style.wide.trail - (block.stamp.isEmpty ? 0 : Words.width(block.stamp, 12) + 10)
            block.lines = [Words.fit(Say.title(item), block.font, room)]
            return block
        }
    }

    /// 横条：几天就横跨几列，撞了就换一行。
    public static func band(_ items: [DayItem], width: CGFloat) -> [Block] {
        let column = column(width)
        let strips = items.filter { $0.isStrip && $0.days.overlaps(0...6) }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        return Strip.lay(strips, in: 0...6).map { strip in
            let frame = CGRect(
                x: left + CGFloat(strip.days.lowerBound) * column, y: CGFloat(strip.lane) * bandRow,
                width: CGFloat(strip.days.count) * column - gap, height: 24)
            var block = Block(item: strip.item, day: strip.days.lowerBound, frame: frame)
            write(&block, room: 24, .plain, isMoving: false)
            return block
        }
    }

    // MARK: 重叠

    /// 某一天里的一段。
    private struct Slice {
        let item: DayItem
        let span: Range<Int>
        var place = Overlap()
        /// 叠了几层，以及被上面的盖住之前露出多少分钟。
        var depth = 0
        var shown: Int
        var isStacked = false
    }

    private static func slices(_ items: [DayItem], on day: Int, isStacking: Bool) -> [Slice] {
        let whole = day * DayRuler.day..<(day + 1) * DayRuler.day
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
            return isStacking && (own.first?.place.columns ?? 0) > 2 ? stacked(own) : own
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

    /// 一块里的字多大，离左右两边多远。
    private struct Style: Equatable {
        let font: CGFloat, line: CGFloat, top: CGFloat
        let lead: CGFloat, trail: CGFloat
        /// The time: how large, how high when it has its own line, and how far behind the name.
        let small: CGFloat, under: CGFloat, space: CGFloat
        /// From when to when, if there is room for it.
        let isFull: Bool

        static let plain = Style(font: 12, line: 16, top: 4, lead: 10, trail: 6, small: 11, under: 15, space: 7, isFull: false)
        static let stacked = Style(font: 12, line: 16, top: 4, lead: 8, trail: 3, small: 11, under: 15, space: 7, isFull: false)
        static let narrow = Style(font: 11, line: 15, top: 3, lead: 7, trail: 2, small: 11, under: 15, space: 7, isFull: false)
        static let wide = Style(font: 14, line: 20, top: 5, lead: 12, trail: 6, small: 12, under: 17, space: 10, isFull: true)
        /// Too low for the large letters of the day.
        static let low = Style(font: 12, line: 16, top: 4, lead: 10, trail: 6, small: 11, under: 15, space: 7, isFull: true)
    }

    /// 地方不够时先收起时间，名字留到最后。
    private static func write(_ block: inout Block, room: CGFloat, _ style: Style, isMoving: Bool) {
        let (item, font) = (block.item, style.font)
        let title = Say.title(item)
        var (line, top) = (style.line, style.top)
        let inner = block.frame.width - style.lead - style.trail
        var most = max(1, Int((room - top) / line))
        var rows = Words.rows(title, font, inner)
        if style == .narrow, rows.count > most { (line, most) = (13, max(1, Int((room - top) / 13))) }
        // 按词断行写不全、按字断行写得全时，按字断。
        if rows.count > most {
            let tight = Words.rows(title, font, inner, .byLetter)
            if tight.count <= most { rows = tight }
        }
        let need = rows.count
        var count = min(need, most)
        // 横条里不另起一行。从别的周延续过来的，不写钟点，免得看成这周的。
        let hasClock = !item.isAllDay && !(item.isStrip && item.start < 0)
        let range = Say.range(item)
        block.stamp = style.isFull && !item.isStrip && Words.width(range, style.small) <= inner ? range : Say.clock(item.start)
        func isRoom(for stamp: String) -> Bool {
            hasClock && need == 1 && Words.width(title, font) + style.space + Words.width(stamp, style.small) <= inner
        }
        var fits = isRoom(for: block.stamp)
        // 当天很宽：时间总跟在名字后面，写不下才另起一行。
        let isBelow =
            hasClock && !item.isStrip && !(style.isFull && fits)
            && (isMoving && room >= top + 2 * line - 2 || CGFloat(need + 1) * line <= room - top)
        if isBelow, CGFloat(need + 1) * line > room - top { count = max(1, most - 1) }
        // 两头都写不下，至少说几点开始。
        if !fits, !isBelow, isRoom(for: Say.clock(item.start)) { (block.stamp, fits) = (Say.clock(item.start), true) }
        if count == 1, !isBelow || room < 36, room < 30 { top = (room - line) / 2 }
        if line == 13 { top = max(top, min(5, room - CGFloat(count) * line - (isBelow ? style.under : 0))) }

        (block.font, block.line, block.lead, block.top) = (font, line, style.lead, top)
        (block.small, block.space, block.under) = (style.small, style.space, style.under)
        block.lines = Words.cut(rows, to: count, font, inner)
        block.time = isBelow ? .below : fits ? .beside : .none
    }

    /// 线碰到字，就从字后面开始画。
    private static func drawNow(_ block: inout Block, at y: CGFloat, _ style: Style) {
        let width = block.frame.width
        let bottom = block.top + CGFloat(block.lines.count) * block.line + (block.time == .below ? style.under : 0)
        guard y > block.top + 1, y < bottom - 1 else {
            block.now = 0...width
            return
        }
        // 名字有好几行时，当它占满整行。
        let text =
            block.lines.count > 1 ? width - block.lead - style.trail : Words.width(block.lines.first ?? "", block.font)
        let name = block.lead + text + 8
        var from = name + (block.time == .beside ? style.space + Words.width(block.stamp, block.small) : 0)
        // 字后面没有地方了：先收起时间，再不行就只在色条上留一小段，不划过名字。
        if block.time == .beside, from > width - 12 { (block.time, from) = (.none, name) }
        block.now = from > width - 8 ? 0...(block.lead - 2) : from...width
    }
}
