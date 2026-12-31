import KeCore
import SwiftUI

/// 新建和修改共用的一页。
struct EventEditor: View {
    let model: WeekModel
    let event: Event?
    @State var draft: EventDraft
    @State private var asking: Ask?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    private enum Ask: Hashable { case save, delete }
    private enum Repeat: Hashable { case never, daily, weekly, custom }

    var body: some View {
        NavigationStack {
            Form {
                TextField("名字", text: $draft.title).disabled(!canEdit)
                Section {
                    Toggle("全天", isOn: $draft.isAllDay)
                    DatePicker(
                        "开始", selection: Binding(get: { draft.start }, set: { draft.setStart($0) }), displayedComponents: parts)
                    DatePicker("结束", selection: $draft.end, displayedComponents: parts)
                }
                .disabled(!canEdit)
                .environment(\.timeZone, model.zone)
                Section {
                    Picker("重复", selection: repeats) {
                        Text("不重复").tag(Repeat.never)
                        Text("每天").tag(Repeat.daily)
                        Text("每周").tag(Repeat.weekly)
                        if repeats.wrappedValue == .custom { Text("其他").tag(Repeat.custom) }
                    }
                    if event?.isRecurring != true {
                        Picker("日历", selection: $draft.calendar) {
                            ForEach(calendars) { Text($0.title).tag($0.id) }
                        }
                    }
                }
                .disabled(!canEdit)
                if let event, !event.attendees.isEmpty {
                    Section("参会人") { ForEach(event.attendees, id: \.self) { Text($0.name) } }
                }
                if let why { Section { Text(why).foregroundStyle(.secondary) } }
                if event != nil, canDelete {
                    Section { Button("删除日程", role: .destructive) { ask(.delete) } }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(event == nil ? "新建日程" : "日程")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { ask(.save) }.disabled(!canEdit || !draft.canSave || isWorking)
                }
            }
        }
        #if os(macOS)
            .frame(width: 420, height: 440)
        #endif
        .confirmationDialog(
            asking == .delete ? "这是重复日程，要删哪些？" : "这是重复日程，要改哪些？",
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible,
            presenting: asking
        ) { ask in
            // 改了重复规则，就不可能只改一次。
            if ask == .delete || draft.recurrence == event?.fields.recurrence {
                Button(ask == .delete ? "只删这一次" : "只改这一次", role: ask == .delete ? .destructive : nil) {
                    finish(ask, .thisOnly)
                }
            }
            Button(ask == .delete ? "删这次及以后" : "改这次及以后", role: ask == .delete ? .destructive : nil) {
                finish(ask, .thisAndFuture)
            }
        }
        .alert(failure?.title ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { closeFailure() } })) {
        } message: {
            Text(failure?.reason ?? "")
        }
    }

    private var parts: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }
    private var calendars: [CalendarInfo] {
        canEdit ? model.writableCalendars : model.calendars.filter { $0.id == draft.calendar }
    }

    private var isWritable: Bool { event.flatMap { model.calendar($0.fields.calendar) }?.isWritable ?? true }
    private var canEdit: Bool { isWritable && event?.isInvitation != true }
    private var canDelete: Bool { isWritable && event?.attendees.isEmpty != false }
    private var why: String? {
        if !isWritable { return String(localized: "这个日历只能看，不能改。") }
        if event?.isInvitation == true { return String(localized: "这是别人发来的邀请，由组织者决定。") }
        if !canDelete { return String(localized: "有参会人的日程请在系统“日历”里删除。") }
        return nil
    }

    private var repeats: Binding<Repeat> {
        Binding {
            switch draft.recurrence {
            case nil: .never
            case event?.fields.recurrence where event?.isRecurring == true && !isSimple: .custom
            case let rule?: rule.frequency == .daily ? .daily : rule.frequency == .weekly ? .weekly : .custom
            }
        } set: { choice in
            switch choice {
            case .never: draft.recurrence = nil
            case .daily: draft.recurrence = Recurrence(.daily)
            case .weekly: draft.recurrence = Recurrence(.weekly)
            case .custom: draft.recurrence = event?.fields.recurrence
            }
        }
    }
    private var isSimple: Bool {
        [Recurrence(.daily), Recurrence(.weekly)].contains(event?.fields.recurrence)
    }

    // MARK: 做

    private func ask(_ what: Ask) {
        if event?.isRecurring == true, what == .delete || draft.fields != event?.fields {
            asking = what
        } else {
            finish(what, .thisOnly)
        }
    }

    private func finish(_ what: Ask, _ scope: EditScope) {
        isWorking = true
        Task {
            let isDone =
                switch (what, event) {
                case (.delete, let event?): await model.delete(event, scope: scope)
                case (.save, let event?): await model.update(event, to: draft.fields, scope: scope)
                case (_, nil): await model.create(draft.fields)
                }
            isWorking = false
            if isDone { dismiss() }
        }
    }

    private var failure: (title: String, reason: String)? {
        guard case .failed(let action, let error) = model.notice else { return nil }
        return (Wording.title(of: action), Wording.reason(error))
    }

    private func closeFailure() {
        guard case .failed(_, let error) = model.notice else { return }
        model.notice = nil
        // 手里这份已经对不上了，留着也存不进去。其他情况留在这里，写好的内容不丢。
        switch error {
        case .eventNotFound, .changedElsewhere, .noAccess: dismiss()
        default: break
        }
    }
}
