#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 一件日程，点一下看细节。只在自己变了的时候重画。
    struct PhoneBlock: View, @MainActor Equatable {
        let desk: Desk
        let block: RowLayout.Block
        let ruler: WeekRuler
        let isFaded: Bool
        let show: (WeekItem) -> Void

        static func == (left: PhoneBlock, right: PhoneBlock) -> Bool {
            left.block == right.block && left.ruler == right.ruler && left.isFaded == right.isFaded
        }

        private var item: WeekItem { block.item }

        var body: some View {
            Button(Say.title(item)) { show(item) }
                .buttonStyle(Face(block: block, tone: block.isPast ? .past : desk.tone(item), isFaded: isFaded))
                .accessibilityLabel(Say.spoken(item, in: ruler))
                .accessibilityValue(
                    item.isLive(at: desk.now) ? String(localized: "正在进行") : block.isPast ? String(localized: "已过") : ""
                )
                .accessibilityHint("看细节")
                .accessibilityActions {
                    if desk.model.whyFixed(item.event) == nil {
                        if !item.isStrip {
                            Button("提前 15 分钟") { desk.nudge(item, minutes: -15) }
                            Button("推后 15 分钟") { desk.nudge(item, minutes: 15) }
                        }
                        Button("提前一天") { desk.nudge(item, days: -1) }
                        Button("推后一天") { desk.nudge(item, days: 1) }
                    }
                }
        }

        /// 按钮的范围比画出来的块大：范围在外面，块在它该在的位置。
        private struct Face: ButtonStyle {
            let block: RowLayout.Block
            let tone: Tone
            let isFaded: Bool

            func makeBody(configuration: Configuration) -> some View {
                let (frame, touch) = (block.frame, block.touch)
                let inner = CGPoint(x: frame.minX - touch.minX, y: frame.minY - touch.minY)
                PhoneBlockFace(block: block, tone: tone, isPressed: configuration.isPressed && !isFaded)
                    .opacity(isFaded ? 0.28 : 1)
                    .offset(x: inner.x, y: inner.y)
                    .frame(width: touch.width, height: touch.height, alignment: .topLeading)
                    .geometryGroup()
                    .contentShape(.rect)
                    // 旁白的框画在看得见的块上，不画触控范围。
                    .contentShape(.accessibility, Rectangle().size(frame.size).offset(inner))
            }
        }
    }

    /// 一块日程的样子。每行字的位置都是算好的，不会裁掉半行。
    struct PhoneBlockFace: View {
        let block: RowLayout.Block
        let tone: Tone
        var isLifted = false
        var isPressed = false

        private var face: RowLayout.Face { block.face }

        var body: some View {
            let right: CGFloat = block.runsOn ? 0 : 4
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: right, topTrailingRadius: right)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(face.rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(row).font(.system(size: face.font, weight: block.isPast ? .regular : .medium)).fixedSize()
                        if face.place == .beside { time.padding(.leading, face.gap) }
                        if face.place == .trailing {
                            Spacer(minLength: 0)
                            time.padding(.trailing, block.runsOn ? 32 : 8)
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
            .mask { if block.isTorn { Torn() } else { Rectangle() } }
            .overlay { if isLifted { shape.strokeBorder(tone.bar, lineWidth: 1) } }
            .foregroundStyle(tone.text)
            // 块移动时，里面的字跟着块一起走。
            .geometryGroup()
        }

        private var time: some View { Text(face.time).font(.system(size: face.timeFont)).monospacedDigit().fixedSize() }
    }

    /// 画不下的块：下边缘撕开，底下露出一小截。
    private nonisolated struct Torn: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            let (teeth, tip) = (rect.maxY - 15, rect.maxY - 9)
            path.move(to: rect.origin)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: teeth))
            let count = max(1, Int((rect.width / 12).rounded()))
            let step = rect.width / CGFloat(count)
            for index in 0..<count {
                let right = rect.maxX - CGFloat(index) * step
                path.addLine(to: CGPoint(x: right - step / 2, y: tip))
                path.addLine(to: CGPoint(x: right - step, y: teeth))
            }
            path.closeSubpath()
            path.addRect(CGRect(x: rect.minX, y: rect.maxY - 4, width: rect.width, height: 4))
            return path
        }
    }
#endif
