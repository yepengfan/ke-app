import KeCore
import SwiftUI

/// 改名字、起止、重复和日历。只改时间不用进来：拖一下，或者用细节里的“改到”。
struct EventEditor: View {
    let desk: Desk
    private let event: Event
    @State private var draft: EventDraft
    @Environment(\.dismiss) private var dismiss

    init(desk: Desk, editing: Desk.Editing) {
        (self.desk, event) = (desk, editing.event)
        var draft = EventDraft(event, zone: desk.model.zone)
        if let start = editing.start { draft.setStart(start) }
        _draft = State(initialValue: draft)
    }

    private var model: CalendarModel { desk.model }
    private enum Repeat: Hashable { case never, daily, weekly, custom }

    var body: some View {
        NavigationStack {
            Form {
                TextField("名字", text: $draft.title)
                Section {
                    Toggle("全天", isOn: $draft.isAllDay)
                    DatePicker(
                        "开始", selection: Binding(get: { draft.start }, set: { draft.setStart($0) }), displayedComponents: parts)
                    DatePicker("结束", selection: $draft.end, displayedComponents: parts)
                }
                .environment(\.timeZone, model.zone)
                Section {
                    Picker("重复", selection: repeats) {
                        Text("不重复").tag(Repeat.never)
                        Text("每天").tag(Repeat.daily)
                        Text("每周").tag(Repeat.weekly)
                        if repeats.wrappedValue == .custom { Text("其他").tag(Repeat.custom) }
                    }
                    if !event.isRecurring {
                        Picker("日历", selection: $draft.calendar) {
                            ForEach(model.writableCalendars) { Text($0.title).tag($0.id) }
                        }
                    }
                }
                Section { Button("删除日程", role: .destructive) { desk.propose(.delete(event)) } }
            }
            .formStyle(.grouped)
            .navigationTitle("编辑日程")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { desk.propose(.update(event, draft.fields)) }.disabled(!draft.canSave)
                }
            }
        }
        #if os(macOS)
            .frame(width: 420, height: 440)
        #endif
        .modifier(Questions(desk: desk, isActive: true))
    }

    private var parts: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    private var repeats: Binding<Repeat> {
        Binding {
            switch draft.recurrence {
            case nil: .never
            case Recurrence(.daily): .daily
            case Recurrence(.weekly): .weekly
            default: .custom
            }
        } set: { choice in
            switch choice {
            case .never: draft.recurrence = nil
            case .daily: draft.recurrence = Recurrence(.daily)
            case .weekly: draft.recurrence = Recurrence(.weekly)
            case .custom: draft.recurrence = event.fields.recurrence
            }
        }
    }
}
