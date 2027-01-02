#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 正在新建的那块：直接在里面写名字。整块能拖，拖上下边改长短。
    struct SketchBlock: View {
        let desk: Desk
        let block: ColumnLayout.Block
        let isWide: Bool
        @State private var turn = 0

        var body: some View {
            let tone = desk.tone(block.item)
            let size = block.frame.size
            let shape = RoundedRectangle(cornerRadius: 4)
            // 高的从上面写起；矮的只有一行，字在正中。
            let isLarge = isWide && size.height >= 22
            let (line, lead, small): (CGFloat, CGFloat, CGFloat) = isLarge ? (20, 12, 12) : (16, 10, 11)
            let hasSecondLine = !isWide && size.height >= 38
            let more: CGFloat = size.width > 70 && size.height >= 20 ? 24 : 0
            let stamp = desk.isDrawing || isWide ? Say.range(block.item) : Say.clock(block.item.start)
            let isBeside = isWide && size.width > 220
            let room =
                size.width - lead - 6 - (hasSecondLine ? 0 : more) - (isBeside ? Words.width(stamp, small) + 10 : 0)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if desk.isDrawing {
                        Text(isWide ? String(localized: "新日程") : stamp)
                            .font(.system(size: isLarge ? 14 : isWide ? 12 : 11, weight: .medium)).monospacedDigit()
                            .opacity(isWide ? 0.55 : 1).fixedSize()
                    } else {
                        SketchName(desk: desk, size: isLarge ? 14 : 12, room: room, color: tone.text, turn: turn)
                    }
                    if isBeside { time(stamp, small) }
                }
                .frame(height: line)
                if hasSecondLine, !desk.isDrawing { time(stamp, 11).frame(height: 15) }
            }
            .padding(.leading, lead)
            .padding(.top, size.height < line + 12 ? max(0, (size.height - line) / 2) : isLarge ? 5 : 4)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(alignment: .leading) { tone.bar.frame(width: 3) }
            .background(tone.back)
            .clipShape(shape)
            .overlay { shape.strokeBorder(tone.bar, lineWidth: 1.5) }
            .foregroundStyle(tone.text)
            .background { shape.fill(.black.opacity(0.001)).shadow(color: .black.opacity(0.14), radius: 8, y: 3) }
            .contentShape(.rect)
            // 点它自己：接着写名字。
            .onTapGesture { turn += 1 }
            .overlay { Edges(block: block) }
            .overlay(alignment: isWide || !hasSecondLine ? .topTrailing : .bottomTrailing) {
                if more > 0, !desk.isDrawing {
                    MoreButton(desk: desk).frame(width: more, height: min(24, size.height))
                        .padding(.top, isWide && size.height >= 32 ? 3 : 0)
                }
            }
            .sketchEditor(
                desk, anchor: .rect(.rect(CGRect(x: 0, y: 0, width: size.width, height: min(size.height, 40)))),
                edge: .trailing
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("新日程，\(Say.range(block.item))")
            .accessibilityIdentifier("draft")
            .accessibilityActions {
                Button("提前 15 分钟") { shift(.whole, -15) }
                Button("推后 15 分钟") { shift(.whole, 15) }
                Button("加长 15 分钟") { shift(.bottom, 15) }
                Button("缩短 15 分钟") { shift(.bottom, -15) }
            }
        }

        private func time(_ text: String, _ size: CGFloat) -> some View {
            Text(text).font(.system(size: size)).monospacedDigit().fixedSize()
        }
        private func shift(_ part: Placement.Part, _ minutes: Int) {
            if let sketch = desk.sketch { desk.drag(sketch, part, minutes: minutes) }
        }
    }

    /// 月里正在新建的那件：浮在那一天上的一张小纸。格子再挤也写得下，别的事也不用让位。
    struct SketchCard: View {
        let desk: Desk
        let item: DayItem
        /// The day it is written on. The name may say another one.
        let day: Int
        let frame: CGRect
        /// 小窗往哪边开，才不伸到窗口外面。
        let edge: Edge
        @State private var turn = 0

        var body: some View {
            let tone = desk.tone(item)
            let isElsewhere = item.days.lowerBound != day
            let when = item.isStrip ? Say.when(item, in: desk.model.ruler) : Say.range(item)
            let date = Say.monthDay(desk.model.ruler.day(item.days.lowerBound))
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    SketchName(desk: desk, size: 14, room: frame.width - 52, color: tone.text, turn: turn).frame(height: 22)
                    // 名字里写了几点，这里马上跟着变。
                    Text(verbatim: isElsewhere && !item.isStrip ? "\(date) \(when)" : when)
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1).frame(height: 18)
                        .accessibilityIdentifier("draft-time")
                }
                Spacer(minLength: 0)
                MoreButton(desk: desk).foregroundStyle(Color.soft).frame(width: 28, height: 24)
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 9)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .background(alignment: .leading) { tone.bar.frame(width: 3) }
            .background(Color.float)
            .clipShape(.rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(tone.bar, lineWidth: 1.5) }
            .background {
                RoundedRectangle(cornerRadius: 6).fill(Color.float).shadow(color: .black.opacity(0.16), radius: 12, y: 6)
            }
            .contentShape(.rect)
            .onTapGesture { turn += 1 }
            .sketchEditor(desk, anchor: .rect(.bounds), edge: edge)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("新日程，\(Say.when(item, in: desk.model.ruler))")
        }
    }

    extension View {
        /// 写着名字时要改别的：完整编辑的小窗指着它。点小窗外面就存好。
        fileprivate func sketchEditor(_ desk: Desk, anchor: PopoverAttachmentAnchor, edge: Edge) -> some View {
            let isShown = Binding {
                desk.editing?.isNew == true
            } set: {
                if !$0, desk.editing?.isNew == true { desk.finish() }
            }
            return popover(isPresented: isShown, attachmentAnchor: anchor, arrowEdge: edge) {
                if let editing = desk.editing { EventEditor(desk: desk, editing: editing) }
            }
        }
    }

    /// 写名字的地方。只有字那么宽，后面空着的地方还能拖整块。
    private struct SketchName: View {
        let desk: Desk
        let size: CGFloat
        let room: CGFloat
        let color: Color
        /// Goes up when the cursor should go back into the name.
        let turn: Int

        var body: some View {
            let prompt = String(localized: "新日程")
            let name = desk.sketch?.title ?? ""
            TextField(
                "名字", text: Binding(get: { desk.sketch?.title ?? "" }, set: { desk.rename($0) }),
                prompt: Text(prompt).foregroundStyle(color.opacity(0.55))
            )
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(color)
            .autocorrectionDisabled()
            .onSubmit { desk.endSketch() }
            // 输入法正在选字时，esc 归输入法，不会走到这里。
            .onExitCommand { desk.dropSketch() }
            .frame(width: max(30, min(room, Words.width(name.isEmpty ? prompt : name, size) + 16)), alignment: .leading)
            .accessibilityLabel("名字")
            .accessibilityIdentifier("draft-name")
            .background { Cursor(turn: desk.editing == nil ? turn : nil) }
        }
    }

    /// 把光标放进名字框。换过视图以后，SwiftUI 的 @FocusState 有时不生效，那块出来了却打不进字，所以直接交给 AppKit。
    private struct Cursor: NSViewRepresentable {
        /// 变一次，就再放一次。nil：完整编辑开着，光标归它。
        let turn: Int?

        func makeNSView(context: Context) -> Place { Place() }
        func updateNSView(_ view: Place, context: Context) { view.want(turn) }

        final class Place: NSView {
            private var turn: Int?
            private var task: Task<Void, Never>?

            override func hitTest(_ point: NSPoint) -> NSView? { nil }
            override func viewDidMoveToWindow() {
                if window == nil { task?.cancel() } else if turn != nil { put() }
            }
            func want(_ new: Int?) {
                guard new != turn else { return }
                turn = new
                if new == nil { task?.cancel() } else if window != nil { put() }
            }

            /// 名字框和弹窗的收尾都要过一会儿才就位，没放进去就再试。
            private func put() {
                task?.cancel()
                task = Task { [weak self] in
                    for _ in 0..<20 {
                        guard !Task.isCancelled, let self, let window else { return }
                        if NSApp.isActive, !window.isKeyWindow { window.makeKey() }
                        if let field = field(in: window.contentView) {
                            if field.currentEditor() != nil { return }
                            if window.makeFirstResponder(field) {
                                field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
                            }
                        }
                        try? await Task.sleep(for: .milliseconds(20))
                    }
                }
            }
            /// 和自己叠在一起的那个输入框。
            private func field(in view: NSView?) -> NSTextField? {
                guard let view else { return nil }
                if let field = view as? NSTextField, field.isEditable,
                    field.convert(field.bounds, to: nil).intersects(convert(bounds, to: nil))
                {
                    return field
                }
                return view.subviews.lazy.compactMap { self.field(in: $0) }.first
            }
        }
    }

    /// 从名字进完整编辑。
    private struct MoreButton: View {
        let desk: Desk

        var body: some View {
            Button {
                desk.editOpen()
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(Bare())
            .help("完整编辑：地点、日历、重复（⌘E）")
            .accessibilityLabel("完整编辑")
        }
    }
#endif
