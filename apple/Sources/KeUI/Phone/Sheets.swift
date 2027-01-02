#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 点一下看细节。改时间不用拖的办法也在这里：系统的日期选择器。
    struct PhoneDetail: View {
        let desk: Desk
        let item: DayItem
        /// 关掉以后再做。选日期时会一路经过别的日子，关掉时才算一次改动，撤销也只要一次。
        @Binding var after: (() -> Void)?
        @Environment(\.dismiss) private var dismiss
        @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24
        @State private var height: CGFloat = 320
        @State private var start: Date?

        private var event: Event { item.event }
        private var model: CalendarModel { desk.model }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(Say.title(item)).font(.song(titleSize, bold: true)).accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                            if model.whyFixed(event) == nil { edit }
                        }
                        Text(Say.when(item, in: model.ruler)).foregroundStyle(Color.soft).monospacedDigit()
                    }
                    Facts(desk: desk, item: item)
                    if model.whyFixed(event) == nil { picker }
                    if model.whyFixed(event) != .calendarReadOnly { delete }
                }
                .foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 30)
                .padding(.bottom, 20)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    height = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.float)
        }

        private var picker: some View {
            let chosen = Binding {
                start ?? model.ruler.date(item.start)
            } set: { date in
                start = date
                after = { withAnimation { desk.move(item, to: date) } }
            }
            return DatePicker(selection: chosen, displayedComponents: item.isAllDay ? .date : [.date, .hourAndMinute]) {
                Text("改到").fixedSize()
            }
            .environment(\.timeZone, model.zone)
            .environment(\.calendar, calendar)
            .tint(.nowRed)
        }

        /// 周一开头，和这一页一样。
        private var calendar: Calendar {
            var calendar = Calendar(identifier: .gregorian)
            (calendar.firstWeekday, calendar.timeZone) = (2, model.zone)
            return calendar
        }

        private var edit: some View {
            Button("编辑") { leave { [start] in desk.edit(event, start: start) } }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.ink).fixedSize()
        }

        private var delete: some View {
            Button("删除") { leave { desk.delete(event) } }.buttonStyle(Wide()).foregroundStyle(Color.nowRed)
        }

        private func leave(_ next: @escaping () -> Void) {
            after = next
            dismiss()
        }

        /// 文字按钮，手指点得准。
        private struct Wide: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View {
                configuration.label.fontWeight(.medium).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(
                    .rect
                )
                .opacity(configuration.isPressed ? 0.5 : 1)
            }
        }
    }

    /// 一句话新建，贴着键盘。
    struct AskSheet: View {
        @Bindable var desk: Desk
        @FocusState private var isWriting: Bool
        @State private var height: CGFloat = 170
        @ScaledMetric(relativeTo: .body) private var line: CGFloat = 66
        @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    answer
                        .frame(maxWidth: .infinity, minHeight: line, alignment: .topLeading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("heard")
                    HStack(spacing: 8) {
                        TextField(
                            "一句话", text: $desk.sentence, prompt: Text(Wording.example(on: desk.base)).foregroundStyle(Color.soft)
                        )
                        .focused($isWriting)
                        .submitLabel(.done)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit(add)
                        .accessibilityIdentifier("sentence")
                        Button("添加", action: add)
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(.nowRed)
                            .disabled(!isUnderstood)
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 6)
                    .frame(minHeight: 50)
                    .background(Color.field, in: .rect(cornerRadius: 25))
                    .padding(.horizontal, -8)
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    height = $0
                }
            }
            .defaultScrollAnchor(.bottom)
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.float)
            .onAppear { isWriting = true }
        }

        private var isUnderstood: Bool { if case .event = desk.answer { true } else { false } }

        @ViewBuilder private var answer: some View {
            switch desk.answer {
            case .hint(let text): Text(text).font(.subheadline).foregroundStyle(Color.soft)
            case .event(let title, let when):
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.song(titleSize, bold: true)).foregroundStyle(Color.ink)
                    Text(when).font(.subheadline).monospacedDigit().foregroundStyle(Color.soft)
                }
            }
        }

        /// 听不懂就不添加，原因留在上面，键盘也不收。
        private func add() {
            switch desk.answer {
            case .hint(let why):
                AccessibilityNotification.Announcement(why).post()
                isWriting = true
            case .event: withAnimation { desk.add() }
            }
        }
    }
#endif
