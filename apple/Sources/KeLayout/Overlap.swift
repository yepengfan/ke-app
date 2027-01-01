import Foundation

/// 重叠的日程怎么并排。
nonisolated struct Overlap: Equatable {
    /// 连着重叠的算一组，同一组里分几列，这一件在第几列、往右占几列。
    var column = 0
    var columns = 1
    var span = 1

    /// 给的要先按开始时间排好。每件放进第一个空出来的列，右边有空就往右占满。返回一组一组的下标和位置。
    static func groups(_ spans: [Range<Int>]) -> [[(index: Int, place: Overlap)]] {
        var out: [[(index: Int, place: Overlap)]] = []
        var end = Int.min
        for (index, span) in spans.enumerated() {
            if span.lowerBound >= end { out.append([]) }
            end = max(end, span.upperBound)
            let taken = Set(out[out.count - 1].filter { spans[$0.index].overlaps(span) }.map(\.place.column))
            let column = (0...).first { !taken.contains($0) } ?? 0
            out[out.count - 1].append((index, Overlap(column: column)))
        }
        return out.map { widened($0, spans) }
    }

    static func widened(_ group: [(index: Int, place: Overlap)], _ spans: [Range<Int>]) -> [(index: Int, place: Overlap)] {
        let columns = (group.map(\.place.column).max() ?? 0) + 1
        return group.map { index, place in
            var place = place
            place.columns = columns
            while place.column + place.span < columns,
                !group.contains(where: { $0.place.column == place.column + place.span && spans[$0.index].overlaps(spans[index]) })
            { place.span += 1 }
            return (index, place)
        }
    }
}
