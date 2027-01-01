import CoreGraphics

/// 触控范围：每块往上下长到 44 点。先用空白，两块抢同一处空白就各长一半；
/// 还不够，再向比 44 点高的邻居借它靠边的一条，邻居自己不会低于 44。
/// 可以越过日子的分隔线 8 点，再远就容易点成别的日子。
enum Reach {
    private static let across: CGFloat = 8

    private struct Area {
        let frame: CGRect
        /// 最多长到哪里。
        let limit: ClosedRange<CGFloat>
        var top: CGFloat
        var bottom: CGFloat
        /// 上下长的时候会碰到的那几块。
        var beside: [Int] = []
        var height: CGFloat { bottom - top }
    }

    static func spread(_ rows: inout [RowLayout.Row]) {
        var areas = rows.flatMap { row -> [Area] in
            // 大字时日期在日程上面，不越过它。
            let ceiling = row.list.height + 30 < row.frame.height ? row.list.minY : row.frame.minY
            let limit = max(0, ceiling - across)...(row.frame.maxY + across)
            return row.blocks.map { Area(frame: $0.frame, limit: limit, top: $0.frame.minY, bottom: $0.frame.maxY) }
        }
        for index in areas.indices {
            areas[index].beside = areas.indices.filter {
                $0 != index && areas[$0].frame.minX < areas[index].frame.maxX - 1
                    && areas[index].frame.minX < areas[$0].frame.maxX - 1
            }
        }
        for canBorrow in [false, true] {
            var isGrowing = true
            while isGrowing {
                isGrowing = false
                for index in areas.indices where areas[index].height < RowLayout.finger {
                    if growUp(&areas, index, canBorrow) { isGrowing = true }
                    if growDown(&areas, index, canBorrow) { isGrowing = true }
                }
            }
        }
        var next = 0
        for row in rows.indices {
            for block in rows[row].blocks.indices {
                let area = areas[next]
                rows[row].blocks[block].touch = CGRect(
                    x: area.frame.minX, y: area.top, width: area.frame.width, height: area.height)
                next += 1
            }
        }
    }

    /// 一次长一点，大家轮着来，抢同一处空白时才会各得一半。差得比 0.01 还小就算到了，不然会被浮点误差拖住，没完没了。
    private static func growUp(_ areas: inout [Area], _ index: Int, _ canBorrow: Bool) -> Bool {
        let own = areas[index]
        let step = min(1, RowLayout.finger - own.height)
        let to = own.top - step
        guard step > 0.01, to >= own.limit.lowerBound else { return false }
        let inWay = own.beside.filter { areas[$0].top < own.top && areas[$0].bottom > to }
        guard inWay.isEmpty || canBorrow && inWay.allSatisfy({ areas[$0].height - step >= RowLayout.finger }) else {
            return false
        }
        for other in inWay { areas[other].bottom = to }
        areas[index].top = to
        return true
    }

    private static func growDown(_ areas: inout [Area], _ index: Int, _ canBorrow: Bool) -> Bool {
        let own = areas[index]
        let step = min(1, RowLayout.finger - own.height)
        let to = own.bottom + step
        guard step > 0.01, to <= own.limit.upperBound else { return false }
        let inWay = own.beside.filter { areas[$0].bottom > own.bottom && areas[$0].top < to }
        guard inWay.isEmpty || canBorrow && inWay.allSatisfy({ areas[$0].height - step >= RowLayout.finger }) else {
            return false
        }
        for other in inWay { areas[other].top = to }
        areas[index].bottom = to
        return true
    }
}
