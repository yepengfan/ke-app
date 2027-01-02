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
    @ObservationIgnored private let memory: Memory

    public init(model: CalendarModel, memory: Memory = Memory(nil), isSample: Bool = false) {
        (self.model, self.memory, self.isSample) = (model, memory, isSample)
        sketch = memory.sketch
        model.isPageHeld = { [weak self] in self.map { $0.sketch != nil || $0.held != nil } ?? false }
    }

    /// Opens on the view used last. A name that was being written comes back, on its day.
    public convenience init(
        store: any CalendarStore, zone: TimeZone, memory: Memory, isSample: Bool = false,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        let model = CalendarModel(store: store, zone: zone, opening: memory.view, on: memory.sketch?.day, clock: clock)
        self.init(model: model, memory: memory, isSample: isSample)
    }

    // MARK: 状态

    /// 点开细节的是哪一块。只有 Mac 用：iPhone 的细节是一页。
    var open: BlockID?
    /// 正拖着、或者还没存好的那件。画面按它新的时间画。
    private(set) var held: (id: EventID, time: EventTime)?
    /// 改完以后，画面怎么办。
    @ObservationIgnored private var after = After.stay
    /// 要滚到哪一件，要不要顺便点开。
    private(set) var target: Target?
    private(set) var toast: Toast?
    /// 正在完整编辑的那件。
    var editing: Editing? { didSet { remember() } }
    /// An edit that was sent off while something is asked about it. It comes back when the answer is no.
    @ObservationIgnored private var parked: (editing: Editing, open: BlockID?)?
    var question: Question?

    /// The new event being written on the calendar. Not an event until it is saved.
    private(set) var sketch: Sketch? { didSet { remember() } }
    /// The mouse is still down, drawing how long it is. The name comes after.
    private(set) var isDrawing = false
    /// A new event on its way into the calendar, drawn where it will be so that it does not blink.
    private(set) var saving: EventFields?
    /// Counts the times the user went somewhere, so that something saved earlier does not pull them back.
    @ObservationIgnored private var visits = 0
    /// Which way the pages were turned last: 1 forward, -1 back, 0 when it was a jump.
    private(set) var turned = 0
    /// Asked for while another one was still being saved.
    @ObservationIgnored private var queued: (span: Range<Int>, page: Page)?
    /// Changes when today should be scrolled back to now.
    private(set) var homing = 0

    struct Editing: Identifiable {
        let event: Event
        var draft: EventDraft
        private let first: EventDraft

        /// - start: a new time already chosen in the details, not saved yet.
        init(event: Event, start: Date? = nil, zone: TimeZone) {
            self.event = event
            first = EventDraft(event, zone: zone)
            draft = first
            if let start { draft.setStart(start) }
        }

        var id: EventID { event.id }
        var isNew: Bool { event.id == .sketch }
        var isChanged: Bool { draft != first }
    }

    /// Written down as it is typed, in the block or in the editor: the system may stop the app at any moment.
    private func remember() {
        var sketch = sketch
        if let editing, editing.isNew { sketch?.title = editing.draft.title }
        memory.sketch = sketch.flatMap { $0.isNamed ? $0 : nil }
    }

    /// Where to look after a change: keep the page as it is, go and see the event, or open its details again.
    enum After { case stay, show, open }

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
    /// Everything on the page: the events, one being added, and what is not an event yet.
    var drawn: [DayItem] { items + [savingItem, preview, sketchItem].compactMap { $0 } }

    /// A page beside this one, seen while it is pulled in. This one has the event being written on it too.
    func drawn(on page: Page) -> [DayItem] {
        page == model.page ? items + [savingItem, sketchItem].compactMap { $0 } : model.items(on: page)
    }
    /// Now, in minutes of the ruler of any page.
    func now(on page: Page) -> Int { DayRuler(week: page.weeks[0], zone: model.zone).minutes(model.now) }

    /// 还没添加的那件，先画在日历里。
    var preview: DayItem? {
        guard isAsking, let event = heard.event, let calendar = model.newEventCalendar else { return nil }
        return shown(.preview, event.fields(calendar: calendar.id, zone: model.zone))
    }
    var sketchItem: DayItem? { sketch.flatMap(fields).flatMap { shown(.sketch, $0) } }
    private var savingItem: DayItem? { saving.flatMap { shown(.saving, $0) } }

    private func shown(_ id: EventID, _ fields: EventFields) -> DayItem? {
        let item = model.ruler.item(Event(id: id, fields: fields))
        return item.days.overlaps(model.page.days) ? item : nil
    }

    var next: NextUp { NextUp(shown(model.ahead, model.homeRuler), now: model.homeRuler.minutes(model.now)) }

    var headline: Headline {
        let (ruler, now) = (model.homeRuler, model.homeRuler.minutes(model.now))
        switch model.page {
        case .day(let day): return Headline(day: day, next: next, ruler: ruler, now: now)
        case .week(let week): return Headline(week: week, isEmpty: model.items.isEmpty, next: next, ruler: ruler, now: now)
        case .month(let month):
            return Headline(month: month, ahead: FarAhead(shown(model.ahead, ruler), now: now), ruler: ruler, now: now)
        }
    }

    var topLine: TopLine {
        let (ruler, now) = (model.homeRuler, model.homeRuler.minutes(model.now))
        return TopLine(model.page, next: next, ruler: ruler, now: now)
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

    /// Everything that was open goes away before the page changes: an unfinished event is saved when it has a name,
    /// an edit as if clicked elsewhere. False when something has to be answered first.
    @discardableResult
    func leave() -> Bool {
        guard question == nil else { return false }
        finish()
        guard question == nil, editing == nil, endSketch() else { return false }
        open = nil
        letGo()
        if toast?.next == nil { hush() }
        return true
    }

    /// A click on a free place: whatever was open is put away, and nothing new comes.
    func close() {
        guard question == nil else { return }
        finish()
        if endSketch() { open = nil }
    }

    /// - view: what the next launch opens with, written down at once.
    @discardableResult
    private func go(in view: Page.Kind? = nil, turning pages: Int = 0, _ there: @escaping (CalendarModel) async -> Void) -> Bool {
        guard leave() else { return false }
        visits += 1
        turned = pages.signum()
        if let view { memory.view = view }
        Task { await there(model) }
        return true
    }

    func step(_ pages: Int) { go(turning: pages) { await $0.step(pages) } }
    func show(_ kind: Page.Kind) { if kind != model.page.kind { go(in: kind) { await $0.flip(to: kind) } } }
    /// Pulled by a finger to another page. It counts from the page that was under the finger: one pull can follow
    /// another before the first is drawn.
    func turn(_ pages: Int, from page: Page, on day: CalendarDay) -> Bool {
        let day = page.turned(pages, from: day)
        return go { await $0.show(page.adding(pages), picking: day == $0.today ? nil : day) }
    }
    func showToday() { if go({ await $0.showToday() }) { homing += 1 } }
    /// A day pointed at in the week or the month.
    func visit(_ day: CalendarDay, in kind: Page.Kind = .day) {
        go(in: kind) { await $0.show(Page(kind, containing: day), picking: day == $0.today ? nil : day) }
    }
    /// The day to talk about, without leaving the view. The page turns when it is not on it.
    func pick(_ day: CalendarDay) { go { await $0.go(to: day) } }

    /// 去看某一件，不在这一页就先翻过去。月视图里顺便选中那天。
    func go(to item: DayItem) {
        let day = day(item.event)
        guard leave() else { return }
        visits += 1
        Task {
            await see(day)
            reveal(item.id, isOpening: true)
        }
    }

    private func see(_ day: CalendarDay) async {
        if isMonth {
            await model.go(to: day)
        } else if !model.page.shows(day) {
            await model.show(Page(model.page.kind, containing: day), picking: day == model.today ? nil : day)
        }
    }

    /// 不用鼠标：按时间一件一件点开，从选中的那天开始。
    func openNext(_ step: Int) {
        guard question == nil else { return }
        func sorted(_ items: [DayItem]) -> [DayItem] { items.sorted { ($0.start, $0.end) < ($1.start, $1.end) } }
        let all = sorted(items)
        let start = model.ruler.monday.days(to: model.chosen) * DayRuler.day
        let at =
            open.flatMap { open in all.firstIndex { $0.id == open.event }.map { $0 + step } }
            ?? (step > 0 ? all.firstIndex { $0.start >= start } : all.lastIndex { $0.start < start + DayRuler.day })
        if let at, all.indices.contains(at) { return go(to: all[at]) }
        // A day is soon over: on to the next one that has something, as far as it has been read.
        guard model.page.kind == .day else { return }
        let there = (1...7).lazy.map { [model] in sorted(model.items(on: model.page.adding($0 * step))) }.first { !$0.isEmpty }
        if let item = step > 0 ? there?.first : there?.last { go(to: item) }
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
            guard asking != nil else { return }
            open = nil
            if !endSketch() { asking = nil }
        }
    }
    var isAsking: Bool {
        get { asking != nil }
        set { asking = newValue ? .plus : nil }
    }
    /// 不是点加号打开的。
    func ask() { asking = isMonth ? .day : .plus }

    var sentence = ""
    /// 看着别的日子：没说哪天，就是它。Mac 的周视图里七天都在眼前，没有在说哪一天。
    var base: CalendarDay? {
        #if os(macOS)
            if model.page.kind == .week { return nil }
        #endif
        return model.chosen == model.today ? nil : model.chosen
    }
    var heard: Heard { Sentence.hear(sentence, now: model.now, zone: model.zone, picked: base) }

    /// 对这句话的回答，画面上照着写。
    enum Answer: Equatable {
        case hint(String)
        case event(title: String, when: String)
    }

    var answer: Answer {
        guard model.newEventCalendar != nil else { return .hint(Wording.nowhere) }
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
        create(event.fields(calendar: calendar.id, zone: model.zone))
    }

    /// - failed: nothing was added, and the reason is being told.
    private func create(_ fields: EventFields, failed: @escaping () async -> Void = {}) {
        saving = fields
        let visit = visits
        Task {
            let new = await model.create(fields)
            saving = nil
            let next = queued
            queued = nil
            guard let new else { return await failed() }
            if editing?.isNew == true { editing = nil }
            // 去到新加的那天，看得见它。
            if visit == visits { await see(day(new)) }
            show(new, say: Wording.added(new, in: model))
            if let next, next.page == model.page { begin(next.span) }
        }
    }

    // MARK: 直接在画面上新建

    /// A new event where the calendar was pointed at. Says why when there is no calendar to put it in.
    /// - span: minutes of the page's ruler, within one day.
    @discardableResult
    func begin(_ span: Range<Int>) -> Bool {
        // One that is still being saved may have to come back. The new one waits for it.
        if endSketch(), saving != nil { queued = (span, model.page) }
        guard sketch == nil, saving == nil else { return false }
        guard model.newEventCalendar != nil else {
            tell(Wording.nowhere)
            return false
        }
        open = nil
        hush()
        sketch = Sketch(span, in: model.ruler)
        return true
    }

    /// Holding the mouse down on a free place and drawing a stretch.
    func draw(_ span: Range<Int>) {
        if isDrawing { sketch = Sketch(span, in: model.ruler) } else if saving == nil { isDrawing = begin(span) }
    }
    func endDrawing() { isDrawing = false }

    func rename(_ name: String) { sketch?.title = name }

    /// Dragged from what it was when it was picked up, never off the page.
    func drag(_ old: Sketch, _ part: Placement.Part, days: Int = 0, minutes: Int) {
        guard sketch != nil else { return }
        let index = model.ruler.monday.days(to: old.day)
        let days = max(model.page.days.lowerBound - index, min(model.page.days.upperBound - index, days))
        let new = old.dragged(part, days: days, minutes: minutes)
        if var sketch, (sketch.day, sketch.span) != (new.day, new.span) {
            sketch = Sketch(title: sketch.title, day: new.day, span: new.span)
            self.sketch = sketch
        }
    }

    /// What it becomes when it is saved. A day of the month shows no hours, so there the name may say when.
    private func fields(_ sketch: Sketch) -> EventFields? {
        guard let calendar = model.newEventCalendar ?? model.calendars.first else { return nil }
        if isMonth, let said = Sentence.hear(named: sketch.title, on: sketch.day, now: model.now, zone: model.zone) {
            return said.fields(calendar: calendar.id, zone: model.zone)
        }
        return sketch.fields(calendar: calendar.id, zone: model.zone)
    }

    /// Done writing: saved when it has a name, gone when it has none. False when it cannot be saved and stays.
    @discardableResult
    func endSketch() -> Bool {
        guard let sketch else { return true }
        guard sketch.isNamed else {
            dropSketch()
            return true
        }
        guard model.newEventCalendar != nil, let fields = fields(sketch) else {
            tell(Wording.nowhere)
            return false
        }
        add(fields, from: sketch)
        return true
    }

    /// Gone at once, so a second tap cannot save it again. It comes back when the calendar does not take it.
    private func add(_ fields: EventFields, from old: Sketch) {
        let edit = editing
        (sketch, isDrawing) = (nil, false)
        #if os(macOS)
            // The popover hangs on the block. The sheet of the iPhone stays until it is done.
            editing = nil
        #endif
        create(fields) { [self] in
            if !model.page.shows(old.day) { await model.show(Page(model.page.kind, containing: old.day)) }
            (sketch, editing) = (old, edit)
        }
    }

    func dropSketch() {
        if editing?.isNew == true { editing = nil }
        (sketch, isDrawing) = (nil, false)
    }

    // MARK: 完整编辑

    func edit(_ event: Event, start: Date? = nil) { editing = Editing(event: event, start: start, zone: model.zone) }

    /// What is being written, or the event whose details are open.
    func editOpen() {
        guard question == nil, editing == nil else { return }
        if let sketch, let fields = fields(sketch) {
            editing = Editing(event: Event(id: .sketch, fields: fields), zone: model.zone)
        } else if let item = item(open?.event), canMove(item) {
            edit(item.event)
        }
    }

    /// Saves what was edited. A new event without a name is nothing; an old one keeps the name it had.
    func finish() {
        guard var editing else { return }
        if editing.isNew {
            // Already on its way.
            guard let sketch else { return }
            return editing.draft.canSave ? add(editing.draft.fields, from: sketch) : dropSketch()
        }
        if !editing.draft.isNamed { editing.draft.title = editing.event.fields.title }
        #if os(macOS)
            // The popover has to go before anything can be asked.
            parked = (editing, open)
            (self.editing, open) = (nil, nil)
        #endif
        propose(.update(editing.event, editing.draft.fields), then: .show)
    }

    /// The event that is being edited was deleted or moved away somewhere else.
    var isEditingLost: Bool { editing.map { !$0.isNew && item($0.id) == nil } ?? false }

    /// Never mind. A new event is still there, as it was.
    func cancelEditing() {
        if editing?.isNew == false { open = nil }
        editing = nil
    }

    /// From the editor or the details.
    func delete(_ event: Event) {
        #if os(macOS)
            if let editing { parked = (editing, open) }
            (editing, open) = (nil, nil)
        #endif
        propose(.delete(event))
    }

    // MARK: 拖

    /// - span: from when to when it would be, in minutes of the page's ruler.
    func hold(_ item: DayItem, at span: Range<Int>) { held = (item.id, time(of: item, at: span)) }
    func letGo() { held = nil }

    func drop(_ item: DayItem, at span: Range<Int>, then after: After = .stay) {
        guard span != item.start..<item.end else { return letGo() }
        let time = time(of: item, at: span)
        held = (item.id, time)
        var fields = item.event.fields
        fields.time = time
        propose(.update(item.event, fields), then: after)
    }

    /// 不用拖的办法，旁白也用它。
    func nudge(_ item: DayItem, _ part: Placement.Part = .whole, days: Int = 0, minutes: Int = 0) {
        let span = item.span(dragging: part, days: days, minutes: minutes, within: nil)
        // 到头了，动不了，细节也不用关。
        guard span != item.start..<item.end else { return }
        #if os(macOS)
            // 去看得见它的地方。细节开着的话，也跟着它。
            let after: After = open?.event == item.id ? .open : .show
            open = nil
        #else
            let after = After.stay
        #endif
        drop(item, at: span, then: after)
    }

    /// 键盘改日期：改的是正开着细节的那件。
    func nudgeOpen(days: Int) {
        guard question == nil, editing == nil, let item = item(open?.event), canMove(item) else { return }
        nudge(item, days: days)
    }

    /// 改到某一刻开始，长度不变。
    func move(_ item: DayItem, to date: Date) {
        let start = model.ruler.minutes(date)
        drop(item, at: start..<start + item.end - item.start)
    }

    private func time(of item: DayItem, at span: Range<Int>) -> EventTime {
        item.event.fields.time.changed(from: item.start..<item.end, to: span, seenIn: model.zone)
    }

    /// 不能动的日程，说清为什么。能动就返回 true。
    func canMove(_ item: DayItem) -> Bool {
        guard let why = model.whyFixed(item.event) else { return true }
        tell(Wording.fixed(why))
        return false
    }

    // MARK: 改动：该问的先问，再交给核心

    func propose(_ change: Change, then after: After = .stay) {
        self.after = after
        if case .update(let event, let fields) = change, event.fields == fields {
            (editing, parked) = (nil, nil)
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
        let visit = visits
        Task { await commit(change, scope, since: visit) }
    }

    /// 用户知道不能撤销，还是要做。
    func proceedForGood(_ change: Change, _ scope: EditScope) {
        question = nil
        let visit = visits
        Task { await commit(change, scope, since: visit, withoutUndo: true) }
    }

    func cancelQuestion() {
        question = nil
        letGo()
        unpark()
    }

    /// It could not be saved, and the user has read why. What was typed comes back, unless the event is not that one any more.
    func closeFailure() {
        guard case .failed(_, let error) = model.notice else { return }
        model.notice = nil
        switch error {
        case .eventNotFound, .changedElsewhere, .noAccess: (editing, parked) = (nil, nil)
        default: unpark()
        }
    }

    /// Back to the edit that was sent off, with everything that was typed.
    private func unpark() {
        guard let parked else { return }
        self.parked = nil
        // Gone in the meantime: there is nothing left to hang it on.
        guard item(parked.editing.id) != nil else { return }
        (open, editing) = (parked.open, parked.editing)
    }

    private func commit(_ change: Change, _ scope: EditScope, since visit: Int, withoutUndo: Bool = false) async {
        let outcome =
            switch change {
            case .update(let event, let fields):
                await model.update(event, to: fields, scope: scope, withoutUndo: withoutUndo)
            case .delete(let event): await model.delete(event, scope: scope, withoutUndo: withoutUndo)
            }
        switch outcome {
        case .needsConsent(let losses): question = .forGood(change, scope, losses)
        case .failed: letGo()
        case .done(let new):
            letGo()
            (editing, parked) = (nil, nil)
            let next: Toast.Next? = withoutUndo ? nil : .undo
            if case .update(let old, _) = change {
                let say = Wording.updated(from: old, to: new, in: model)
                if after != .stay, visit == visits { await see(day(new)) }
                show(new, say: say, next: next, isOpening: after == .open)
            } else {
                tell(withoutUndo ? Wording.deletedForGood(new) : Wording.deleted(new), next: next)
            }
        }
    }

    /// 改好的那件要看得见：滚过去。
    private func show(_ event: Event, say: String, next: Toast.Next? = .undo, isOpening: Bool = false) {
        tell(say, next: next)
        if model.ruler.item(event).days.overlaps(model.page.days) { reveal(event.id, isOpening: isOpening) }
    }

    // MARK: 撤销

    /// 正在问能不能改的时候，不能从菜单撤销：答应的那一刻，日历已经不是问的时候的样子了。
    public func undo() async {
        guard question == nil, sketch == nil, editing == nil else { return }
        await model.undo()
        if case .undone = model.notice { said(String(localized: "已撤销"), next: model.history.redo == nil ? nil : .redo) }
    }

    public func redo() async {
        guard question == nil, sketch == nil, editing == nil else { return }
        await model.redo()
        if case .redone = model.notice { said(String(localized: "已重做"), next: model.history.undo == nil ? nil : .undo) }
    }

    private func said(_ text: String, next: Toast.Next?) {
        #if os(macOS)
            tell(text, next: next)
        #else
            // Said and done: it should not lie over the last events of the day. Shaking offers to redo.
            tell(text)
        #endif
    }

    // MARK: 短提示

    @ObservationIgnored private var fading: Task<Void, Never>?

    func tell(_ text: String, next: Toast.Next? = nil) {
        let toast = Toast(text: text, next: next)
        self.toast = toast
        AccessibilityNotification.Announcement(next == .undo ? String(localized: "\(text)。可以撤销") : text).post()
        fading?.cancel()
        fading = Task {
            // Long enough to read, and to reach the button when there is one.
            let seconds = next == nil ? max(2, 0.15 * Double(text.count)) : 6
            try? await Task.sleep(for: .seconds(Self.isSlow ? 60 : seconds))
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
    /// 一句话里听懂的那件，还没添加。
    static let preview = EventID(series: "preview")
    /// The new event being written on the calendar.
    static let sketch = EventID(series: "sketch")
    /// A new event on its way into the calendar.
    static let saving = EventID(series: "saving")
    /// Drawn on the calendar, but not an event in it.
    var isUnsaved: Bool { self == .preview || self == .sketch || self == .saving }
}
