import KeCore
import KeLayout
import SwiftUI

/// 正在做的事：看哪件、拖哪件、问什么、刚说了什么。Mac 和 iPhone 共用。
/// 日程本身在 `CalendarModel` 里，这里不存；所有改动都交给它。
@Observable
public final class Desk {
    public let model: CalendarModel
    /// 内存里的虚构数据，要让人看得出来不是自己的日历。
    let isSample: Bool

    public init(model: CalendarModel, isSample: Bool = false) {
        self.model = model
        self.isSample = isSample
    }

    // MARK: 状态

    /// 正拖着、或者还没存好的那件。画面按它新的时间画。
    private(set) var held: (id: EventID, time: EventTime)?
    /// 刚改过的那件。收着的日子也要把它露出来。
    private(set) var pinned: EventID?
    /// 要滚到哪一件，要不要顺便点开。
    private(set) var target: Target?
    private(set) var toast: Toast?
    /// 正在改的那件，开着编辑页。
    var editing: Editing?
    var question: Question?

    struct Editing: Identifiable {
        let event: Event
        /// 在细节里已经选了、还没存的新时间。
        var start: Date?
        var id: EventID { event.id }
    }

    struct Target: Equatable {
        let id: EventID
        let isOpening: Bool
        let turn: Int
    }

    struct Toast: Equatable {
        enum Next: Equatable { case undo, redo }
        let text: String
        var next: Next?
    }

    enum Change {
        case update(Event, EventFields)
        case delete(Event)
        var event: Event {
            switch self {
            case .update(let event, _), .delete(let event): event
            }
        }
    }

    /// 动手之前要先问的。
    enum Question {
        /// 重复日程：只这一次，还是这次及以后。
        case scope(Change)
        /// 有参会人的日程，删了不能撤销。
        case forGood(Event, EditScope)
    }

    // MARK: 画什么

    var now: Int { model.ruler.minutes(model.now) }
    /// 今天是第几天。不在这一周里时，比 0 小或者比 6 大。
    var today: Int { DayRuler.dayIndex(now) }

    var items: [DayItem] { shown(model.items, model.ruler) }

    /// 还没添加的那件，先画在周视图里。
    var preview: DayItem? {
        guard isAsking, let event = heard.event, let calendar = model.newEventCalendar else { return nil }
        let item = model.ruler.item(Event(id: .preview, fields: event.fields(calendar: calendar.id, zone: model.zone)))
        return item.days.overlaps(0...6) ? item : nil
    }

    var next: NextUp { NextUp(shown(model.ahead, model.homeRuler), now: model.homeRuler.minutes(model.now)) }

    var headline: Headline {
        let (ruler, now) = (model.homeRuler, model.homeRuler.minutes(model.now))
        switch model.page {
        case .week(let week): return Headline(week: week, isEmpty: model.items.isEmpty, next: next, ruler: ruler, now: now)
        case .month(let month):
            return Headline(month: month, ahead: FarAhead(shown(model.ahead, ruler), now: now), ruler: ruler, now: now)
        }
    }

    private func shown(_ items: [DayItem], _ ruler: DayRuler) -> [DayItem] {
        guard let held, let index = items.firstIndex(where: { $0.id == held.id }) else { return items }
        var items = items
        let event = items[index].event
        var fields = event.fields
        fields.time = held.time
        items[index] = ruler.item(Event(id: event.id, fields: fields, attendees: event.attendees, isDetached: event.isDetached))
        return items
    }

    func item(_ id: EventID?) -> DayItem? { items.first { $0.id == id } }
    func tone(_ item: DayItem) -> Tone { .of(model.calendar(item.event.fields.calendar)) }

    // MARK: 看哪里

    /// 去看某一件，不在这一周就先换过去。
    func go(to item: DayItem) {
        let week = Week(containing: item.event.fields.time.interval(in: model.zone).start, in: model.zone)
        Task {
            if .week(week) != model.page { await model.show(.week(week)) }
            reveal(item.id, isOpening: true)
        }
    }

    func reveal(_ id: EventID, isOpening: Bool = false) {
        target = Target(id: id, isOpening: isOpening, turn: (target?.turn ?? 0) + 1)
    }

    // MARK: 一句话新建

    var isAsking = false {
        didSet { if isAsking != oldValue { sentence = "" } }
    }
    var sentence = ""
    var heard: Heard { Sentence.hear(sentence, now: model.now, zone: model.zone) }

    /// 对这句话的回答，画面上照着写。
    enum Answer: Equatable {
        case hint(String)
        case event(title: String, when: String)
    }

    var answer: Answer {
        guard model.newEventCalendar != nil else { return .hint(String(localized: "没有可以写的日历，不能新建。请先在系统“日历”里加一个。")) }
        switch heard {
        case .nothing: return .hint(Wording.emptySentence)
        case .unclear(let doubt): return .hint(Wording.doubt(doubt, today: model.today))
        case .event(let event, let isPast, let isTomorrow):
            return .event(title: event.title, when: Wording.heard(event, isPast: isPast, isTomorrow: isTomorrow, in: model))
        }
    }

    func add() {
        guard let event = heard.event, let calendar = model.newEventCalendar else { return }
        isAsking = false
        Task {
            guard let new = await model.create(event.fields(calendar: calendar.id, zone: model.zone)) else { return }
            await saved(new, say: Wording.added(new, in: model))
        }
    }

    // MARK: 拖

    func hold(_ item: DayItem, at start: Int) { held = (item.id, time(of: item, at: start)) }
    func letGo() { held = nil }

    func drop(_ item: DayItem, at start: Int) {
        guard start != item.start else { return letGo() }
        move(item.event, to: time(of: item, at: start))
    }

    /// 不用拖的办法，旁白也用它。
    func nudge(_ item: DayItem, days: Int = 0, minutes: Int = 0) { drop(item, at: item.start(movedBy: days, minutes: minutes)) }

    /// 改到某一刻开始，长度不变。
    func move(_ item: DayItem, to date: Date) { drop(item, at: model.ruler.minutes(date)) }

    private func move(_ event: Event, to time: EventTime) {
        held = (event.id, time)
        var fields = event.fields
        fields.time = time
        propose(.update(event, fields))
    }

    private func time(of item: DayItem, at start: Int) -> EventTime {
        let by = start - item.start
        let days = item.isAllDay ? DayRuler.dayIndex(start) - DayRuler.dayIndex(item.start) : 0
        return item.event.fields.time.moved(days: days, minutes: item.isAllDay ? 0 : by, seenIn: model.zone)
    }

    /// 不能动的日程，说清为什么。能动就返回 true。
    func canMove(_ item: DayItem) -> Bool {
        guard let why = model.whyFixed(item.event) else { return true }
        tell(Wording.fixed(why))
        return false
    }

    // MARK: 改动：该问的先问，再交给核心

    func propose(_ change: Change) {
        if case .update(let event, let fields) = change, event.fields == fields {
            editing = nil
            return letGo()
        }
        if change.event.isRecurring { question = .scope(change) } else { proceed(change, .thisOnly) }
    }

    func proceed(_ change: Change, _ scope: EditScope) {
        if case .delete(let event) = change, !event.attendees.isEmpty {
            question = .forGood(event, scope)
        } else {
            question = nil
            Task { await commit(change, scope) }
        }
    }

    func deleteForGood(_ event: Event, _ scope: EditScope) {
        question = nil
        Task {
            if await model.delete(event, scope: scope, withoutUndo: true) { finish(Wording.deletedForGood(event), next: nil) }
        }
    }

    func cancelQuestion() {
        question = nil
        letGo()
    }

    private func commit(_ change: Change, _ scope: EditScope) async {
        switch change {
        case .update(let event, let fields):
            let new = await model.update(event, to: fields, scope: scope)
            letGo()
            guard let new else { return }
            editing = nil
            await saved(new, say: Wording.updated(from: event, to: new, in: model))
        case .delete(let event):
            if await model.delete(event, scope: scope) { finish(Wording.deleted(event), next: .undo) }
        }
    }

    private func finish(_ text: String, next: Toast.Next?) {
        editing = nil
        tell(text, next: next)
    }

    /// 改好的那件要看得见：换到它那一周，滚过去。
    private func saved(_ event: Event, say: String) async {
        if !model.ruler.item(event).days.overlaps(0...6) {
            await model.show(.week(Week(containing: event.fields.time.interval(in: model.zone).start, in: model.zone)))
        }
        pinned = event.id
        tell(say, next: .undo)
        reveal(event.id)
    }

    // MARK: 撤销

    public func undo() async {
        await model.undo()
        if case .undone = model.notice { said(String(localized: "已撤销"), next: model.history.redo == nil ? nil : .redo) }
    }

    public func redo() async {
        await model.redo()
        if case .redone = model.notice { said(String(localized: "已重做"), next: model.history.undo == nil ? nil : .undo) }
    }

    private func said(_ text: String, next: Toast.Next?) {
        pinned = nil
        tell(text, next: next)
    }

    // MARK: 短提示

    @ObservationIgnored private var fading: Task<Void, Never>?

    func tell(_ text: String, next: Toast.Next? = nil) {
        let toast = Toast(text: text, next: next)
        self.toast = toast
        AccessibilityNotification.Announcement(next == .undo ? String(localized: "\(text)。可以撤销") : text).post()
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(Self.isSlow ? 60 : next == nil ? 3 : 6))
            if !Task.isCancelled, self.toast == toast { withAnimation { self.toast = nil } }
        }
    }

    func hush() { toast = nil }

    /// 开着旁白时留久一点，来得及按“撤销”。
    private static var isSlow: Bool {
        #if os(macOS)
            NSWorkspace.shared.isVoiceOverEnabled
        #else
            UIAccessibility.isVoiceOverRunning
        #endif
    }
}

extension CalendarModel.Notice {
    var isFailure: Bool { if case .failed = self { true } else { false } }
}

extension EventID {
    /// 还没添加的那一件。
    static let preview = EventID(series: "preview")
}
