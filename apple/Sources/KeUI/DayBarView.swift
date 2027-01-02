import KeLayout
import SwiftUI

/// 时间条：三个浅槽是上午、下午、晚上，块是有事的时间，槽空着就是有空。
struct DayBarView: View {
    let desk: Desk
    let bar: DayBar
    let size: CGSize
    /// 底下有选中的底色。
    var isPicked = false
    /// 旁边一页的现在，按它自己的尺子算。没有就是正在看的这一页。
    var now: Int?

    #if os(macOS)
        private static let (gap, slot, piece, over): (CGFloat, CGFloat, CGFloat, CGFloat) = (3, 2, 1.5, 4)
    #else
        private static let (gap, slot, piece, over): (CGFloat, CGFloat, CGFloat, CGFloat) = (2, 1.5, 1, 3)
    #endif
    /// 块在两头、“现在”在上下，都会伸出去一点。
    private static let room: CGFloat = 6

    var body: some View {
        let now = now ?? desk.now
        Canvas { context, _ in
            context.translateBy(x: Self.room, y: Self.room)
            func fill(_ x: CGFloat, _ width: CGFloat, _ radius: CGFloat, _ color: Color) {
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(radius, width / 2)), with: .color(color))
            }
            for slot in DayBar.slots(size.width, gap: Self.gap) {
                fill(slot.x, slot.width, Self.slot, isPicked ? .slotPicked : .slot)
            }
            for piece in bar.pieces {
                fill(piece.x, piece.width, Self.piece, piece.item.isPast(at: now) ? .pastBar : desk.tone(piece.item).bar)
            }
            if let x = bar.now {
                let line = CGRect(x: x - 0.75, y: -Self.over, width: 1.5, height: size.height + 2 * Self.over)
                context.fill(Path(line), with: .color(.nowRed))
            }
        }
        .frame(width: size.width + 2 * Self.room, height: size.height + 2 * Self.room)
        .padding(-Self.room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
