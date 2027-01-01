#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 手里拿着的那一块。和周视图分开放：手指每动一下，只有浮着的那块重画。
    @Observable
    final class Carry {
        /// 拿起来的是哪一块，长在原来的位置。
        private(set) var block: RowLayout.Block?
        private(set) var finger = CGPoint.zero
        /// 在哪一天上面。
        private(set) var day = 0
        /// 放下的话从几点开始。还没拖动时没有。
        private(set) var to: Int?
        private(set) var drops = 0
        /// 刚长按过或者刚划过，抬手不算点。
        @ObservationIgnored private(set) var isBusy = false
        @ObservationIgnored private var turn = 0

        /// 这一周的左上角现在在屏幕哪里，随滚动变。
        @ObservationIgnored var canvas: CGFloat = 0
        @ObservationIgnored var offset: CGFloat = 0
        @ObservationIgnored var view = CGRect.zero
        @ObservationIgnored private(set) var first = CGPoint.zero
        /// 按下的地方，按这一周自己的坐标。
        @ObservationIgnored private(set) var grab = CGPoint.zero
        @ObservationIgnored private var ticking: Task<Void, Never>?

        func lift(_ block: RowLayout.Block, at point: CGPoint, tick: @escaping () -> Void) {
            isBusy = true
            (self.block, day, to) = (block, block.day, nil)
            (finger, first, grab) = (point, point, CGPoint(x: point.x, y: point.y - canvas))
            ticking = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(16))
                    if !Task.isCancelled { tick() }
                }
            }
        }

        func move(to point: CGPoint, _ layout: RowLayout) {
            guard block != nil else { return }
            finger = point
            follow(layout)
        }

        /// 打开的那天，位置就是时间；别的日子只改日期，几点不变。
        func follow(_ layout: RowLayout) {
            guard let block else { return }
            let y = finger.y - canvas
            // 手抖不算拖。
            guard to != nil || abs(y - grab.y) >= 5 else { return }
            let row = layout.rows[layout.day(under: y)]
            let start =
                row.isOpen && !block.item.isStrip
                ? layout.time(at: block.frame.minY + y - grab.y, in: row) : block.item.start(movedBy: row.day - block.day)
            if day != row.day { day = row.day }
            if to != start { to = start }
        }

        /// 放下，返回新的开始。没有拖动就没有。
        func letGo() -> Int? {
            defer { (block, to) = (nil, nil) }
            ticking?.cancel()
            ticking = nil
            rest()
            if to != nil { drops += 1 }
            return to
        }

        /// 歇一下再认“点”。
        func rest() {
            isBusy = true
            turn += 1
            let mine = turn
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                if turn == mine, block == nil { isBusy = false }
            }
        }
    }

    /// 浮起来的那块，和它要去哪天几点。
    struct Lifted: View {
        let desk: Desk
        let carry: Carry
        let layout: RowLayout
        let screen: CGSize
        @State private var bubble = CGSize(width: 200, height: 60)

        var body: some View {
            if let block = carry.block { lifted(block) }
        }

        private func lifted(_ old: RowLayout.Block) -> some View {
            let block = shown(old)
            let row = layout.rows[carry.day]
            // 打开的那天，一格一格落在真实的位置；别处跟着手指。
            let free = old.frame.minY + carry.finger.y - carry.grab.y
            let real = row.isOpen && !old.item.isStrip ? carry.to.map { layout.y($0, in: row) + carry.canvas } : nil
            let y = max(66, min(real ?? free, screen.height - 20 - min(block.frame.height, 60)))
            let isAbove = y - bubble.height - 8 >= 58
            let (big, small) = words(old)
            return ZStack(alignment: .topLeading) {
                PhoneBlockFace(block: block, tone: desk.tone(old.item), isLifted: true)
                    .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
                    .offset(x: block.frame.minX, y: y)
                VStack(alignment: .leading, spacing: 0) {
                    if let big { Text(big).font(.song(24 * layout.scale, bold: true)).foregroundStyle(Color.ink) }
                    Text(small).font(.system(size: 13 * layout.scale)).foregroundStyle(Color.soft)
                }
                .monospacedDigit()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.float, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
                .onGeometryChange(for: CGSize.self) {
                    $0.size
                } action: {
                    bubble = $0
                }
                .offset(
                    x: max(16, min(block.frame.minX, screen.width - 16 - bubble.width)),
                    y: isAbove ? y - bubble.height - 8 : y + block.frame.height + 8)
            }
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }

        /// 和原来一样大的一块，写着新的开始时间。
        private func shown(_ old: RowLayout.Block) -> RowLayout.Block {
            var block = old
            (block.isPast, block.runsOn) = (false, false)
            if old.item.isStrip {
                block.frame.size.width = min(block.frame.width, screen.width - block.frame.minX - RowLayout.margin)
            } else if let to = carry.to {
                block.face.time = Say.clock(to)
            }
            return block
        }

        private func words(_ old: RowLayout.Block) -> (big: String?, small: String) {
            let item = old.item
            guard let to = carry.to else {
                if item.isStrip { return (nil, String(localized: "拖到哪天就是哪天")) }
                return (nil, layout.rows[old.day].isOpen ? String(localized: "上下拖改时间，拖到别的日子改日期") : String(localized: "拖到别的日子改日期"))
            }
            let day = desk.model.ruler.day(WeekRuler.dayIndex(to))
            let place = String(localized: "\(Say.weekday(day)) \(String(day.day)) 日")
            let range = Say.range(WeekItem(event: item.event, start: to, end: to + item.end - item.start))
            if item.isStrip { return (place, item.isAllDay ? String(localized: "全天") : String(localized: "\(Say.clock(to)) 起")) }
            if carry.day != old.day { return (place, range) }
            return (range, layout.rows[carry.day].isOpen ? place : range)
        }
    }
#endif
