import KeCore
import KeLayout
import SwiftUI
import Testing

@testable import KeUI

/// Writing a new event straight on the calendar. What was typed is never lost without a word, and never saved twice.
/// No window.
@Suite struct SketchTests {
    private let wednesday = CalendarDay(year: 2026, month: 12, day: 30)
    private let nine = 9 * 60

    private nonisolated final class Hand: @unchecked Sendable { var date = Date(timeIntervalSinceReferenceDate: 0) }
    private let hand = Hand()

    private func store(isLocked: Bool = false) async -> InMemoryCalendarStore {
        hand.date = WallTime(day: wednesday, hour: 10, minute: 20).date(in: .gmt)
        return await .sample(.empty, now: hand.date, zone: .gmt, isLocked: isLocked)
    }

    private func open(_ view: Page.Kind = .day, _ store: InMemoryCalendarStore, memory: Memory = Memory(nil)) async -> Desk {
        memory.view = view
        return await reopen(store, memory)
    }

    private func reopen(_ store: InMemoryCalendarStore, _ memory: Memory) async -> Desk {
        let desk = Desk(store: store, zone: .gmt, memory: memory) { [hand] in hand.date }
        await desk.model.load()
        return desk
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }
    /// Long enough for anything that was going to happen to have happened.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(80)) }

    private func slot(_ desk: Desk, _ minute: Int) -> Int {
        desk.model.ruler.monday.days(to: desk.model.chosen) * DayRuler.day + minute
    }
    private func begin(_ desk: Desk, at minute: Int, _ name: String = "") {
        let start = slot(desk, minute)
        #expect(desk.begin(start..<start + 60))
        desk.rename(name)
    }
    private func all(_ store: InMemoryCalendarStore) async throws -> [EventFields] {
        try await store.events(in: DateInterval(start: hand.date - 400 * 86400, duration: 800 * 86400)).map(\.fields)
    }

    // MARK: saved or gone

    @Test func namedIsSavedOnce_inTheDefaultCalendar_andUndoTakesItBack() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "  写方案 ")
        #expect(desk.endSketch())
        #expect(desk.endSketch())
        desk.finish()
        // It is drawn from the first moment, so the block does not blink.
        #expect(desk.sketch == nil)
        #expect(desk.drawn.map(\.title) == ["写方案"])
        try await wait { desk.toast != nil }
        #expect(desk.drawn.map(\.title) == ["写方案"])
        let saved = try await all(store)
        #expect(saved.map(\.title) == ["写方案"])
        #expect(saved.first?.calendar == "me")
        #expect(saved.first?.time.interval(in: .gmt).duration == 3600)
        #expect(desk.toast?.next == .undo)
        await desk.undo()
        #expect(try await all(store).isEmpty)
        await desk.redo()
        #expect(try await all(store).count == 1)
    }

    @Test(arguments: ["", "  \n"]) func withoutANameItLeavesNothing(_ name: String) async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, name)
        #expect(desk.endSketch())
        try await settle()
        #expect(desk.sketch == nil && desk.toast == nil)
        #expect(try await all(store).isEmpty)
    }

    @Test func droppingLeavesNothing() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        desk.dropSketch()
        try await settle()
        #expect(try await all(store).isEmpty)
        #expect(desk.model.history == EditHistory())
    }

    // MARK: nowhere to put it

    @Test func withoutACalendarToWriteTo_itSaysWhy() async throws {
        let desk = await open(.day, await store(isLocked: true))
        let start = slot(desk, nine)
        #expect(!desk.begin(start..<start + 60))
        #expect(desk.sketch == nil)
        #expect(desk.toast?.text == Wording.nowhere)
        desk.hush()
        desk.draw(start..<start + 60)
        #expect(!desk.isDrawing)
        #expect(desk.toast?.text == Wording.nowhere)
    }

    @Test func theLastCalendarGoesAwayWhileWriting_theNameStaysAndSoDoesThePage() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        for id in ["work", "me", "home", "trip"] { await store.removeCalendar(id) }
        await desk.model.load()
        #expect(!desk.endSketch())
        desk.step(1)
        try await settle()
        #expect(desk.model.chosen == wednesday)
        #expect(desk.sketch?.title == "写方案")
        #expect(desk.sketchItem != nil)
        #expect(desk.toast?.text == Wording.nowhere)
    }

    @Test func theSystemDoesNotTakeIt_itComesBack_onItsDay() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        await store.failNextSave(.saveFailed("磁盘满了。"))
        desk.step(1)
        try await wait { desk.sketch != nil && desk.model.page == .day(wednesday) }
        #expect(desk.model.notice?.isFailure == true)
        #expect(desk.sketch?.title == "写方案")
        #expect(try await all(store).isEmpty)
        desk.closeFailure()
        #expect(desk.endSketch())
        try await wait { desk.toast != nil }
        #expect(try await all(store).count == 1)
    }

    // MARK: one after the other

    @Test func aSecondOneWaitsForTheFirst_andNeitherIsLost() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        // A double click elsewhere: the first one is still on its way.
        let next = slot(desk, nine + 240)
        #expect(!desk.begin(next..<next + 60))
        #expect(desk.saving?.title == "写方案")
        try await wait { desk.sketch != nil }
        #expect(desk.sketch?.span == nine + 240..<nine + 300)
        desk.rename("改稿")
        desk.endSketch()
        try await wait { desk.toast?.text.contains("改稿") == true }
        #expect(Set(try await all(store).map(\.title)) == ["写方案", "改稿"])
    }

    @Test func theSecondOneDoesNotComeOnAnotherPage_norWhenTheFirstFails() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        let next = slot(desk, nine + 240)
        desk.begin(next..<next + 60)
        desk.step(1)
        try await wait { desk.toast != nil && desk.model.page == .day(wednesday.adding(days: 1)) }
        try await settle()
        #expect(desk.sketch == nil)
        begin(desk, at: nine, "改稿")
        await store.failNextSave(.saveFailed("磁盘满了。"))
        let other = slot(desk, nine + 240)
        desk.begin(other..<other + 60)
        try await wait { desk.sketch != nil }
        #expect(desk.sketch?.title == "改稿")
    }

    @Test func aClickElsewherePutsAwayWhatIsOpen_andMakesNothing() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        desk.close()
        try await wait { desk.toast != nil }
        desk.open = desk.items.first.map { BlockID(event: $0.id, day: 2) }
        desk.close()
        #expect(desk.open == nil && desk.sketch == nil)
        #expect(try await all(store).count == 1)
    }

    @Test func theKeysGoOnToTheNextDayThatHasSomething() async throws {
        let store = await store()
        let desk = await open(.day, store)
        for (day, title) in [(0, "今天的"), (3, "周六的")] {
            let start = WallTime(day: wednesday.adding(days: day), hour: 15, minute: 0)
            let time = EventTime.timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt)
            _ = await store.seed(EventFields(title: title, time: time, calendar: "work"))
        }
        await desk.model.load()
        desk.openNext(1)
        try await wait { desk.target.flatMap { desk.item($0.id) }?.title == "今天的" }
        desk.open = desk.target.map { BlockID(event: $0.id, day: 2) }
        desk.openNext(1)
        try await wait { desk.target.flatMap { desk.item($0.id) }?.title == "周六的" }
        #expect(desk.model.page == .day(wednesday.adding(days: 3)))
        desk.open = desk.target.map { BlockID(event: $0.id, day: 5) }
        desk.openNext(1)
        #expect(desk.model.page == .day(wednesday.adding(days: 3)))
        desk.openNext(-1)
        try await wait { desk.target.flatMap { desk.item($0.id) }?.title == "今天的" }
    }

    // MARK: going somewhere else

    @Test func turningThePageSavesIt_andDoesNotPullBack() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        desk.step(1)
        try await wait { desk.toast != nil }
        try await settle()
        #expect(desk.model.page == .day(wednesday.adding(days: 1)))
        let saved = try await all(store)
        #expect(saved.map { CalendarDay($0.time.interval(in: .gmt).start, in: .gmt) } == [wednesday])
    }

    @Test func openingTheSentenceOrTodaySavesItToo() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        desk.ask()
        #expect(desk.isAsking && desk.sketch == nil)
        desk.isAsking = false
        try await wait { desk.toast != nil }
        begin(desk, at: nine + 120, "改稿")
        desk.showToday()
        try await settle()
        #expect(try await all(store).count == 2)
    }

    // MARK: while it is open

    @Test func changesElsewhereDoNotTouchIt() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方")
        let time = WallTime(day: wednesday, hour: 9, minute: 0)
        let other = EventTime.timed(time.date(in: .gmt), time.adding(minutes: 60).date(in: .gmt), .gmt)
        _ = await store.seed(EventFields(title: "别处加的", time: other, calendar: "work"))
        await desk.model.load()
        #expect(desk.items.map(\.title) == ["别处加的"])
        #expect(desk.sketch?.title == "写方")
        desk.rename("写方案")
        desk.endSketch()
        try await wait { desk.toast != nil }
        #expect(Set(try await all(store).map(\.title)) == ["别处加的", "写方案"])
    }

    @Test func midnightDoesNotTurnThePageUnderIt() async throws {
        let store = await store()
        hand.date = WallTime(day: wednesday, hour: 23, minute: 59).date(in: .gmt)
        let desk = await open(.day, store)
        begin(desk, at: nine, "写方案")
        hand.date += 120
        await desk.model.clockChanged()
        #expect(desk.model.page == .day(wednesday))
        #expect(desk.sketchItem != nil)
    }

    @Test func anotherTimeZoneKeepsTheHourItPointsAt() async throws {
        let desk = await open(.day, await store())
        begin(desk, at: nine, "写方案")
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        await desk.model.zoneChanged(to: tokyo)
        #expect(desk.sketchItem.map { Say.clock($0.start) } == "9:00")
        #expect(
            desk.sketchItem?.event.fields.time.interval(in: tokyo).start == desk.sketch?.time(in: tokyo).interval(in: tokyo).start
        )
    }

    @Test func draggingKeepsItOnThePage() async throws {
        let desk = await open(.week, await store())
        begin(desk, at: nine, "写方案")
        let old = try #require(desk.sketch)
        desk.drag(old, .whole, days: 9, minutes: 20)
        #expect(desk.sketch?.day == wednesday.adding(days: 4))
        #expect(desk.sketch?.span == nine + 15..<nine + 75)
        desk.drag(old, .bottom, minutes: 31)
        #expect(desk.sketch?.day == wednesday)
        #expect(desk.sketch?.span == nine..<nine + 90)
        #expect(desk.sketch?.title == "写方案")
    }

    // MARK: the next launch

    @Test func aHalfWrittenNameAndTheLastViewOutliveTheApp() async throws {
        let suite = "ke-sketch-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = await store()
        #expect(Memory(defaults).view == .day)
        let desk = await open(.week, store, memory: Memory(defaults))
        desk.visit(wednesday.adding(days: 2))
        try await wait { desk.model.page.kind == .day }
        begin(desk, at: nine, "写方")
        // Killed here, without a word.
        let again = await reopen(store, Memory(defaults))
        #expect(again.model.page == .day(wednesday.adding(days: 2)))
        #expect(again.sketch == desk.sketch)
        again.endSketch()
        try await wait { again.toast != nil }
        #expect(Memory(defaults).sketch == nil)
        again.show(.month)
        try await wait { again.model.page.kind == .month }
        try await settle()
        let last = await reopen(store, Memory(defaults))
        #expect(last.model.page == .month(Month(containing: wednesday)))
        #expect(last.sketch == nil)
        #expect(try await all(store).count == 1)
    }

    @Test func aRecordThatMakesNoSenseIsTheDay() throws {
        let suite = "ke-sketch-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("year", forKey: "last-view")
        defaults.set(Data("?".utf8), forKey: "unfinished-event")
        #expect(Memory(defaults).view == .day)
        #expect(Memory(defaults).sketch == nil)
    }

    // MARK: in the month the name may say when

    @Test func inTheMonthTheNameMaySayWhen() async throws {
        let store = await store()
        let desk = await open(.month, store)
        desk.pick(wednesday.adding(days: -2))
        try await wait { desk.model.chosen == wednesday.adding(days: -2) }
        begin(desk, at: nine, "看牙")
        #expect(desk.sketchItem.map { Say.range($0) } == "9:00 到 10:00")
        desk.rename("下午 3 点 看牙")
        // That day is over, and it still is that day.
        #expect(desk.sketchItem.map { Say.range($0) } == "15:00 到 16:00")
        #expect(desk.sketchItem?.title == "看牙")
        desk.rename("全天 出门")
        #expect(desk.sketchItem?.isAllDay == true)
        desk.endSketch()
        try await wait { desk.toast != nil }
        let day = wednesday.adding(days: -2)
        #expect(try await all(store).map(\.time) == [.allDay(first: day, last: day)])
        #expect(desk.model.page.kind == .month)
    }

    // MARK: the full editor

    @Test func theEditorAddsItOnce_withEverythingInIt() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "看牙")
        desk.editOpen()
        #expect(desk.editing?.isNew == true)
        desk.editing?.draft.place = "仁和口腔"
        desk.editing?.draft.notes = "带上片子"
        desk.editing?.draft.recurrence = Recurrence(.weekly, interval: 2)
        desk.editing?.draft.calendar = "home"
        desk.editing?.draft.setStart(WallTime(day: wednesday.adding(days: 1), hour: 14, minute: 0).date(in: .gmt))
        desk.finish()
        desk.finish()
        try await wait { desk.toast != nil && desk.editing == nil }
        #expect(desk.sketch == nil)
        // The page follows it to the day it was given.
        #expect(desk.model.page == .day(wednesday.adding(days: 1)))
        #expect(Set(desk.items.map(\.id.series)).count == 1)
        let fields = try #require(desk.items.first?.event.fields)
        #expect((fields.place?.name, fields.notes, fields.calendar) == ("仁和口腔", "带上片子", "home"))
        #expect(fields.recurrence == Recurrence(.weekly, interval: 2))
    }

    @Test func cancellingTheEditorGoesBackToTheBlock() async throws {
        let memory = Memory(nil)
        let desk = await open(.day, await store(), memory: memory)
        begin(desk, at: nine, "看牙")
        desk.editOpen()
        desk.editing?.draft.title = "看牙和拿药"
        // The system may stop the app here, too.
        #expect(memory.sketch?.title == "看牙和拿药")
        desk.cancelEditing()
        #expect(desk.sketch?.title == "看牙")
        #expect(memory.sketch?.title == "看牙")
        #expect(desk.editing == nil)
    }

    @Test func theEditorFails_everythingTypedIsStillThere() async throws {
        let store = await store()
        let desk = await open(.day, store)
        begin(desk, at: nine, "看牙")
        desk.editOpen()
        desk.editing?.draft.notes = "带上片子"
        await store.failNextSave(.saveFailed("磁盘满了。"))
        desk.finish()
        try await wait { desk.model.notice?.isFailure == true && desk.sketch != nil }
        #expect(desk.editing?.draft.notes == "带上片子")
        desk.closeFailure()
        desk.finish()
        try await wait { desk.toast != nil }
        #expect(try await all(store).map(\.notes) == ["带上片子"])
    }
}

/// Changing how long an event is, and the full editor of an event that exists, follow the same rules as moving it.
@Suite struct ReshapeTests {
    private let monday = CalendarDay(year: 2027, month: 1, day: 4)
    private let store = InMemoryCalendarStore(
        calendars: [
            CalendarInfo(id: "work", title: "工作", isDefault: true), CalendarInfo(id: "sub", title: "订阅", isWritable: false),
        ], zone: .gmt)

    private func open(
        _ recurrence: Recurrence? = nil, calendar: String = "work", attendees: [Attendee] = [], view: Page.Kind = .day
    ) async -> Desk {
        let start = WallTime(day: monday, hour: 9, minute: 0)
        let time = EventTime.timed(start.date(in: .gmt), start.adding(minutes: 60).date(in: .gmt), .gmt)
        _ = await store.seed(
            EventFields(
                title: "跑步", time: time, calendar: calendar, place: Place("江湾", latitude: 31.3, longitude: 121.5),
                recurrence: recurrence), attendees: attendees)
        let now = start.date(in: .gmt)
        let memory = Memory(nil)
        memory.view = view
        let desk = Desk(store: store, zone: .gmt, memory: memory, clock: { now })
        await desk.model.load()
        return desk
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(done())
    }

    private func longer(_ desk: Desk) {
        let item = desk.items[0]
        desk.drop(item, at: item.span(dragging: .bottom, minutes: 30, within: nil))
    }

    @Test func longer_andUndo() async throws {
        let desk = await open()
        longer(desk)
        // It is drawn there before it is saved.
        #expect(desk.items[0].end - desk.items[0].start == 90)
        try await wait { desk.toast != nil }
        #expect(desk.items[0].end - desk.items[0].start == 90)
        await desk.undo()
        #expect(desk.items[0].end - desk.items[0].start == 60)
    }

    @Test func aRecurringOneAsksFirst_noMeansNoChange() async throws {
        let desk = await open(Recurrence(.daily, end: .count(3)))
        longer(desk)
        guard case .scope(let change) = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        desk.cancelQuestion()
        #expect(desk.items[0].end - desk.items[0].start == 60)
        #expect(desk.toast == nil)
        desk.proceed(change, .thisAndFuture)
        try await wait { desk.toast != nil }
        #expect(desk.items[0].end - desk.items[0].start == 90)
    }

    @Test func readOnlyAndInvitations_cannotBeChanged_andItSaysWhy() async {
        let locked = await open(calendar: "sub")
        locked.open = BlockID(event: locked.items[0].id, day: 0)
        locked.editOpen()
        locked.nudgeOpen(days: 1)
        #expect(locked.editing == nil)
        #expect(locked.toast?.text == Wording.fixed(.calendarReadOnly))
    }

    @Test func invitationsKeepTheirTime() async {
        let desk = await open(attendees: [
            Attendee(name: "阿哲", isOrganizer: true), Attendee(name: "我", status: .accepted, isMe: true),
        ])
        #expect(!desk.canMove(desk.items[0]))
        #expect(desk.toast?.text == Wording.fixed(.invitation))
    }

    @Test func theEditorComesBackWithWhatWasTyped_whenTheAnswerIsNo() async throws {
        let desk = await open(Recurrence(.daily, end: .count(3)))
        let item = desk.items[0]
        desk.open = BlockID(event: item.id, day: 0)
        desk.editOpen()
        desk.editing?.draft.title = "慢跑"
        desk.finish()
        guard case .scope = desk.question else {
            Issue.record("没有问改哪些")
            return
        }
        desk.cancelQuestion()
        #expect(desk.editing?.draft.title == "慢跑")
        #expect(desk.open?.event == item.id)
        desk.cancelEditing()
        #expect(desk.editing == nil && desk.open == nil)
        #expect(desk.items[0].title == "跑步")
    }

    @Test func anEmptiedNameKeepsTheOldOne_andThePlaceKeepsItsPoint() async throws {
        let desk = await open()
        desk.edit(desk.items[0].event)
        desk.editing?.draft.title = " "
        desk.editing?.draft.notes = "带水"
        desk.finish()
        try await wait { desk.toast != nil }
        let fields = desk.items[0].event.fields
        #expect(fields.title == "跑步")
        #expect(fields.place == Place("江湾", latitude: 31.3, longitude: 121.5))
        #expect(fields.notes == "带水")
    }

    @Test func goneElsewhereWhileEditing_itSaysSo() async throws {
        let desk = await open()
        desk.edit(desk.items[0].event)
        desk.editing?.draft.title = "慢跑"
        let series = desk.items[0].id.series
        try await store.perform { try $0.remove(series: series) }
        desk.finish()
        try await wait { desk.model.notice?.isFailure == true }
        desk.closeFailure()
        #expect(desk.editing == nil)
        try await wait { desk.items.isEmpty }
    }

    @Test func movingWithTheKeysGoesAlongToTheNextPage() async throws {
        let desk = await open(view: .week)
        desk.open = BlockID(event: desk.items[0].id, day: 0)
        desk.nudgeOpen(days: -1)
        try await wait { desk.target != nil }
        #expect(desk.model.page == .week(Week(containing: monday).adding(weeks: -1)))
        #expect(desk.items.first?.days == 6...6)
        #expect(desk.target?.isOpening == true)
    }
}

/// Two fingers on the trackpad. A gesture is either scrolling or turning, from its first points to its end.
@Suite struct SwipeTests {
    private func pages(_ steps: [(CGFloat, CGFloat)]) -> (pages: [Int], taken: [Bool]) {
        var swipe = Swipe()
        let all = steps.enumerated().map { swipe.feed(isBeginning: $0.offset == 0, x: $0.element.0, y: $0.element.1) }
        return (all.map(\.pages).filter { $0 != 0 }, all.map(\.isTaken))
    }

    @Test func acrossTurnsOnePage_howeverFarItGoes() {
        #expect(pages(Array(repeating: (-20, 1), count: 30)).pages == [1])
        #expect(pages(Array(repeating: (20, -2), count: 30)).pages == [-1])
    }
    @Test func scrollingNeverTurns_evenWhenItDriftsSideways() {
        let drift = pages([(0, 8), (-30, 8), (-60, 4), (-60, 0)])
        #expect(drift.pages.isEmpty && !drift.taken.contains(true))
    }
    @Test func aTremorIsNothing_andEveryGestureStartsAnew() {
        #expect(pages([(-4, 0), (-30, 1), (20, 0)]).pages.isEmpty)
        var swipe = Swipe()
        for _ in 0..<5 { _ = swipe.feed(isBeginning: false, x: -20, y: 0) }
        #expect(swipe.isAcross)
        #expect(!swipe.feed(isBeginning: true, x: 0, y: 10).isTaken)
        #expect(!swipe.isAcross)
    }
}
