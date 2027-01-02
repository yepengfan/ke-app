import Foundation
import KeCore
import KeLayout
import SwiftUI

extension Page.Kind {
    /// 切换用的一个字，和旁白念的。
    var name: LocalizedStringKey {
        switch self {
        case .day: "日"
        case .week: "周"
        case .month: "月"
        }
    }
    var spoken: LocalizedStringKey {
        switch self {
        case .day: "看一天"
        case .week: "看一周"
        case .month: "看整月"
        }
    }
}

/// 所有要拼起来的话。每一句都说清楚发生了什么、日程现在怎样、接下来能做什么。
enum Wording {
    // MARK: 做完了

    /// 短提示里的名字，太长就截短。iPhone 上旁边还有“撤销”，地方小，不加引号。
    private static func brief(_ event: Event) -> String {
        let title = event.fields.title.isEmpty ? String(localized: "没有名字") : event.fields.title
        #if os(macOS)
            return "“\(title.count > 12 ? title.prefix(11) + "…" : title)”"
        #else
            return title.count > 9 ? title.prefix(8) + "…" : title
        #endif
    }

    static func updated(from old: Event, to new: Event, in model: CalendarModel) -> String {
        var rest = new.fields
        rest.time = old.fields.time
        guard rest == old.fields else { return String(localized: "已修改\(brief(new))") }
        let (was, now) = (model.ruler.item(old), model.ruler.item(new))
        let day = when(new, in: model)
        let clock = Say.clock(now.start)
        let isSameDay = was.days.lowerBound == now.days.lowerBound
        let isSameClock = was.isAllDay == now.isAllDay && Say.clock(was.start) == clock
        if now.isAllDay, !was.isAllDay, isSameDay { return String(localized: "\(brief(new))改成全天") }
        // 数字开头的日期，前面空一格，和几点一样。
        let to = day.first?.isNumber == true ? " \(day)" : day
        if now.isAllDay { return String(localized: "\(brief(new))改到\(to)") }
        if isSameDay { return String(localized: "\(brief(new))改到 \(clock)") }
        return isSameClock
            ? String(localized: "\(brief(new))改到\(to)") : String(localized: "\(brief(new))改到\(to) \(clock)")
    }

    static func added(_ event: Event, in model: CalendarModel) -> String {
        let item = model.ruler.item(event)
        let day = when(event, in: model)
        return item.isAllDay
            ? String(localized: "已添加\(brief(event))，\(day)")
            : String(localized: "已添加\(brief(event))，\(day) \(Say.clock(item.start))")
    }

    static func deleted(_ event: Event) -> String { String(localized: "已删除\(brief(event))") }
    static func deletedForGood(_ event: Event) -> String { String(localized: "已删除\(brief(event))，不能撤销") }

    /// 这周的说周几，别的周说“下周五”或日期。
    private static func when(_ event: Event, in model: CalendarModel) -> String {
        let day = CalendarDay(event.fields.time.interval(in: model.zone).start, in: model.zone)
        return Week(containing: day) == model.thisWeek ? Say.weekday(day) : Say.near(day, today: model.today)
    }

    /// 撤销菜单里的名字。
    static func name(_ label: EditLabel) -> String {
        let title = label.title.isEmpty ? String(localized: "没有名字") : label.title
        return switch label.kind {
        case .create: String(localized: "添加“\(title)”")
        case .move: String(localized: "移动“\(title)”")
        case .edit: String(localized: "修改“\(title)”")
        case .delete: String(localized: "删除“\(title)”")
        }
    }

    static func undo(_ label: EditLabel?) -> String {
        label.map { String(localized: "撤销\(name($0))") } ?? String(localized: "撤销")
    }
    static func redo(_ label: EditLabel?) -> String {
        label.map { String(localized: "重做\(name($0))") } ?? String(localized: "重做")
    }

    // MARK: 动手之前

    /// 做了就不能撤销的事，动手之前说清楚。
    /// 系统会不会通知参会人，EventKit 的文档没写；iCloud 的手册说会。所以说“可能”。
    static func forGood(_ event: Event, _ losses: Set<CalendarError.Loss>) -> String {
        var lines: [String] = []
        let hasGuests = losses.contains(.attendees)
        if hasGuests {
            lines.append(
                event.isInvitation
                    ? String(localized: "这是别人发来的邀请，删掉后找不回来。")
                    : event.attendees.isEmpty && event.isRecurring
                        ? String(localized: "这组重复日程后面有几次加了参会人，删掉后找不回来。")
                        : String(localized: "这件日程有参会人，删掉后找不回来。"))
        }
        if losses.contains(.laterPart) { lines.append(String(localized: "后面以前拆开过，也会一起删。")) }
        if losses.contains(.leftover) { lines.append(String(localized: "其中单独改过的一次会留下来，要再单独删。")) }
        // 上面说的已经够用户决定了，不再加恢复不了的原因。
        if lines.isEmpty {
            lines.append(
                losses.contains(.uneven)
                    ? String(localized: "这组重复日程有几次单独改过、删过，或者以前拆开过，没法保证恢复原样。")
                    : String(localized: "这种重复规则，删掉后“刻”没法原样写回去。"))
        }
        lines.append(String(localized: "这次改动不能撤销，之前的改动也不能再撤销。"))
        if hasGuests {
            lines.append(
                event.isInvitation
                    ? String(localized: "组织者可能会收到你不参加的通知。") : String(localized: "参会人可能会收到取消的通知。"))
        }
        return lines.joined()
    }

    /// 删除前说清楚：系统不让 app 读写的内容，撤销时补不回来，也没法知道这件有没有。
    static var notAll: String { String(localized: "删除后可以撤销，但附件、路程时间和会议信息可能补不回来。") }

    /// 只能看的日程，一句话说原因。
    static func fixed(_ error: CalendarError) -> String {
        error == .invitation ? String(localized: "这是别人发来的邀请，由组织者决定。") : String(localized: "这个日历只能看，不能改。")
    }

    /// 没有一个日历能写。
    static var nowhere: String { String(localized: "没有可以写的日历，不能新建。请先在系统“日历”里加一个。") }

    // MARK: 没做成

    static func title(of action: CalendarModel.Action, _ error: CalendarError) -> String {
        switch action {
        case .load: String(localized: "读不到日程")
        case .access: String(localized: "没能请求日历权限")
        case .create: String(localized: "没能添加")
        case .update: String(localized: "没能保存改动")
        case .delete: String(localized: "没能删除")
        // 不是出错，是这一步本来就恢复不了。
        case .undo where error == .cannotRestore: String(localized: "这一步撤销不了")
        case .redo where error == .cannotRestore: String(localized: "这一步重做不了")
        case .undo(let label): String(localized: "没能撤销\(name(label))")
        case .redo(let label): String(localized: "没能重做\(name(label))")
        }
    }

    static func reason(_ error: CalendarError, of action: CalendarModel.Action, today: CalendarDay) -> String {
        switch error {
        case .noAccess(let access): reason(access)
        case .calendarNotFound: String(localized: "这个日历已经不在了。日程没有改动。")
        case .calendarReadOnly: String(localized: "这个日历只能看，不能改。日程没有改动。")
        case .eventNotFound: String(localized: "这件日程已经在别处删掉了。画面已经刷新。")
        case .changedElsewhere: String(localized: "这件日程刚在别处改过，已经刷新成最新的样子，没有覆盖它。")
        case .invitation: String(localized: "这是别人发来的邀请，由组织者决定。日程没有改动。")
        case .hasAttendees: String(localized: "这件日程或后面几次有参会人，改完后参会人恢复不了，所以没有动。可以选“只改这一次”，或者在系统“日历”里操作。")
        case .recurringCalendarChange: String(localized: "重复日程不能只把其中几次换到别的日历。日程没有改动。")
        case .hasOwnChanges(let next?):
            String(localized: "从这一次往后有单独改过的，一起改会让它变成两件，所以日程没有改动。可以选“只改这一次”，或者从 \(Say.date(next, today: today))那次开始改。")
        case .hasOwnChanges(nil):
            String(localized: "从这一次往后有单独改过的，一起改会让它变成两件，所以日程没有改动。可以选“只改这一次”，或者从它后面的一次开始改。")
        case .ambiguousRecurrence: String(localized: "系统没法把这组重复日程改成这样。可以选“只改这一次”，或者从后面的一次开始改。日程没有改动。")
        case .invalidTime: String(localized: "结束时间早于开始时间。日程没有改动。")
        case .cannotUndo: String(localized: "这次改动不能撤销，所以没有动。日程没有改动。")
        case .cannotRestore:
            if case .redo = action {
                String(localized: "这组重复日程后来单独改过，没法再整组改回去。日程保持现在的样子，后面的改动也不能再重做。")
            } else {
                String(localized: "这组重复日程后来单独改过，没法再整组恢复原样。日程保持现在的样子，更早的改动也不能再撤销。")
            }
        case .savedDifferently: String(localized: "系统日历存下来的和要的不一样。请看一眼这件日程现在的样子，不对可以再改。")
        case .saveFailed(let reason): String(localized: "系统日历没有保存：\(reason)日程没有改动。")
        }
    }

    private static func reason(_ access: CalendarAccess) -> String {
        switch access {
        case .writeOnly: String(localized: "现在只能添加日程，看不到也撤销不了。请到系统设置里改成“完全访问”。")
        case .restricted: String(localized: "这台设备限制了日历权限，可能是屏幕使用时间或公司管理的设置。")
        case .notDetermined, .denied, .full: String(localized: "“刻”没有日历权限。请到系统设置里打开。日程没有改动。")
        }
    }

    // MARK: 一句话新建

    /// - day: 没写日期时算哪天。nil 是最近的那个钟点。
    static func emptySentence(on day: CalendarDay?) -> String {
        if let day {
            let date = "\(Say.monthDay(day)) \(Say.weekday(day))"
            return String(localized: "写上几点和要做什么，不写日期就是 \(date)")
        }
        #if os(macOS)
            return String(localized: "写上时间和要做什么")
        #else
            return String(localized: "写上时间和要做什么，一句话就行。")
        #endif
    }

    /// 输入框里的例子。
    static func example(on day: CalendarDay?) -> String {
        day == nil ? String(localized: "明天下午 3 点 看牙") : String(localized: "下午 3 点 看牙")
    }

    static func heard(_ event: SpokenEvent, isPast: Bool, isTomorrow: Bool, in model: CalendarModel) -> String {
        let item = model.homeRuler.item(Event(id: .preview, fields: event.fields(calendar: "", zone: model.zone)))
        let day = model.homeRuler.day(item.days.lowerBound)
        let date = "\(Say.date(day, today: model.today)) \(Say.weekday(day))"
        let when = [
            Say.relative(day, today: model.today), item.isAllDay ? String(localized: "\(date)，全天") : "\(date)，\(Say.range(item))",
            event.place.isEmpty ? nil : event.place,
        ].compactMap { $0 }.joined(separator: "，")
        return isPast
            ? String(localized: "\(when)。这个时间已经过去") : isTomorrow ? String(localized: "\(when)。今天已过，按明天算") : when
    }

    static func doubt(_ doubt: Doubt, today: CalendarDay) -> String {
        switch doubt {
        case .repeating: String(localized: "还不会记重复的日程。先写其中一次，加好后点开它，在“编辑”里设重复。")
        case .missingWeekday(let week): String(localized: "听懂了\(week)，还缺是周几。")
        case .noSuchDate(let month, let day): String(localized: "没有 \(String(month)) 月 \(String(day)) 日这一天。")
        case .twoDates: String(localized: "写了两个不同的日期，留一个就好。")
        case .unclearLength: String(localized: "没听懂要多久。")
        case .noSuchClock(let hour, let minute): String(localized: "没有 \(String(hour)):\(String(format: "%02d", minute)) 这个时间。")
        case .manyClocks: String(localized: "听到不止一个时间。写成“3 点到 4 点”，或者只留一个。")
        case .allDayWithClock: String(localized: "又是全天，又有几点，留一个就好。")
        case .allDayWithoutDay: String(localized: "全天的事，还缺是哪一天。")
        case .missingTitle(let day, let start?):
            String(localized: "听懂了\(Say.near(day, today: today)) \(Say.clock(start))，还缺要做什么。")
        case .missingTitle(let day, nil): String(localized: "听懂了\(Say.near(day, today: today))，还缺要做什么。")
        case .missingClock(let day): String(localized: "听懂了\(Say.near(day, today: today))，还缺几点。整天的事就写“全天”。")
        case .missingTime: String(localized: "没听到时间。比如：明天下午 3 点 看牙。")
        case .backwards: String(localized: "结束比开始还早，看看是不是写反了。")
        }
    }

    // MARK: 细节

    /// “每周重复”。说不清的规则只说“重复”。
    static func repeats(_ rule: Recurrence) -> String {
        let count = String(rule.interval)
        return switch (rule.frequency, rule.interval) {
        case (.daily, 1): String(localized: "每天重复")
        case (.weekly, 1): String(localized: "每周重复")
        case (.monthly, 1): String(localized: "每月重复")
        case (.yearly, 1): String(localized: "每年重复")
        case (.daily, _): String(localized: "每 \(count) 天重复")
        case (.weekly, _): String(localized: "每 \(count) 周重复")
        case (.monthly, _): String(localized: "每 \(count) 个月重复")
        case (.yearly, _): String(localized: "每 \(count) 年重复")
        }
    }
}
