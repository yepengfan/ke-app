import KeCore
import SwiftUI

/// 阶段 0 的唯一一页：证明读写打通。只用系统控件，之后会整页换掉。
public struct WeekScreen: View {
    @Bindable private var model: WeekModel
    private let isSample: Bool
    @State private var editing: Editing?
    @Environment(\.scenePhase) private var phase

    /// isSample：内存里的虚构数据，要让人一眼看出来不是自己的日历。
    public init(model: WeekModel, isSample: Bool = false) {
        self.model = model
        self.isSample = isSample
    }

    struct Editing: Identifiable {
        let id = UUID()
        let event: Event?
        let draft: EventDraft
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(model.access == .full ? Wording.week(model.week, in: model.zone) : String(localized: "刻"))
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { if model.access == .full { toolbar } }
                .safeAreaBar(edge: .bottom) { status }
        }
        .sheet(item: $editing) { EventEditor(model: model, event: $0.event, draft: $0.draft) }
        .alert(failureTitle, isPresented: hasFailure) {
        } message: {
            Text(failureReason)
        }
        .task { await model.run() }
        .onChange(of: phase) { if phase == .active { Task { await model.load() } } }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            NSTimeZone.resetSystemTimeZone()
            Task { await model.zoneChanged(to: .current) }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.access {
        case nil: ProgressView()
        case .full: list
        case .notDetermined?, .denied?, .restricted?, .writeOnly?: AccessPage(model: model)
        }
    }

    private var list: some View {
        List {
            ForEach(model.week.days, id: \.self) { day in
                Section {
                    let events = model.events(on: day)
                    if events.isEmpty { Text("没有日程").foregroundStyle(.secondary) }
                    ForEach(events) { event in
                        EventRow(model: model, event: event, day: day) {
                            editing = Editing(event: event, draft: EventDraft(event, zone: model.zone))
                        }
                    }
                } header: {
                    HStack {
                        Text(Wording.day(day, in: model.zone))
                        if day == model.today { Text("今天").bold() }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .accessibilityIdentifier("week")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("上一周", systemImage: "chevron.left") { Task { await model.show(model.week.adding(weeks: -1)) } }
            Button("下一周", systemImage: "chevron.right") { Task { await model.show(model.week.adding(weeks: 1)) } }
        }
        // iPhone 上放在底下，不然标题里的日期会被挤成省略号。
        ToolbarItemGroup(placement: Self.undoPlacement) {
            Button("撤销", systemImage: "arrow.uturn.backward") { Task { await model.undo() } }
                .disabled(model.history.undo == nil)
            Button("重做", systemImage: "arrow.uturn.forward") { Task { await model.redo() } }
                .disabled(model.history.redo == nil)
        }
        #if os(iOS)
            ToolbarSpacer(.flexible, placement: .bottomBar)
        #endif
        ToolbarItem(placement: .primaryAction) {
            Button("新建日程", systemImage: "plus") {
                if let draft = model.draft() { editing = Editing(event: nil, draft: draft) }
            }
            .disabled(model.draft() == nil)
        }
    }

    private static var undoPlacement: ToolbarItemPlacement {
        #if os(iOS)
            .bottomBar
        #else
            .primaryAction
        #endif
    }

    @ViewBuilder private var status: some View {
        let done = model.notice.flatMap(Wording.done)
        if done != nil || isSample || (model.access == .full && model.isLoaded && model.writableCalendars.isEmpty) {
            VStack(spacing: 4) {
                if let done { Text(done).accessibilityIdentifier("notice") }
                if model.access == .full, model.isLoaded, model.writableCalendars.isEmpty {
                    Text("没有可以写的日历，所以不能新建。")
                }
                if isSample { Text("虚构的示例数据，不是你的日历").foregroundStyle(.secondary) }
            }
            .font(.footnote)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 出错

    private var failure: (action: WeekModel.Action, error: CalendarError)? {
        if case .failed(let action, let error) = model.notice { (action, error) } else { nil }
    }
    private var failureTitle: String { failure.map { Wording.title(of: $0.action) } ?? "" }
    private var failureReason: String { failure.map { Wording.reason($0.error) } ?? "" }
    private var hasFailure: Binding<Bool> {
        // 编辑页开着时由编辑页来说，不然两边抢着弹。
        Binding(get: { failure != nil && editing == nil }, set: { if !$0 { model.notice = nil } })
    }
}

private struct EventRow: View {
    let model: WeekModel
    let event: Event
    let day: CalendarDay
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.fields.title.isEmpty ? String(localized: "没有名字") : event.fields.title)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if event.isRecurring { Image(systemName: "repeat").foregroundStyle(.secondary).accessibilityLabel("重复") }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var detail: String {
        [Wording.time(event, on: day, in: model.zone), event.fields.place?.name, model.calendar(event.fields.calendar)?.title]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var color: Color {
        guard let color = model.calendar(event.fields.calendar)?.color, color.count == 3 else { return .secondary }
        return Color(.sRGB, red: color[0], green: color[1], blue: color[2])
    }
}
