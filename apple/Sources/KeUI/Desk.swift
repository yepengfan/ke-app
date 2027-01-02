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

    /// 点开细节的是哪一块。只有 Mac 用：iPhone 的细节是一页。
    var open: BlockID?
    /// 正拖着、或者还没存好的那件。画面按它新的时间画。
    private(set) var held: (id: EventID, time: EventTime)?
    /// 细节正开着的那件，改完再打开。
    @ObservationIgnored private var following: EventID?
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
        /// 单件日程，删了能撤销，但有的内容补不回来。
        case delete(Event)
        /// 做了就不能撤销，和为什么。
        case forGood(Change, EditScope, Set<CalendarError.Loss>)
    }

    // MARK: 画什么

    var now: Int { model.ruler.minutes(model.now) }
    /// 今天是第几天。不在这一页里时，比第一天小或者比最后一天大。
    var today: Int { DayRuler.dayIndex(now) }

    var items: [DayItem] { shown(model.items, model.ruler) }

    /// 还没添加的那件，先画在日历里。
    var preview: DayItem? {
        guard isAsking, let event = heard.event, let calendar = model.newEventCalendar else { return nil }
        let item = model.ruler.item(Event(id: .preview, fields: event.fields(calendar: calendar.id, zone: model.zone)))
        return item.days.overlaps(model.page.days) ? item : nil
    }

    var next: NextUp { NextUp(shown(model.ahead, model.homeRuler), now: model.homeRuler.minutes(model.now)) }

    var headline: Headline {
        let (ruler, now) = (model.homeRuler, model.homeRuler.minutes(model.now))
        switch model.page {
        case .day(let day):
            return Headline(
                week: Week(containing: day), isEmpty: model.items.isEmpty, next: next, ruler: ruler, now: now)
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

    private var isMonth: Bool { model.page.kind == .month }
    private func day(_ event: Event) -> CalendarDay {
        CalendarDay(event.fields.time.interval(in: model.zone).start, in: model.zone)
    }

    /// 周和月来回切。
    func flip() { Task { await model.flip(to: isMonth ? .week : .month) } }

    /// 去看某一件，不在这一页就先翻过去。月视图里顺便选中那天。
    func go(to item: DayItem) {
        let day = day(item.event)
        Task {
            if isMonth {
                await model.go(to: day)
            } else if !model.page.shows(day) {
                await model.show(Page(.week, containing: day))
            }
            reveal(item.id, isOpening: true)
        }
    }

    /// 不用鼠标：按时间一件一件点开，从选中的那天开始。
    func openNext(_ step: Int) {
        guard question == nil else { return }
        let all = items.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        let start = model.ruler.monday.days(to: model.chosen) * DayRuler.day
        let at =
            open.flatMap { open in all.firstIndex { $0.id == open.event }.map { $0 + step } }
            ?? (step > 0 ? all.firstIndex { $0.start >= start } : all.lastIndex { $0.start < start + DayRuler.day })
        if let at, all.indices.contains(at) { go(to: all[at]) }
    }

    func reveal(_ id: EventID, isOpening: Bool = false) {
        target = Target(id: id, isOpening: isOpening, turn: (target?.turn ?? 0) + 1)
    }

    // MARK: 一句话新建

    /// 小窗指着哪里：加号，或者月历里选中的那一格。iPhone 上总是一页，不分。
    enum AskPlace { case plus, day }
    var asking: AskPlace? {
        didSet {
            guard asking != oldValue else { return }
            sentence = ""
            if asking != nil { open = nil }
        }
    }
    var isAsking: Bool {
        get { asking != nil }
        set { asking = newValue ? .plus : nil }
    }
    /// 不是点加号打开的。
    func ask() { asking = isMonth ? .day : .plus }

    var sentence = ""
    /// 月视图里选中了别的日子：没说哪天，就是它。
    var base: CalendarDay? { isMonth && model.chosen != model.today ? model.chosen : nil }
    var heard: Heard { Sentence.hear(sentence, now: model.now, zone: model.zone, picked: base) }

    /// 对这句话的回答，画面上照着写。
    enum Answer: Equatable {
        case hint(String)
        case event(title: String, when: String)
    }

    var answer: Answer {
        guard model.newEventCalendar != nil else { return .hint(String(localized: "没有可以写的日历，不能新建。请先在系统“日历”里加一个。")) }
        switch heard {
        case .nothing: return .hint(Wording.emptySentence(on: base))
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
            // 去到新加的那天，看得见它。
            if isMonth { await model.go(to: day(new)) }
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
    func nudge(_ item: DayItem, days: Int = 0, minutes: Int = 0) {
        let start = item.start(movedBy: days, minutes: minutes, within: isMonth ? nil : 0...6)
        // 到头了，动不了，细节也不用关。
        guard start != item.start else { return }
        // 细节开着的话，跟着它到新的那天。
        following = open?.event == item.id ? item.id : nil
        open = nil
        drop(item, at: start)
    }

    /// 键盘改日期：改的是正开着细节的那件。
    func nudgeOpen(days: Int) {
        guard isMonth, question == nil, let item = item(open?.event), canMove(item) else { return }
        nudge(item, days: days)
    }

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
        if change.event.isRecurring {
            question = .scope(change)
        } else if case .delete(let event) = change, event.attendees.isEmpty {
            question = .delete(event)
        } else {
            proceed(change, .thisOnly)
        }
    }

    func proceed(_ change: Change, _ scope: EditScope) {
        question = nil
        Task { await commit(change, scope) }
    }

    /// 用户知道不能撤销，还是要做。
    func proceedForGood(_ change: Change, _ scope: EditScope) {
        question = nil
        Task { await commit(change, scope, withoutUndo: true) }
    }

    func cancelQuestion() {
        question = nil
        following = nil
        letGo()
    }

    private func commit(_ change: Change, _ scope: EditScope, withoutUndo: Bool = false) async {
        let outcome =
            switch change {
            case .update(let event, let fields):
                await model.update(event, to: fields, scope: scope, withoutUndo: withoutUndo)
            case .delete(let event): await model.delete(event, scope: scope, withoutUndo: withoutUndo)
            }
        switch outcome {
        case .needsConsent(let losses): question = .forGood(change, scope, losses)
        case .failed:
            following = nil
            letGo()
        case .done(let new):
            letGo()
            editing = nil
            let next: Toast.Next? = withoutUndo ? nil : .undo
            if case .update(let old, _) = change {
                await saved(
                    new, say: Wording.updated(from: old, to: new, in: model), next: next, isOpening: following == old.id)
            } else {
                tell(withoutUndo ? Wording.deletedForGood(new) : Wording.deleted(new), next: next)
            }
        }
    }

    /// 改好的那件要看得见：换到它那一页，滚过去。
    private func saved(_ event: Event, say: String, next: Toast.Next? = .undo, isOpening: Bool = false) async {
        following = nil
        if !model.ruler.item(event).days.overlaps(model.page.days) {
            let day = day(event)
            await model.show(Page(model.page.kind, containing: day), picking: isMonth ? day : nil)
        }
        pinned = event.id
        tell(say, next: next)
        reveal(event.id, isOpening: isOpening)
    }

    // MARK: 撤销

    /// 正在问能不能改的时候，不能从菜单撤销：答应的那一刻，日历已经不是问的时候的样子了。
    public func undo() async {
        guard question == nil else { return }
        await model.undo()
        if case .undone = model.notice { said(String(localized: "已撤销"), next: model.history.redo == nil ? nil : .redo) }
    }

    public func redo() async {
        guard question == nil else { return }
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
