import CoreGraphics
import KeCore

/// Sizes the iPhone's day, week and month have in common.
public enum Phone {
    public static let margin: CGFloat = 16
    /// Height of the one line on top.
    public static func line(_ scale: CGFloat) -> CGFloat { 36 * min(1.5, scale) }
}

/// A day on the iPhone: midnight to midnight, as high as it is long, overlapping events side by side.
/// Only numbers and words. The sizes come from the approved prototype.
public struct PhoneDayLayout: Equatable {
    /// What a block says, and where.
    public struct Face: Equatable {
        public enum Place: Equatable, Sendable { case beside, below, trailing, none }
        public var rows: [String]
        public var font: CGFloat
        public var line: CGFloat
        public var lead: CGFloat
        public var top: CGFloat
        public var time: String
        public var timeFont: CGFloat
        public var place: Place
        public var gap: CGFloat = 0
        /// Where the words end. The line of now starts behind them.
        fileprivate var inkRight: CGFloat = 0
        fileprivate var inkBottom: CGFloat = 0
    }

    public struct Block: Identifiable, Equatable {
        public let item: DayItem
        public let day: Int
        public var frame: CGRect
        public var face: Face
        /// Goes on tomorrow: drawn to the edge of the screen.
        public var runsOn = false
        public var id: BlockID { BlockID(event: item.id, day: day) }
    }

    /// The events without hours, above the axis.
    public struct AllDay: Equatable {
        public fileprivate(set) var blocks: [Block] = []
        /// How many are folded away.
        public fileprivate(set) var rest = 0
        /// More than fit: a line to unfold them or fold them again.
        public fileprivate(set) var isFoldable = false
        public fileprivate(set) var height: CGFloat = 0
    }

    public let day: Int
    public let scale: CGFloat
    /// Height of an hour. 60 at the normal size, a point a minute.
    public let hour: CGFloat
    /// The column with the hours, and the one with the events.
    public let gutter: CGFloat
    public let width: CGFloat
    public private(set) var blocks: [Block] = []
    /// The line of now, around the words.
    public private(set) var nowLine: [CGRect] = []

    /// Above 0:00 and below 24:00, so that the numbers are not cut.
    public static let pad: CGFloat = 12
    static let gap: CGFloat = 3
    /// Shorter events are drawn this long, or their name would not fit.
    private static func least(_ scale: CGFloat) -> Int { max(20, Int((16 * scale + 1) / hour(scale) * 60) + 1) }

    public static func hour(_ scale: CGFloat) -> CGFloat { (60 * min(1.7, scale)).rounded() }
    public static func gutter(_ scale: CGFloat) -> CGFloat {
        max(56, Words.width("20:00", 12 * min(1.5, scale)) + Phone.margin + 8).rounded()
    }

    public var height: CGFloat { 24 * hour + 2 * Self.pad }
    public func y(_ time: Int) -> CGFloat { Self.pad + CGFloat(time - day * DayRuler.day) / 60 * hour }
    /// Not lined up with anything yet.
    public func minutes(_ distance: CGFloat) -> Int { Int((distance / hour * 60).rounded()) }
    public func block(at point: CGPoint) -> Block? { blocks.last { $0.frame.contains(point) } }

    /// - screen: how wide the screen is.
    public init(_ items: [DayItem], on day: Int, now: Int, screen: CGFloat, scale: CGFloat) {
        (self.day, self.scale) = (day, scale)
        hour = Self.hour(scale)
        gutter = Self.gutter(scale)
        width = screen - gutter - Phone.margin
        let whole = day * DayRuler.day..<(day + 1) * DayRuler.day
        let (timed, least) = (items.timed(on: day), Self.least(scale))
        let spans = timed.map { item in
            // One that starts just before midnight still shows its name.
            let start = min(max(whole.lowerBound, item.start), whole.upperBound - least)
            return start..<min(whole.upperBound, max(item.end, start + least))
        }
        for (index, place) in Overlap.groups(spans).joined() {
            let (item, span) = (timed[index], spans[index])
            let one = (width - Self.gap * CGFloat(place.columns - 1)) / CGFloat(place.columns)
            let frame = CGRect(
                x: gutter + CGFloat(place.column) * (one + Self.gap), y: y(span.lowerBound),
                width: one * CGFloat(place.span) + Self.gap * CGFloat(place.span - 1),
                height: CGFloat(span.count) / 60 * hour - 1)
            let face = face(item, frame.size, isAlone: place.columns == 1, isTail: item.start < whole.lowerBound)
            blocks.append(Block(item: item, day: day, frame: frame, face: face))
        }
        if whole.contains(now) { nowLine = line(at: y(now)) }
    }

    /// A name that does not fit breaks, and is cut only when it has to. The time goes behind it, or below, or away.
    private func face(_ item: DayItem, _ size: CGSize, isAlone: Bool, isTail: Bool) -> Face {
        // Side by side there is less room, so the letters grow less.
        let scale = isAlone ? scale : min(1.5, scale)
        let isLow = size.height < 26 * scale
        let font = (isLow ? 13 : isAlone ? 16 : 15) * scale
        let (line, small, below) = ((isLow ? 16 : 20) * scale, 12 * scale, 15 * scale)
        let (lead, gap): (CGFloat, CGFloat) = (isAlone ? 12 : 9, (isAlone ? 8 : 5) * scale)
        let room = size.width - lead - (isAlone ? 6 : 2)
        let time = isTail ? String(localized: "到 \(Say.clock(item.end))") : Say.clock(item.start)
        let title = Say.title(item)
        let (name, clock) = (Words.width(title, font), Words.width(time, small))
        let isBeside = name + gap + clock <= room
        let rows = isBeside || name <= room ? [title] : Words.rows(title, font, room)
        var count = min(max(1, Int((size.height - 3) / line)), rows.count)
        // However long the name, a line is left for the time.
        if !isBeside, count > 1, 5 + CGFloat(count) * line + below > size.height { count -= 1 }
        let text = CGFloat(count) * line
        let isBelow = !isBeside && 3 + text + below <= size.height
        // A low block has its one line in the middle, a high one starts on top.
        let top =
            max(
                0,
                size.height < line + 14 ? (size.height - line) / 2 : isBelow && size.height < text + below + 10 ? 2 : 6)
        let ink = count > 1 ? room : min(room, name + (isBeside ? gap + clock : 0))
        return Face(
            rows: Words.cut(rows, to: count, font, room), font: font, line: line, lead: lead, top: top, time: time,
            timeFont: small, place: isBeside ? .beside : isBelow ? .below : .none, gap: gap, inkRight: lead + ink + 7,
            inkBottom: top + text + (isBelow ? below : 0))
    }

    private func line(at y: CGFloat) -> [CGRect] {
        var x = gutter
        var out: [CGRect] = []
        func draw(to end: CGFloat) {
            if end - x > 10 { out.append(CGRect(x: x, y: y - 0.75, width: end - x, height: 1.5)) }
        }
        let crossed = blocks.filter { y > $0.frame.minY + $0.face.top - 1 && y < $0.frame.minY + $0.face.inkBottom + 1 }
        for block in crossed.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            draw(to: block.frame.minX - 3)
            x = max(x, min(block.frame.maxX, block.frame.minX + block.face.inkRight))
        }
        draw(to: gutter + width)
        return out
    }

    // MARK: all day

    /// Two rows at most, or one and how many more there are.
    public static func allDay(
        _ items: [DayItem], on day: Int, screen: CGFloat, scale: CGFloat, isUnfolded: Bool = false
    ) -> AllDay {
        let all = items.on(day).filter(\.isStrip)
        let big = min(1.5, scale)
        let line = 24 * big
        var out = AllDay()
        guard !all.isEmpty else { return out }
        out.isFoldable = all.count > 2
        let shown = out.isFoldable && !isUnfolded ? Array(all.prefix(1)) : all
        out.rest = all.count - shown.count
        out.blocks = shown.enumerated().map { index, item in
            strip(item, on: day, y: CGFloat(index) * (line + gap) + 2, line: line, screen: screen, scale: big)
        }
        out.height = CGFloat(shown.count) * (line + gap) + 2
        return out
    }

    private static func strip(
        _ item: DayItem, on day: Int, y: CGFloat, line: CGFloat, screen: CGFloat, scale: CGFloat
    ) -> Block {
        let gutter = gutter(scale)
        let runsOn = item.days.upperBound > day
        let width = screen - gutter - (runsOn ? 0 : Phone.margin)
        let (font, small) = (14 * scale, 12 * scale)
        let time = Say.part(item, seenOn: day)
        // What runs on reaches the edge of the screen, but its words keep the margin.
        let edge = runsOn ? Phone.margin + 4 : 8
        let room = width - 12 - edge - (time.isEmpty ? 0 : Words.width(time, small) + 8)
        let face = Face(
            rows: [Words.fit(Say.title(item), font, room)], font: font, line: line, lead: 12, top: 0, time: time, timeFont: small,
            place: time.isEmpty ? .none : .trailing)
        return Block(
            item: item, day: day, frame: CGRect(x: gutter, y: y, width: width, height: line), face: face, runsOn: runsOn)
    }
}
