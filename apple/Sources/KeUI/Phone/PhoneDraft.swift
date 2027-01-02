#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// The event being written. The name goes straight into the block; all of it can be dragged, and a dot on each edge
    /// changes how long it is.
    struct DraftBlock: View {
        let desk: Desk
        let block: PhoneDayLayout.Block
        @FocusState private var isWriting: Bool
        @Environment(\.scenePhase) private var phase

        /// A little more above and below, so that a finger can take hold of an edge.
        static let reach: CGFloat = 16

        var body: some View {
            let tone = desk.tone(block.item)
            let (face, height) = (block.face, block.frame.height)
            let shape = RoundedRectangle(cornerRadius: 4)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField(
                    "名字", text: Binding(get: { desk.sketch?.title ?? "" }, set: { desk.rename($0) }),
                    prompt: Text("新日程").foregroundStyle(tone.text.opacity(0.55))
                )
                .font(.system(size: face.font, weight: .medium))
                .focused($isWriting)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .onSubmit { end() }
                .accessibilityLabel("名字")
                .accessibilityIdentifier("draft-name")
                if block.frame.width > 150 {
                    Text(face.time).font(.system(size: face.timeFont)).monospacedDigit().fixedSize().padding(.trailing, 8)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(tone.text)
            .tint(Color.nowRed)
            .frame(height: face.line)
            .padding(.leading, face.lead)
            .padding(.top, height < face.line + 14 ? (height - face.line) / 2 : 6)
            .frame(width: block.frame.width, height: height, alignment: .topLeading)
            .background(alignment: .leading) { tone.bar.frame(width: 3) }
            .background(tone.back)
            .clipShape(shape)
            .overlay { shape.strokeBorder(tone.bar, lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .overlay(alignment: .topTrailing) { dot(tone).offset(x: -18, y: -6) }
            .overlay(alignment: .bottomLeading) { dot(tone).offset(x: 18, y: 6) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("新日程，\(Say.range(block.item))")
            .accessibilityActions {
                Button("提前 15 分钟") { shift(.whole, -15) }
                Button("推后 15 分钟") { shift(.whole, 15) }
                Button("加长 15 分钟") { shift(.bottom, 15) }
                Button("缩短 15 分钟") { shift(.bottom, -15) }
            }
            .onAppear { isWriting = true }
            // The keyboard went down: like a tap somewhere else. Not when something lies over it, or the app is put away.
            .onChange(of: isWriting) { if !isWriting, isOnTop { end() } }
            .onChange(of: isOnTop) { if isOnTop { isWriting = true } }
        }

        private var isOnTop: Bool { phase == .active && desk.editing == nil && desk.model.notice?.isFailure != true }
        private func end() { withAnimation { _ = desk.endSketch() } }

        private func shift(_ part: Placement.Part, _ minutes: Int) {
            if let sketch = desk.sketch { desk.drag(sketch, part, minutes: minutes) }
        }

        private func dot(_ tone: Tone) -> some View {
            Circle().fill(Color.paper).overlay { Circle().strokeBorder(tone.bar, lineWidth: 2) }.frame(width: 12, height: 12)
                .accessibilityHidden(true)
        }
    }

    /// Right above the keyboard: never mind, from when to when, and everything else there is to say.
    struct DraftBar: View {
        let desk: Desk

        var body: some View {
            if let item = desk.sketchItem {
                HStack(spacing: 4) {
                    Button {
                        withAnimation { desk.dropSketch() }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .medium)).frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("不要了")
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        Text(Say.range(item)).fontWeight(.medium).foregroundStyle(Color.ink)
                        Text(Say.span(item.end - item.start)).foregroundStyle(Color.soft)
                    }
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("draft-time")
                    Spacer(minLength: 0)
                    Button {
                        desk.editOpen()
                    } label: {
                        Text("更多").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                    }
                    .accessibilityHint("改日历、重复、地点")
                }
                .font(.system(size: 16))
                .foregroundStyle(Color.ink)
                .buttonStyle(Bare())
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, 8)
                .frame(height: 46)
                // Painted further down, so that the axis does not show behind the round corners of the keyboard.
                .background(alignment: .top) { Color.float.frame(height: 90) }
                .overlay(alignment: .top) { Color.line.frame(height: 0.5) }
            }
        }
    }
#endif
