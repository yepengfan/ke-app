#if os(macOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 一件日程：点一下在旁边弹出细节，再点一下收起，双击直接编辑。三个视图共用，样子各画各的。
    struct OpenButton<Face: View>: View {
        let desk: Desk
        let item: DayItem
        let id: BlockID
        let size: CGSize
        /// 名字没写全。
        let isCut: Bool
        @ViewBuilder let face: (_ isOpen: Bool) -> Face
        /// 弹出框因为哪一次按下而关掉。同一次按下不再打开它。
        @State private var closedBy = -1

        private var isOpen: Bool { desk.open == id }

        var body: some View {
            let spoken = Say.spoken(item, in: desk.model.ruler)
            Button(action: click) {
                face(isOpen)
            }
            .buttonStyle(Bare())
            .popover(isPresented: isShown, attachmentAnchor: anchor, arrowEdge: .trailing) { Card(desk: desk, item: item) }
            .allowsHitTesting(!item.id.isUnsaved)
            // 名字没写全时，指针停一会儿就看得到全名。
            .help(isCut ? Say.title(item) : "")
            .accessibilityLabel(item.id == .preview ? String(localized: "预览：\(spoken)") : spoken)
            .accessibilityValue(
                item.isLive(at: desk.now)
                    ? String(localized: "正在进行") : item.isPast(at: desk.now) ? String(localized: "已过") : ""
            )
            .accessibilityActions { NudgeActions(desk: desk, item: item) }
        }

        private func click() {
            guard desk.question == nil, desk.endSketch() else { return }
            // 第二下之前，第一下已经弹出了细节，又因为第二次按下关掉了。
            if Click.isDouble {
                desk.open = id
                if desk.canMove(item) { desk.edit(item.event) }
                return
            }
            let event = NSApp.currentEvent
            if event?.type == .leftMouseUp, event?.eventNumber == closedBy { return }
            desk.open = isOpen ? nil : id
        }

        private var isShown: Binding<Bool> {
            Binding {
                isOpen
            } set: { shown in
                guard !shown, isOpen else { return }
                if let event = NSApp.currentEvent, event.type == .leftMouseDown { closedBy = event.eventNumber }
                if desk.editing == nil { desk.open = nil } else { desk.finish() }
            }
        }

        private var anchor: PopoverAttachmentAnchor {
            .rect(.rect(CGRect(x: 0, y: 0, width: size.width, height: min(size.height, 40))))
        }
    }

    /// 当天和周视图里的一件。上下边能拉长短。
    struct BlockButton: View {
        let desk: Desk
        let block: ColumnLayout.Block
        let isMoving: Bool

        var body: some View {
            let item = block.item
            let isPast = item.isPast(at: desk.now)
            OpenButton(desk: desk, item: item, id: block.id, size: block.frame.size, isCut: block.isCut) { isOpen in
                BlockFace(
                    block: block, tone: isPast ? .past : desk.tone(item), isPast: isPast, isPreview: item.id == .preview,
                    isOpen: isOpen, isMoving: isMoving)
            }
            .overlay { if !item.isStrip, desk.model.whyFixed(item.event) == nil { Edges(block: block) } }
        }
    }

    /// 一块日程的样子。每行字的位置都是算好的，不会裁掉半行。
    private struct BlockFace: View {
        let block: ColumnLayout.Block
        let tone: Tone
        let isPast: Bool
        let isPreview: Bool
        let isOpen: Bool
        let isMoving: Bool

        private var item: DayItem { block.item }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(block.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: block.space) {
                        Text(line).font(.system(size: block.font, weight: isPast ? .regular : .medium)).fixedSize()
                        if block.time == .beside { clock(block.stamp) }
                    }
                    .frame(height: block.line)
                }
                if block.time == .below { clock(block.stamp).frame(height: block.under) }
            }
            .padding(.leading, block.lead)
            .padding(.top, block.top)
            .frame(width: block.frame.width, height: block.frame.height, alignment: .topLeading)
            .overlay(alignment: .bottomLeading) {
                // 过了零点还没完的，在这一天的最底下说到几点。
                if !item.isStrip, block.day < item.days.upperBound, block.frame.height > 70, !saysEnd {
                    clock(String(localized: "到 \(block.frame.width < 90 ? Say.clock(item.end) : Say.end(item))"))
                        .padding(.leading, block.lead).padding(.bottom, 5)
                }
            }
            .background(alignment: .leading) { tone.bar.frame(width: 3) }
            .background(isPreview ? .paper : tone.back)
            .clipShape(.rect(cornerRadius: 4))
            .overlay {
                if isPreview || isOpen || isMoving { RoundedRectangle(cornerRadius: 4).strokeBorder(tone.bar, lineWidth: 1) }
            }
            .background { if block.isRaised { Color.paper.clipShape(.rect(cornerRadius: 5)).padding(-1.5) } }
            .foregroundStyle(tone.text)
            .shadow(color: .black.opacity(isMoving ? 0.18 : 0), radius: isMoving ? 14 : 0, y: isMoving ? 8 : 0)
        }

        /// 时间已经写全了。
        private var saysEnd: Bool { block.time != .none && block.stamp != Say.clock(item.start) }
        private func clock(_ text: String) -> some View {
            Text(text).font(.system(size: block.small)).monospacedDigit().fixedSize()
        }
    }

    /// 点开一件事的小窗：先看细节，要改就在原地换成编辑。
    private struct Card: View {
        let desk: Desk
        let item: DayItem

        var body: some View {
            if let editing = desk.editing, editing.id == item.id {
                EventEditor(desk: desk, editing: editing)
            } else {
                Detail(desk: desk, item: item)
            }
        }
    }

    /// 旁边弹出的细节。
    private struct Detail: View {
        let desk: Desk
        let item: DayItem

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(Say.title(item)).font(.system(size: 15, weight: .semibold)).lineSpacing(3).accessibilityAddTraits(.isHeader)
                Text(Say.when(item, in: desk.model.ruler)).monospacedDigit().foregroundStyle(Color.soft)
                Facts(desk: desk, item: item).padding(.top, 8)
                actions
            }
            .font(.system(size: 13))
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18).padding(.vertical, 16)
            .frame(width: 264, alignment: .leading)
        }

        @ViewBuilder private var actions: some View {
            let why = desk.model.whyFixed(item.event)
            if why != .calendarReadOnly {
                HStack(spacing: 8) {
                    if why == nil {
                        Button("编辑") { desk.edit(item.event) }.help("编辑（⌘E，或者双击日程）")
                    }
                    Button("删除") { leave { desk.delete(item.event) } }
                        .keyboardShortcut(.delete, modifiers: []).help("删除（⌫）")
                }
                .controlSize(.regular)
                .padding(.top, 12)
            }
        }

        /// 先收起弹出框，再做下一步，免得两个窗口抢。
        private func leave(_ next: @escaping () -> Void) {
            desk.open = nil
            Task { next() }
        }
    }

    /// 日期下面的全天日程。左右拖改日期。
    struct BandRow: View {
        let desk: Desk
        let width: CGFloat
        @State private var press: (item: DayItem?, start: Int)?

        /// 再多就在里面滚，时间那一块至少留得下来。露出半行，看得出下面还有。
        private static let most: CGFloat = 4.5 * 28

        var body: some View {
            let blocks = ColumnLayout.band(desk.drawn, width: width)
            let height = blocks.map(\.frame.maxY).max() ?? 0
            ScrollView {
                ZStack(alignment: .topLeading) {
                    ForEach(blocks) { block in
                        BlockButton(desk: desk, block: block, isMoving: desk.held?.id == block.item.id)
                            .offset(x: block.frame.minX, y: block.frame.minY)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .contentShape(.rect)
                .highPriorityGesture(dragging(blocks))
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(height <= Self.most)
            .scrollClipDisabled(height <= Self.most)
            .frame(width: width, height: min(height, Self.most))
            .padding(.bottom, blocks.isEmpty ? 0 : 12)
            // 只有一件时，也让它有自己的位置，旁白才指得准。
            .accessibilityElement(children: .contain)
            .accessibilityLabel("全天")
            .onChange(of: desk.held == nil) { _, isFree in if isFree { press?.item = nil } }
            .onChange(of: desk.target) {
                guard let target = desk.target, target.isOpening, let block = blocks.first(where: { $0.item.id == target.id })
                else { return }
                Task { desk.open = block.id }
            }
        }

        private func dragging(_ blocks: [ColumnLayout.Block]) -> some Gesture {
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    if press == nil {
                        let hit = blocks.last { $0.frame.contains(value.startLocation) && !$0.item.id.isUnsaved }?.item
                        let isFree = desk.held == nil && desk.question == nil
                        let item = hit.flatMap { isFree && desk.endSketch() && desk.canMove($0) ? $0 : nil }
                        press = (item, item?.start ?? 0)
                        if let item {
                            desk.open = nil
                            desk.hold(item, at: item.start..<item.end)
                        }
                    }
                    guard let item = press?.item else { return }
                    let start = item.start(
                        movedBy: Int((value.translation.width / ColumnLayout.column(width)).rounded()), within: 0...6)
                    if press?.start != start {
                        press?.start = start
                        desk.hold(item, at: start..<start + item.end - item.start)
                    }
                }
                .onEnded { _ in
                    let done = press
                    press = nil
                    if let done, let item = done.item { desk.drop(item, at: done.start..<done.start + item.end - item.start) }
                }
        }
    }

    /// 一句话新建。听懂了就在日历里先画出来，按 ↩ 才添加。
    struct AskBox: View {
        @Bindable var desk: Desk
        /// 指着月历里的格子时窄一点，不伸到窗口外面，也少挡几天。
        var width: CGFloat = 560
        @FocusState private var isTyping: Bool

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                TextField("写一句话", text: $desk.sentence, prompt: Text(Wording.example(on: desk.base)))
                    .textFieldStyle(.plain).font(.system(size: 20)).labelsHidden()
                    .autocorrectionDisabled()
                    .accessibilityLabel("写一句话").accessibilityIdentifier("sentence")
                    .focused($isTyping).onSubmit { desk.add() }
                    .frame(height: 60)
                HStack(alignment: .top, spacing: 20) {
                    switch desk.answer {
                    case .hint(let text): Text(text)
                    case .event(let title, let when):
                        Text("\(Text(title).fontWeight(.medium).foregroundStyle(.primary))　\(when)")
                        Spacer(minLength: 0)
                        Text("↩ 添加").fixedSize()
                    }
                }
                .font(.system(size: 13)).monospacedDigit().lineSpacing(3).foregroundStyle(Color.soft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 22)
            .frame(width: width, alignment: .leading)
            .onAppear { isTyping = true }
        }
    }
#endif
