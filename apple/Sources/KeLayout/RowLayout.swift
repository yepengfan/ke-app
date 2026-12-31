import CoreGraphics
import KeCore

/// iPhone 的一周：一天一行。高度就是时长，全页一个比例。
/// 打开的那天按真实时间排，从不封顶；收着的日子两列叠放，超过三小时就撕开。
/// 只有数字，不碰界面；尺寸都来自定稿。
public struct RowLayout: Equatable {
    public internal(set) var rows: [Row] = []
    public internal(set) var height: CGFloat = 0
    public let hour: CGFloat
    /// 字放大几倍。
    public let scale: CGFloat
    /// 字很大：改成一栏，日期在上，日程占整行。
    public let isRoomy: Bool

    public static let margin: CGFloat = 24, column: CGFloat = 52, finger: CGFloat = 44
    /// 右下角的两个圆按钮：直径，中间的空，离屏幕右边、离安全区多远。
    public static let button: CGFloat = 52, buttonGap: CGFloat = 12, buttonEdge: CGFloat = 20, buttonLift: CGFloat = 2
    /// 最后一行右边让出两个按钮的宽度，再留一点空。
    static let buttons = 2 * button + buttonGap + buttonEdge - margin + 8
    static let gap: CGFloat = 3

    /// 要排什么、排进多大地方。
    public struct Ask: Equatable {
        public var items: [DayItem]
        public var now: Int
        /// 打开的是哪天。
        public var open: Int
        /// 今天已过的有没有露出来。
        public var isEarlyShown: Bool
        public var width: CGFloat
        /// 大字下面到屏幕底部安全区，能用的高度。
        public var room: CGFloat
        /// 屏幕底部留给横条的高度。
        public var safe: CGFloat
        public var scale: CGFloat
        /// 刚改过的那件，收着也要露出来。
        public var pinned: EventID?

        public init(
            items: [DayItem], now: Int, open: Int, isEarlyShown: Bool = false, width: CGFloat, room: CGFloat, safe: CGFloat,
            scale: CGFloat = 1, pinned: EventID? = nil
        ) {
            (self.items, self.now, self.open, self.isEarlyShown, self.pinned) = (items, now, open, isEarlyShown, pinned)
            (self.width, self.room, self.safe, self.scale) = (width, room, safe, scale)
        }
    }

    public struct Row: Identifiable, Equatable {
        /// 周一是 0。
        public let day: Int
        public var isOpen = false
        /// 整行，和右边画日程的那一栏。
        public var frame = CGRect.zero
        public var list = CGRect.zero
        var from = 0
        var to = 0
        /// 横条一共占多高。
        var strips: CGFloat = 0
        /// 一小时的高度。大字时，打开的那天可以比别的日子高。
        public var hour: CGFloat = 28
        public var hours: [Hour] = []
        public var blocks: [Block] = []
        public var marks: [NowMark] = []
        /// 这天一共几件，几件没露出来，其中几件是因为已经过了。
        public var count = 0
        public var hidden = 0
        public var past = 0
        public var id: Int { day }

        public struct Hour: Identifiable, Equatable {
            public let id: Int
            public internal(set) var y: CGFloat
            public let label: String?
        }
    }

    public struct Block: Identifiable, Equatable {
        public let item: DayItem
        public let day: Int
        public var frame: CGRect
        public var face: Face
        /// 画不下，下边缘撕开。
        public var isTorn = false
        /// 明天还有，一直画到屏幕边。
        public var runsOn = false
        public var isPast = false
        /// 手指点哪里算它。
        public internal(set) var touch = CGRect.zero

        public var id: BlockID { BlockID(event: item.id, day: day) }
    }

    /// 一块里写什么、写在哪。
    public struct Face: Equatable {
        public enum Place: Sendable { case beside, below, trailing, none }
        public var rows: [String]
        public var font: CGFloat
        public var line: CGFloat
        public var lead: CGFloat
        public var top: CGFloat
        public var time: String
        public var timeFont: CGFloat
        public var place: Place
        public var gap: CGFloat = 0
        /// 字占到哪里，“现在”的线从它后面开始。
        var inkRight: CGFloat = 0
        var inkBottom: CGFloat = 0
    }

    /// “现在”：左边一个点，几段线，和写在最右边的钟点。
    public struct NowMark: Equatable {
        public var dot: CGPoint
        public var lines: [CGRect] = []
        /// 钟点的右端。
        public var label: CGPoint?
    }

    // MARK: 位置和时间

    public func y(_ time: Int, in row: Row) -> CGFloat { row.list.minY + row.strips + CGFloat(time - row.from) / 60 * row.hour }
    /// 位置换成时间，对齐到 15 分钟，留在画出来的钟点里。
    public func time(at y: CGFloat, in row: Row) -> Int {
        let raw = row.from + Int(((y - row.list.minY - row.strips) / row.hour * 4).rounded()) * 15
        return max(row.from, min(min(row.to, (row.day + 1) * DayRuler.day) - 15, raw))
    }
    public func day(under y: CGFloat) -> Int { (rows.last { y >= $0.frame.minY } ?? rows[0]).day }
    public func row(_ day: Int) -> Row { rows.first { $0.day == day } ?? rows[0] }
    public func block(at point: CGPoint) -> Block? { rows.lazy.flatMap(\.blocks).first { $0.touch.contains(point) } }
    public func block(_ id: EventID) -> Block? { rows.lazy.flatMap(\.blocks).first { $0.item.id == id } }

    // MARK: 整页

    public init(_ ask: Ask) {
        scale = ask.scale
        hour = 28 * ask.scale
        // 字再大就换成一栏：两栏写不下名字。
        isRoomy = ask.scale > 1.2
        let least: CGFloat = isRoomy ? 14 : 5
        let limit = 3 * hour + 20 * ask.scale + 2 * Self.gap
        var rows = drawnRows(ask, isFolded: false)
        if !isRoomy {
            let isFine = rows.allSatisfy { $0.isOpen || $0.list.height <= limit }
            if !isFine || Self.total(rows) + 7 * least > ask.room + 60 { rows = drawnRows(ask, isFolded: true) }
        }
        let sum = Self.total(rows)
        let space = max(least, min(24, (ask.room - sum) / 7))

        // 从上到下排开。前面算的位置都从各行自己的左上角算起。
        var y: CGFloat = 0
        for index in rows.indices {
            let height = rows[index].frame.height + space
            rows[index].frame = CGRect(x: 0, y: y, width: ask.width, height: height)
            rows[index].moveDown(y + space / 2)
            y += height
        }
        Reach.spread(&rows)
        self.rows = rows
        height =
            if isRoomy {
                y + ask.safe + 70
            } else if sum + 7 * space > ask.room + 1 {
                y + ask.safe - space / 2
            } else {
                ask.room + ask.safe
            }
        guard !isRoomy, let last = rows.last else { return }
        // 按钮盖在最底下。盖得到的地方要滚得上来：打开的周日整栏都算，收着的只算比按钮矮的那一截。
        let clear = Self.buttonLift + Self.button + 4
        height = max(height, (last.isOpen ? last.list.maxY : last.frame.minY) + ask.safe + clear)
    }

    /// 只有打开的那一天，放在月历下面。
    public init(only ask: Ask) {
        scale = ask.scale
        hour = 28 * ask.scale
        isRoomy = ask.scale > 1.2
        var row = opened(ask.open, Self.on(ask.open, ask.items), ask)
        row.frame = CGRect(x: 0, y: 0, width: ask.width, height: row.frame.height + 10)
        row.moveDown(10)
        var rows = [row]
        Reach.spread(&rows)
        self.rows = rows
        height = max(ask.room, rows[0].frame.maxY + ask.safe + Self.buttonLift + Self.button + 6)
    }

    private static func total(_ rows: [Row]) -> CGFloat { rows.reduce(0) { $0 + $1.frame.height } }

    /// 七行各自排好，还没有上下叠起来。`frame.height` 先放内容的高度。
    private func drawnRows(_ ask: Ask, isFolded: Bool) -> [Row] {
        (0..<7).map { day in
            let all = Self.on(day, ask.items)
            return ask.open == day ? opened(day, all, ask) : closed(day, all, ask, isFolded: isFolded)
        }
    }

    private static func on(_ day: Int, _ items: [DayItem]) -> (strips: [DayItem], timed: [DayItem]) {
        let own = items.on(day)
        return (own.filter(\.isStrip), own.filter { !$0.isStrip })
    }

    /// 不到半小时的按半小时画，不然写不下名字。
    private static func span(_ item: DayItem) -> Range<Int> {
        let from = max(0, item.start)
        return from..<max(item.end, from + 30)
    }
    private static func hours(_ item: DayItem) -> CGFloat { CGFloat(span(item).count) / 60 }

    /// 左边的日期、星期和“几件已过”要多高。大字时它们在上面，不占这里。
    private func dateHeight(_ row: Row) -> CGFloat { isRoomy ? 0 : (row.past == 0 ? 38 : 53) * scale }

    // MARK: 打开的一天

    private func opened(_ day: Int, _ all: (strips: [DayItem], timed: [DayItem]), _ ask: Ask) -> Row {
        let (timed, now, start) = (all.timed, ask.now, day * DayRuler.day)
        let isToday = day == DayRuler.dayIndex(now)
        // 从早上九点或第一件排起；今天从现在这个钟点排起，更早的收着。
        var from = min(9 * 60 + start, timed.first.map { Self.span($0).lowerBound } ?? .max)
        if isToday {
            let ahead = timed.filter { !$0.isPast(at: now) }.map { Self.span($0).lowerBound }.min() ?? now
            from = min(now, ask.isEarlyShown ? from : ahead)
        }
        from = from / 60 * 60
        let shown = timed.filter { Self.span($0).upperBound > from && (!isToday || ask.isEarlyShown || $0.end > from) }
        // 至少画到 21:00，最后一件之后至少再留一小时。晚上没有日程时，也要画完现在这个钟点。
        let last = timed.map { Self.span($0).upperBound }.max() ?? 0
        let to = max(start + 21 * 60, (last + 59) / 60 * 60 + 60, from + 60)

        var row = Row(day: day, isOpen: true, from: from, to: to, count: all.strips.count + timed.count)
        row.hidden = timed.count - shown.count
        row.past = isToday ? timed.count { $0.isPast(at: now) } : 0

        let spans = shown.map(Self.span)
        let places = Overlap.groups(spans).flatMap { $0.map(\.place) }
        let gutter = isRoomy ? Words.width("20:00", 11 * scale) + 10 : 0
        let x = isRoomy ? Self.margin + gutter : Self.margin + Self.column
        // 三件并排时放宽一点，名字才写得下。
        let width = ask.width - x - Self.margin + (places.contains { $0.columns > 2 } ? 10 : 0)
        let head = isRoomy ? 38 * scale : 0
        row.list = CGRect(x: x, y: head, width: width, height: 0)
        let y = add(all.strips, to: &row, now: now)

        func unit(_ place: Overlap) -> CGFloat { (width - Self.gap * CGFloat(place.columns - 1)) / CGFloat(place.columns) }
        func wide(_ place: Overlap) -> CGFloat { unit(place) * CGFloat(place.span) + Self.gap * CGFloat(place.span - 1) }
        // 并排的块窄，字最多放大到 1.6 倍，不然一个长名字就把这一天拉得很长。
        func writer(_ place: Overlap) -> Writer {
            Writer(scale: isRoomy && place.columns > 1 ? min(scale, 1.6) : scale, isRoomy: isRoomy)
        }
        // 大字：一小时高到每件的名字都写得全。时间仍然等距。
        var hour = hour
        if isRoomy {
            for (item, place) in zip(shown, places) {
                hour = max(hour, writer(place).need(item, wide(place), isAlone: place.columns == 1) / Self.hours(item))
            }
        }
        row.hour = hour
        func at(_ time: Int) -> CGFloat { y + CGFloat(time - from) / 60 * hour }

        for (index, item) in shown.enumerated() {
            let place = places[index]
            let frame = CGRect(
                x: x + CGFloat(place.column) * (unit(place) + Self.gap), y: at(spans[index].lowerBound), width: wide(place),
                height: Self.hours(item) * hour - 1)
            let face = writer(place).face(item, frame.width, frame.height + 1, isAlone: place.columns == 1)
            row.blocks.append(Block(item: item, day: day, frame: frame, face: face, isPast: item.isPast(at: now)))
        }
        let clear = head + (isRoomy ? 0 : row.past == 0 ? 48 : 62)
        for time in stride(from: from + 60, to: to, by: 60) {
            let isWritten = time / 60 % 2 == 0 && (isRoomy || at(time) > clear)
            row.hours.append(.init(id: time, y: at(time), label: isWritten ? Say.clock(time) : nil))
        }
        if isToday { row.marks = [mark(at(now), x, width, row.blocks.filter { !$0.item.isStrip }, hasLabel: true)] }
        // “现在”的钟点有半行字高，快到最后一格底下时也留在自己这一天里。
        let mark = isToday ? at(now) + 8 * scale : 0
        row.list.size.height = max(dateHeight(row), at(to) - head, mark - head)
        row.frame.size.height = head + row.list.height
        return row
    }

    // MARK: 收着的一天

    private func closed(_ day: Int, _ all: (strips: [DayItem], timed: [DayItem]), _ ask: Ask, isFolded: Bool) -> Row {
        let (now, today) = (ask.now, DayRuler.dayIndex(ask.now))
        let strips = all.strips.filter {
            !isFolded || day == today || day > today && max(0, $0.days.lowerBound) == day || $0.id == ask.pinned
        }
        let shown =
            day == today ? all.timed.filter { !$0.isPast(at: now) } : isFolded ? pick(all.timed, ask.pinned) : all.timed
        var row = Row(day: day, count: all.strips.count + all.timed.count)
        row.hidden = row.count - strips.count - shown.count
        if day == today, row.hidden > 0 { row.past = all.timed.count { $0.isPast(at: now) } }

        let head = isRoomy ? 38 * scale : 0
        let x = isRoomy ? Self.margin : Self.margin + Self.column
        // 周日那行右边留给两个按钮。
        let width = ask.width - x - Self.margin - (day == 6 && !isRoomy ? Self.buttons : 0)
        row.list = CGRect(x: x, y: head, width: width, height: 0)
        let y = add(strips, to: &row, now: now)

        let writer = Writer(scale: scale, isRoomy: isRoomy)
        let columns = isRoomy ? [shown] : pack(shown).columns
        let one = isRoomy ? width : (width - Self.gap) / 2
        var bottom = y
        for (column, items) in columns.enumerated() {
            var at = y
            for item in items {
                let height = isRoomy ? max(tall(item), writer.need(item, one, isAlone: false)) : tall(item)
                let isTorn = Self.hours(item) * hour > height + 0.1
                let frame = CGRect(x: x + CGFloat(column) * (one + Self.gap), y: at, width: one, height: height)
                let face = writer.face(item, one, height, isAlone: false, isTorn: isTorn)
                let block = Block(item: item, day: day, frame: frame, face: face, isTorn: isTorn, isPast: item.isPast(at: now))
                row.blocks.append(block)
                let into = CGFloat(now - Self.span(item).lowerBound) / 60 * hour
                if item.isLive(at: now), into < height - (isTorn ? 15 : 0) {
                    row.marks.append(mark(at + into, frame.minX, one, [block], hasLabel: false))
                }
                at += height + Self.gap
            }
            bottom = max(bottom, at)
        }
        row.list.size.height = max(dateHeight(row), bottom - Self.gap - head)
        row.frame.size.height = head + row.list.height
        return row
    }

    private func tall(_ item: DayItem) -> CGFloat { min(3, Self.hours(item)) * hour }
    private func height(_ items: [DayItem]) -> CGFloat {
        items.isEmpty ? 0 : items.reduce(-Self.gap) { $0 + tall($1) + Self.gap }
    }

    /// 分两列：先要最矮，再让同时进行的并排、前后挨着的同列。每列里仍按时间从上到下。
    private func pack(_ items: [DayItem]) -> (columns: [[DayItem]], height: CGFloat) {
        // 太多了就不一一试了，哪列矮放哪列。
        if items.count > 11 {
            var columns: [[DayItem]] = [[], []]
            var heights: [CGFloat] = [0, 0]
            for item in items {
                let column = heights[1] < heights[0] ? 1 : 0
                columns[column].append(item)
                heights[column] += tall(item) + Self.gap
            }
            return (columns, max(height(columns[0]), height(columns[1])))
        }
        let talls = items.map(tall)
        let spans = items.map(Self.span)
        var best: (mask: Int, height: CGFloat, cost: CGFloat)?
        // 第一件总在左边。
        for mask in stride(from: 0, to: 1 << items.count, by: 2) {
            var left: CGFloat = 0
            var right: CGFloat = 0
            for index in items.indices {
                if mask >> index & 1 == 0 {
                    left += talls[index] + (left > 0 ? Self.gap : 0)
                } else {
                    right += talls[index] + (right > 0 ? Self.gap : 0)
                }
            }
            let top = max(left, right)
            var cost = top
            if let best, cost >= best.cost { continue }
            for index in items.indices.dropFirst() {
                if mask >> index & 1 != mask >> (index - 1) & 1 { cost += 1 }
                for other in 0..<index where mask >> index & 1 == mask >> other & 1 && spans[index].overlaps(spans[other]) {
                    cost += 4
                }
            }
            if best.map({ cost < $0.cost }) ?? true { best = (mask, top, cost) }
        }
        let mask = best?.mask ?? 0
        let columns = (0...1).map { column in items.indices.filter { mask >> $0 & 1 == column }.map { items[$0] } }
        return (columns, best?.height ?? 0)
    }

    /// 收起一部分：先留刚改过的和最长的两件，再按时间把空出来的地方填上，不让这一天变高。
    private func pick(_ items: [DayItem], _ pinned: EventID?) -> [DayItem] {
        let long = items.sorted { ($1.end - $1.start, $0.start) < ($0.end - $0.start, $1.start) }
        var keep = Set(long.prefix(2).map(\.id))
        if let pinned, items.contains(where: { $0.id == pinned }) { keep.insert(pinned) }
        func kept() -> [DayItem] { items.filter { keep.contains($0.id) } }
        let limit = max(34, pack(kept()).height) + 4
        for item in items where !keep.contains(item.id) {
            // 一天塞不下更多的了，后面的不用再试。
            if keep.count > 11 { break }
            keep.insert(item.id)
            if pack(kept()).height > limit { keep.remove(item.id) }
        }
        return kept()
    }

    // MARK: 横条

    /// 横条从上往下摆好，返回下面从哪里接着画。
    private func add(_ strips: [DayItem], to row: inout Row, now: Int) -> CGFloat {
        var y = row.list.minY
        for item in strips {
            var block = strip(item, row.day, CGRect(x: row.list.minX, y: y, width: row.list.width, height: 0))
            block.isPast = item.isPast(at: now) || row.day < DayRuler.dayIndex(now)
            row.blocks.append(block)
            y += block.frame.height + Self.gap
        }
        row.strips = y - row.list.minY
        return y
    }

    private func strip(_ item: DayItem, _ day: Int, _ place: CGRect) -> Block {
        let runsOn = item.days.upperBound > day
        let time = Self.stripTime(item, day)
        var face = Face(
            rows: [], font: 15 * scale, line: 18 * scale, lead: 8, top: 1, time: time, timeFont: 11 * scale, place: .trailing)
        let room = place.width - 9
        let title = Say.title(item)
        if isRoomy {
            face.rows = Words.rows(title, face.font, room)
            if face.rows.count > 1 || Words.width(title, face.font) + Words.width(time, face.timeFont) + 16 > room {
                face.place = .below
            }
        } else {
            let left = room - Words.width(time, face.timeFont) - 16
            face.rows = Words.cut(Words.rows(title, face.font, left), to: 1, face.font, left)
        }
        let height = max(20, CGFloat(face.rows.count) * face.line + (face.place == .below ? 14 * scale : 0) + 2)
        let frame = CGRect(x: place.minX, y: place.minY, width: place.width + (runsOn ? Self.margin : 0), height: height)
        return Block(item: item, day: day, frame: frame, face: face, runsOn: runsOn)
    }

    private static func stripTime(_ item: DayItem, _ day: Int) -> String {
        if !item.isAllDay {
            if day == item.days.lowerBound { return String(localized: "\(Say.clock(item.start)) 起") }
            if day == item.days.upperBound { return String(localized: "到 \(Say.clock(item.end))") }
        }
        return item.days.count > 1
            ? Say.part(item, on: day) : String(localized: "全天")
    }

    // MARK: 块里的字

    private struct Writer {
        let scale: CGFloat
        let isRoomy: Bool

        /// 名字放不下就换行，换不下才省略；时间接在名字后面或另起一行，都放不下就不写。
        func face(_ item: DayItem, _ width: CGFloat, _ height: CGFloat, isAlone: Bool, isTorn: Bool = false) -> Face {
            // 半小时的块用 13 点。
            let isLow = RowLayout.hours(item) * 28 < 17
            var font = (isLow ? 13 : isAlone ? 16 : 15) * scale
            let line = (isLow ? 14 : 18) * scale
            let lead: CGFloat = isAlone ? 11 : 8
            let room = width - lead - (isAlone ? 2 : 1)
            let gap = (isAlone ? 8 : 4) * scale
            let small = (isAlone ? 12 : 11) * scale
            let below = 14 * scale
            let title = Say.title(item)
            let time = Say.clock(item.start)
            var name = Words.width(title, font)
            let clock = gap + Words.width(time, small)
            let inner = height - (isTorn ? 15 : 0)
            let most = isRoomy ? .max : max(1, Int((inner - 1) / line))
            // 只差一点就写不下时间时，名字用半小时的块那样的 13 点，不丢掉时间。
            if !isRoomy, font > 13, name + clock > room, line + below > inner, Words.width(title, 13) + clock <= room {
                (font, name) = (13, Words.width(title, 13))
            }
            let whole = name <= room ? [title] : Words.rows(title, font, room)
            let isBeside = name + clock <= room
            var count = min(most, whole.count)
            // 名字再长，也给时间留一行。
            if !isRoomy, !isBeside, count > 1, 4 + CGFloat(count) * line + below > inner { count -= 1 }
            let text = CGFloat(count) * line
            let isBelow = !isBeside && text + below <= inner
            let top: CGFloat =
                if height < 27 * scale {
                    max(0, (height - line) / 2 - (isLow ? 0 : 0.5))
                } else if isBelow && height < 36 * scale {
                    0
                } else {
                    isTorn && height < 40 * scale ? 1 : 4
                }
            var face = Face(
                rows: Words.cut(whole, to: count, font, room), font: font, line: line, lead: lead, top: top, time: time,
                timeFont: small,
                place: isBeside ? .beside : isBelow ? .below : .none, gap: gap)
            face.inkRight = lead + (count > 1 ? room : name + (isBeside ? clock : 0)) + 7
            face.inkBottom = top + text + (isBelow ? below : 0)
            return face
        }

        /// 大字时，名字和时间都写全要多高。
        func need(_ item: DayItem, _ width: CGFloat, isAlone: Bool) -> CGFloat {
            let face = face(item, width, 10_000, isAlone: isAlone)
            return CGFloat(face.rows.count) * face.line + (face.place == .below ? 14 * scale : 0) + 5
        }
    }

    // MARK: 现在

    /// 线从字后面开始；写得下时间的最右边那段写上时间。
    private func mark(_ y: CGFloat, _ x: CGFloat, _ width: CGFloat, _ blocks: [Block], hasLabel: Bool) -> NowMark {
        var at = x
        var free: [(from: CGFloat, to: CGFloat)] = []
        let inWay = blocks.filter { y > $0.frame.minY + $0.face.top - 1 && y < $0.frame.minY + $0.face.inkBottom + 1 }
        for block in inWay.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            if block.frame.minX - at > 6 { free.append((at, block.frame.minX - 3)) }
            at = max(at, min(block.frame.maxX, block.frame.minX + block.face.inkRight))
        }
        if x + width - at > 4 { free.append((at, x + width)) }
        let room = Words.width("10:20", 11 * scale) + 7
        let last = hasLabel ? free.lastIndex { $0.to - $0.from >= room } : nil
        var mark = NowMark(dot: CGPoint(x: x + 1, y: y))
        for (index, part) in free.enumerated() {
            let length = part.to - part.from - (index == last ? room : 0)
            if length >= 14 { mark.lines.append(CGRect(x: part.from, y: y - 0.5, width: length, height: 1)) }
        }
        if let last { mark.label = CGPoint(x: free[last].to - 4, y: y) }
        return mark
    }
}

extension RowLayout.Row {
    fileprivate mutating func moveDown(_ by: CGFloat) {
        list.origin.y += by
        for index in blocks.indices { blocks[index].frame.origin.y += by }
        for index in hours.indices { hours[index].y += by }
        for index in marks.indices {
            marks[index].dot.y += by
            marks[index].label?.y += by
            for line in marks[index].lines.indices { marks[index].lines[line].origin.y += by }
        }
    }
}
