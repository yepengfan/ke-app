import CoreGraphics
import KeCore

/// 月视图里一天的时间条：8:00 到 22:00，同样长的时间画得同样长。中午和傍晚各断一下，分成上午、下午、晚上三个浅槽。
/// 8 点前、22 点后的在两头伸出去一小截。Mac 和 iPhone 用同一份。
public struct DayBar: Equatable {
    static let from = 8 * 60, to = 22 * 60
    /// 断开的地方，也是 Mac 上写钟点的地方。
    public static let cuts = [12 * 60, 18 * 60]
    /// 再短的事也看得见。
    private static let least = 15

    /// 有事的一段。
    public struct Piece: Equatable {
        public let item: DayItem
        public let x: CGFloat
        public let width: CGFloat
    }
    public struct Slot: Equatable {
        public let x: CGFloat
        public let width: CGFloat
    }

    public var pieces: [Piece] = []
    /// “现在”画在哪里。只有今天有。
    public var now: CGFloat?

    public static func x(_ minute: Int, _ width: CGFloat) -> CGFloat { CGFloat(minute - from) / CGFloat(to - from) * width }

    public static func slots(_ width: CGFloat, gap: CGFloat) -> [Slot] {
        let marks = [from] + cuts + [to]
        return zip(marks, marks.dropFirst()).map { start, end in
            let left = x(start, width) + (start == from ? 0 : gap / 2)
            return Slot(x: left, width: x(end, width) - (end == to ? 0 : gap / 2) - left)
        }
    }

    /// 撞着的不上下分：后开始的压在先开始的上面，合起来就是真正被占住的时间。
    /// 小格子只回答忙不忙、哪段空；撞在哪里，到周视图或那天的画面里看。
    /// - out: 两头伸出去多少。
    init(_ items: [DayItem], on day: Int, now: Int, width: CGFloat, out: CGFloat) {
        let busy = Self.busy(items, on: day)
        // 两头伸出去的那一截不按比例，只说明“还有”。
        func left(_ time: Int) -> CGFloat {
            time < Self.from ? -out : time >= Self.to ? width + 1 : Self.x(time, width)
        }
        func right(_ time: Int) -> CGFloat {
            time <= Self.from ? -1 : time > Self.to ? width + out : Self.x(time, width)
        }
        let times = Set(busy.flatMap { [$0.span.lowerBound, $0.span.upperBound] }).sorted()
        var parts: [(item: DayItem, span: Range<Int>)] = []
        for (start, end) in zip(times, times.dropFirst()) {
            guard let top = busy.last(where: { $0.span.contains(start) }) else { continue }
            if let last = parts.last, last.item.id == top.item.id, last.span.upperBound == start {
                parts[parts.count - 1].span = last.span.lowerBound..<end
            } else {
                parts.append((top.item, start..<end))
            }
        }
        // 末尾留一条缝，挨着的两件分得开。
        pieces = parts.map { item, span in
            let x = left(span.lowerBound)
            return Piece(item: item, x: x, width: max(2, right(span.upperBound) - 1 - x))
        }
        if day == DayRuler.dayIndex(now) {
            self.now = max(-out, min(width + out, Self.x(now - day * DayRuler.day, width)))
        }
    }

    /// 这天有钟点的事，按这天 0:00 起的分钟数。前一夜一直到早上 8 点以后的，也占着这一天。
    private static func busy(_ items: [DayItem], on day: Int) -> [(item: DayItem, span: Range<Int>)] {
        let start = day * DayRuler.day
        return items.filter { item in
            !item.isStrip && (item.days.lowerBound == day || item.start < start && item.end > start + (day == 0 ? 0 : from))
        }
        .sorted { ($0.start, $1.end) < ($1.start, $0.end) }
        .map { ($0, $0.start - start..<max($0.end, $0.start + least) - start) }
    }

    /// 哪几段完全没事，给旁白说。都有事就是 nil。
    static func free(_ items: [DayItem], on day: Int) -> String? {
        let busy = busy(items, on: day)
        let marks = [from] + cuts + [to]
        let names = [String(localized: "上午"), String(localized: "下午"), String(localized: "晚上")]
        let free = zip(names, zip(marks, marks.dropFirst())).filter { _, part in
            !busy.contains { $0.span.overlaps(part.0..<part.1) }
        }
        switch free.count {
        case 0: return nil
        case 3: return String(localized: "全天有空")
        default: return String(localized: "\(free.map(\.0).joined(separator: "、"))有空")
        }
    }
}
