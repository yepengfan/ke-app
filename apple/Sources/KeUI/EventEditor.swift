import KeCore
import SwiftUI

/// 完整编辑：名字、地点、起止、重复、日历、备注。新日程和已有的都用它，都是系统的控件。
/// iPhone 上是一页，按“完成”才存；Mac 上是指着那一块的小窗，点别处就存好，esc 是不改了。
struct EventEditor: View {
    let desk: Desk
    /// Shown while the page slides away, after `desk.editing` is gone.
    private let editing: Desk.Editing
    @FocusState private var isNaming: Bool

    init(desk: Desk, editing: Desk.Editing) { (self.desk, self.editing) = (desk, desk.editing ?? editing) }

    private var model: CalendarModel { desk.model }
    private var event: Event { editing.event }
    private var isNew: Bool { editing.isNew }
    private var draft: EventDraft { editing.draft }

    // MARK: 一项一项

    private func bind<Value>(_ field: WritableKeyPath<EventDraft, Value>) -> Binding<Value> {
        Binding(get: { draft[keyPath: field] }, set: { desk.editing?.draft[keyPath: field] = $0 })
    }

    private var name: some View {
        TextField("名字", text: bind(\.title), prompt: Text("新日程")).focused($isNaming).accessibilityIdentifier("edit-name")
    }
    private var place: some View { TextField("地点", text: bind(\.place)).accessibilityIdentifier("edit-place") }
    private var notes: some View {
        TextField("备注", text: bind(\.notes), axis: .vertical).accessibilityLabel("备注").accessibilityIdentifier("edit-notes")
    }

    @ViewBuilder private var time: some View {
        let parts: DatePickerComponents = draft.isAllDay ? .date : [.date, .hourAndMinute]
        Toggle("全天", isOn: bind(\.isAllDay))
        DatePicker(
            "开始", selection: Binding(get: { draft.start }, set: { desk.editing?.draft.setStart($0) }), displayedComponents: parts)
        DatePicker("结束", selection: bind(\.end), in: draft.start..., displayedComponents: parts)
    }

    /// 重复日程不能只把其中几次换到别的日历。
    @ViewBuilder private var calendar: some View {
        if !event.isRecurring {
            Picker("日历", selection: bind(\.calendar)) { ForEach(model.writableCalendars) { Text($0.title).tag($0.id) } }
        }
    }

    private nonisolated enum Repeat: Hashable {
        case never, daily, weekly, biweekly, monthly, custom

        static let plain: [(Repeat, Recurrence?)] = [
            (.never, nil), (.daily, Recurrence(.daily)), (.weekly, Recurrence(.weekly)),
            (.biweekly, Recurrence(.weekly, interval: 2)), (.monthly, Recurrence(.monthly)),
        ]
    }

    private var repeats: some View {
        let chosen = Binding {
            Repeat.plain.first { $0.1 == draft.recurrence }?.0 ?? .custom
        } set: { choice in
            desk.editing?.draft.recurrence =
                choice == .custom ? event.fields.recurrence : Repeat.plain.first { $0.0 == choice }?.1
        }
        return Picker("重复", selection: chosen) {
            Text("不重复").tag(Repeat.never)
            Text("每天").tag(Repeat.daily)
            Text("每周").tag(Repeat.weekly)
            Text("每 2 周").tag(Repeat.biweekly)
            Text("每月").tag(Repeat.monthly)
            if chosen.wrappedValue == .custom { Text("其他").tag(Repeat.custom) }
        }
    }

    private var week: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.firstWeekday, calendar.timeZone) = (2, model.zone)
        return calendar
    }

    // MARK: 整页

    #if os(iOS)
        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        name
                        place
                    }
                    Section { time }.environment(\.timeZone, model.zone).environment(\.calendar, week)
                    Section {
                        calendar
                        repeats
                    }
                    Section { notes.lineLimit(3...) }
                    if !isNew { Section { Button("删除日程", role: .destructive) { desk.delete(event) } } }
                }
                .scrollContentBackground(.hidden)
                .background(Color.paper)
                .navigationTitle(isNew ? "新日程" : "编辑日程")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { desk.cancelEditing() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isNew ? "添加" : "完成") { withAnimation { desk.finish() } }.disabled(!draft.canSave)
                    }
                }
            }
            .tint(.nowRed)
            // A swipe down must not throw away what was typed.
            .interactiveDismissDisabled(editing.isChanged)
            .modifier(Questions(desk: desk, isActive: true))
        }
    #else
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Form {
                    name
                    place.padding(.bottom, 8)
                    Group { time }.environment(\.timeZone, model.zone).environment(\.calendar, week)
                    Group {
                        calendar
                        repeats
                    }
                    .padding(.top, 0)
                    notes.lineLimit(2...4).padding(.top, 8)
                }
                .formStyle(.columns)
                HStack {
                    if !isNew { Button("删除", role: .destructive) { desk.delete(event) } }
                    Spacer()
                    Button("取消", role: .cancel) { desk.cancelEditing() }.keyboardShortcut(.cancelAction)
                    Button(isNew ? "添加" : "完成") { desk.finish() }.keyboardShortcut(.defaultAction).disabled(!draft.canSave)
                }
                .padding(.top, 16)
            }
            .padding(18)
            .frame(width: 330)
            .foregroundStyle(Color.ink)
            .onAppear { isNaming = true }
            // The popover would take esc for a click elsewhere, and that saves.
            .onExitCommand { desk.cancelEditing() }
        }
    #endif
}
