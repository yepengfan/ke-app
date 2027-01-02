#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 一件日程，点一下看细节，按住再拖改时间。
    struct PhoneBlock: View {
        let desk: Desk
        let block: PhoneDayLayout.Block
        let isFaded: Bool
        let tap: (DayItem) -> Void

        var body: some View {
            let item = block.item
            let isPast = item.isPast(at: desk.now)
            Button(Say.title(item)) { tap(item) }
                .buttonStyle(Style(block: block, tone: isPast ? .past : desk.tone(item), isPast: isPast, isFaded: isFaded))
                .allowsHitTesting(!item.id.isUnsaved)
                .accessibilityLabel(Say.spoken(item, in: desk.model.ruler))
                .accessibilityValue(
                    item.isLive(at: desk.now) ? String(localized: "正在进行") : isPast ? String(localized: "已过") : ""
                )
                .accessibilityHint("看细节")
                .accessibilitySortPriority(-Double(item.start))
                .accessibilityActions { NudgeActions(desk: desk, item: item) }
        }

        private struct Style: ButtonStyle {
            let block: PhoneDayLayout.Block
            let tone: Tone
            let isPast: Bool
            let isFaded: Bool

            func makeBody(configuration: Configuration) -> some View {
                PhoneBlockFace(block: block, tone: tone, isPast: isPast, isPressed: configuration.isPressed && !isFaded)
                    .opacity(isFaded ? 0.28 : 1)
                    .contentShape(.rect)
            }
        }
    }

    /// 一块日程的样子。每行字的位置都是算好的，不会裁掉半行。
    struct PhoneBlockFace: View {
        let block: PhoneDayLayout.Block
        let tone: Tone
        var isPast = false
        var isLifted = false
        var isPressed = false

        private var face: PhoneDayLayout.Face { block.face }

        var body: some View {
            let right: CGFloat = block.runsOn ? 0 : 4
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: right, topTrailingRadius: right)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(face.rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(row).font(.system(size: face.font, weight: isPast ? .regular : .medium)).fixedSize()
                        if face.place == .beside { time.padding(.leading, face.gap) }
                        if face.place == .trailing {
                            Spacer(minLength: 0)
                            time.padding(.trailing, block.runsOn ? Phone.margin + 4 : 8)
                        }
                    }
                    .frame(height: face.line)
                }
                if face.place == .below { time.frame(height: face.timeFont / 11 * 14) }
            }
            .padding(.leading, face.lead)
            .padding(.top, face.top)
            .frame(width: block.frame.width, height: max(1, block.frame.height), alignment: .topLeading)
            .background(alignment: .leading) { tone.bar.frame(width: 3) }
            .background(tone.back)
            // 手指按着的是哪块，先让人看见，再决定抬不抬手。
            .overlay { if isPressed { tone.bar.opacity(0.22) } }
            .clipShape(shape)
            .overlay { if isLifted { shape.strokeBorder(tone.bar, lineWidth: 1) } }
            .foregroundStyle(tone.text)
            // 块移动时，里面的字跟着块一起走。
            .geometryGroup()
        }

        private var time: some View { Text(face.time).font(.system(size: face.timeFont)).monospacedDigit().fixedSize() }
    }
#endif
