import CoreGraphics
import KeCore

/// Mac 的整月：每天一格，日期、时间条、名字。高度按窗口分给每一周，总是放得下，不滚动；写不下的收成“还有几件”。
/// 坐标从大字下面算起。只有数字，不碰界面；尺寸都来自定稿。
public struct WideMonthLayout: Equatable {
    /// 日期占的宽度，后面接时间条；右边留的空给 22 点后伸出来的那一截，不碰到第二天。
    public static let date: CGFloat = 30, tail: CGFloat = 8
    /// 周几和钟点那一行。
    public static let weekdays: CGFloat = 24
    /// 色条到名字，名字到时间。
    public static let lead: CGFloat = 10, gap: CGFloat = 7
    private static let bottom: CGFloat = 12, out: CGFloat = 4
    private static let font: CGFloat = 12, small: CGFloat = 11

    /// 一件事的一行。
    public struct Entry: Identifiable, Equatable {
        public let item: DayItem
        public let day: Int
        public var frame: CGRect
        public var name: String
        /// 写得下才有。
        public var time = ""
        /// 横条断在前一周、后一周的那边。
        public var isBefore = false
        public var isAfter = false
        public var isListed = false

        public var id: BlockID { BlockID(event: item.id, day: day, isListed: isListed) }
        /// 名字没有写全。
        public var isCut: Bool { name != Say.title(item) }
    }

    public struct Cell: Identifiable, Equatable {
        public let day: Int
        public var frame: CGRect
        /// 时间条画在哪里。
        public var barFrame: CGRect
        public var bar: DayBar
        public var entries: [Entry] = []
        public var more: More?
        public var id: Int { day }
    }

    /// “还有 3 件”。
    public struct More: Equatable {
        public let count: Int
        public let frame: CGRect
    }

    /// 点开“还有几件”，就在原地列出那天的全部。日期和时间条不动，下面的名字全写上起止时间。
    public struct Sheet: Equatable {
        public let day: Int
        public var frame: CGRect
        public var barFrame: CGRect
        public var bar: DayBar
        /// 名字那一块。比窗口还高时在里面滚。
        public var list: CGRect
        /// 从 `list` 的左上角算起。
        public var entries: [Entry]
        public var height: CGFloat
        public var isScrolling: Bool { height > list.height }
    }

    public private(set) var cells: [Cell] = []
    public private(set) var strips: [Entry] = []
    public private(set) var sheet: Sheet?
    public let size: CGSize
    /// 日期的字号，和它那一行的高度。
    public let number: CGFloat
    public let head: CGFloat
    /// 大字和周几之间的空，窗口矮时收一点。
    public let above: CGFloat
    /// 第一周从哪里开始，每一周多高。
    public let top: CGFloat
    public let row: CGFloat
    private let column: CGFloat

    // MARK: 整月

    /// - weeks: 这一页有几周。
    /// - size: 大字下面剩多大地方。
    /// - listing: 点开了哪天的“还有几件”。
    public init(_ items: [DayItem], weeks: Int, now: Int, size: CGSize, listing: Int? = nil) {
        self.size = size
        above = size.height < 626 ? 12 : 24
        top = above + Self.weekdays
        row = max(1, ((size.height - top - Self.bottom) / CGFloat(weeks)).rounded(.down))
        column = ColumnLayout.column(size.width)
        let style = Style(row: row)
        (number, head) = (style.number, style.head)
        for week in 0..<weeks { add(week, items, style, now) }
        if let listing, let cell = cells.first(where: { $0.day == listing }) { sheet = list(cell, items) }
    }

    /// 三档疏密，看一周分到多高。
    private struct Style {
        let number: CGFloat, head: CGFloat, thick: CGFloat
        /// 格子上边的空，下边的空，名字一行多高，横条多高，横条之间隔多少。
        let pad: CGFloat, foot: CGFloat, line: CGFloat, strip: CGFloat, pitch: CGFloat

        init(row: CGFloat) {
            if row >= 108 {
                (number, head, thick, pad, foot, line, strip, pitch) = (24, 30, 12, 7, 3, 18, 20, 23)
            } else if row >= 78 {
                (number, head, thick, pad, foot, line, strip, pitch) = (20, 24, 10, 3, 3, 16, 17, 19)
            } else {
                (number, head, thick, pad, foot, line, strip, pitch) = (20, 22, 10, 2, 0, 14, 15, 16)
            }
        }
    }

    private mutating func add(_ week: Int, _ items: [DayItem], _ style: Style, _ now: Int) {
        let y = top + CGFloat(week) * row
        let start = y + style.pad + style.head
        // 跨天的再多，也给“还有几件”留一行。
        let room = max(1, Int((y + row - style.foot - start - style.line) / style.pitch))
        let laid = Strip.month(items, week: week)
        for strip in laid where strip.lane < room {
            strips.append(entry(strip, y: start + CGFloat(strip.lane) * style.pitch, height: style.strip))
        }
        for day in week * 7..<week * 7 + 7 {
            let x = ColumnLayout.left + CGFloat(day - week * 7) * column
            let width = column - ColumnLayout.gap
            let bar = CGRect(
                x: x + Self.date, y: y + style.pad + (style.head - style.thick) / 2 - 1, width: width - Self.date - Self.tail,
                height: style.thick)
            var cell = Cell(
                day: day, frame: CGRect(x: x, y: y, width: width, height: row), barFrame: bar,
                bar: DayBar(items, on: day, now: now, width: bar.width, out: Self.out))
            let mine = laid.filter { $0.days.contains(day) }.map(\.lane)
            let hidden = mine.count { $0 >= room }
            var at = start + CGFloat(min(room, (mine.max() ?? -1) + 1)) * style.pitch
            let most = max(1, Int((y + row - style.foot - at) / style.line))
            let timed = items.on(day).filter { !$0.isStrip }
            var shown = timed
            if timed.count > most || hidden > 0 && timed.count >= most {
                // 今天放不下时，先收起已经过去的。
                let isToday = day == DayRuler.dayIndex(now)
                let order = isToday ? timed.filter { !$0.isPast(at: now) } + timed.filter { $0.isPast(at: now) } : timed
                let keep = Set(order.prefix(most - 1).map(\.id))
                shown = timed.filter { keep.contains($0.id) }
            }
            for item in shown {
                cell.entries.append(entry(item, day, CGRect(x: x, y: at, width: width, height: style.line)))
                at += style.line
            }
            let rest = timed.count - shown.count + hidden
            if rest > 0 { cell.more = More(count: rest, frame: CGRect(x: x, y: at, width: width, height: style.line)) }
            cells.append(cell)
        }
    }

    /// 地方不够时先收起几点，再截短名字。
    private func entry(_ item: DayItem, _ day: Int, _ frame: CGRect) -> Entry {
        let (title, time, room) = (Say.title(item), Say.clock(item.start), frame.width - Self.lead)
        let isBoth = Words.width(title, Self.font) + Self.gap + Words.digits(time, Self.small) <= room
        return Entry(item: item, day: day, frame: frame, name: Words.fit(title, Self.font, room), time: isBoth ? time : "")
    }

    private func entry(_ strip: Strip, y: CGFloat, height: CGFloat) -> Entry {
        // 后一周还有的，直直地伸到边上，不留空。
        let first = strip.days.lowerBound
        let frame = CGRect(
            x: ColumnLayout.left + CGFloat(first % 7) * column, y: y,
            width: CGFloat(strip.days.count) * column - (strip.isAfter ? 0 : ColumnLayout.gap), height: height)
        let (title, room) = (Say.title(strip.item), frame.width - Self.lead - 6)
        let part = strip.isBefore ? Say.part(strip.item, on: first) : ""
        let isBoth = Words.width(title, Self.font) + Self.gap + Words.digits(part, Self.small) <= room
        return Entry(
            item: strip.item, day: first, frame: frame, name: Words.fit(title, Self.font, room), time: isBoth ? part : "",
            isBefore: strip.isBefore, isAfter: strip.isAfter)
    }

    // MARK: 那天的全部

    private func list(_ cell: Cell, _ items: [DayItem]) -> Sheet {
        let (line, pad, edge): (CGFloat, CGFloat, CGFloat) = (24, 12, 10)
        let all = items.on(cell.day)
        let width = max(cell.frame.width + 2 * pad, 264)
        let head = cell.barFrame.maxY - cell.frame.minY + 12
        let height = CGFloat(all.count) * line
        let shown = min(height, size.height - 2 * edge - head - pad)
        let frame = CGRect(
            x: min(cell.frame.minX - pad, size.width - 12 - width),
            y: min(cell.frame.minY, size.height - edge - head - shown - pad),
            width: width, height: head + shown + pad)
        let inner = width - 2 * pad
        let entries = all.enumerated().map { index, item in
            let time = Say.time(item, on: cell.day)
            let room = inner - Self.lead - Words.digits(time, Self.small) - 12
            return Entry(
                item: item, day: cell.day, frame: CGRect(x: 0, y: CGFloat(index) * line, width: inner + 8, height: line),
                name: Words.fit(Say.title(item), Self.font, room), time: time, isListed: true)
        }
        // 时间条和格子里的一样长，日期和条都不动。
        let bar = cell.barFrame.offsetBy(dx: frame.minX + pad - cell.frame.minX, dy: frame.minY - cell.frame.minY)
        return Sheet(
            day: cell.day, frame: frame, barFrame: bar, bar: cell.bar,
            list: CGRect(x: frame.minX + pad, y: frame.minY + head, width: inner + 8, height: shown), entries: entries,
            height: height)
    }

    // MARK: 指针下面是什么

    /// 在月历外面就是 nil。
    public func day(at point: CGPoint) -> Int? {
        let (x, y) = ((point.x - ColumnLayout.left) / column, (point.y - top) / row)
        guard x >= 0, x < 7, y >= 0, y < CGFloat(cells.count / 7) else { return nil }
        return Int(y) * 7 + Int(x)
    }

    /// - scrolled: 那张纸里往下滚了多少。
    public func entry(at point: CGPoint, scrolled: CGFloat = 0) -> Entry? {
        if let sheet, sheet.frame.contains(point) {
            guard sheet.list.contains(point) else { return nil }
            let inside = CGPoint(x: point.x - sheet.list.minX, y: point.y - sheet.list.minY + scrolled)
            return sheet.entries.first { $0.frame.contains(inside) }
        }
        return strips.first { $0.frame.contains(point) }
            ?? cells.lazy.flatMap(\.entries).first { $0.frame.contains(point) }
    }

    /// 画出来的哪一行是它。没露出来就是 nil。
    public func entry(_ id: EventID, on day: Int) -> Entry? {
        strips.first { $0.item.id == id } ?? cells.first { $0.day == day }?.entries.first { $0.item.id == id }
    }
}

extension WideMonthLayout.Entry {
    /// 拿在手里的一小条：只有名字，太长就截短。
    public init(carrying item: DayItem) {
        let title = Say.title(item)
        let width = min(220, Words.width(title, 12) + WideMonthLayout.lead + 12)
        self.init(
            item: item, day: item.days.lowerBound, frame: CGRect(x: 0, y: 0, width: width, height: 22),
            name: Words.fit(title, 12, width - WideMonthLayout.lead - 10))
    }
}
