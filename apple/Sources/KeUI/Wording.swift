import Foundation
import KeCore

/// 所有要拼起来的文字。每一句都说清楚发生了什么、日程现在怎样、接下来能做什么。
enum Wording {
    /// 做完一件事后，底下那一行。
    static func done(_ notice: WeekModel.Notice) -> String? {
        switch notice {
        case .done(let label): done(label)
        case .undone(let label): String(localized: "已撤销：\(name(label))")
        case .redone(let label): String(localized: "已重做：\(name(label))")
        case .failed: nil
        }
    }

    private static func done(_ label: EditLabel) -> String {
        switch label.kind {
        case .create: String(localized: "已新建“\(label.title)”")
        case .move: String(localized: "已改时间“\(label.title)”")
        case .edit: String(localized: "已修改“\(label.title)”")
        case .delete: String(localized: "已删除“\(label.title)”")
        }
    }

    static func name(_ label: EditLabel) -> String {
        switch label.kind {
        case .create: String(localized: "新建“\(label.title)”")
        case .move: String(localized: "改时间“\(label.title)”")
        case .edit: String(localized: "修改“\(label.title)”")
        case .delete: String(localized: "删除“\(label.title)”")
        }
    }

    static func title(of action: WeekModel.Action) -> String {
        switch action {
        case .load: String(localized: "读不到日程")
        case .access: String(localized: "没能请求日历权限")
        case .create: String(localized: "没能新建")
        case .update: String(localized: "没能保存改动")
        case .delete: String(localized: "没能删除")
        case .undo(let label): String(localized: "没能撤销：\(name(label))")
        case .redo(let label): String(localized: "没能重做：\(name(label))")
        }
    }

    static func reason(_ error: CalendarError) -> String {
        switch error {
        case .noAccess(let access): reason(access)
        case .calendarNotFound: String(localized: "这个日历已经不在了。日程没有改动。")
        case .calendarReadOnly: String(localized: "这个日历只能看，不能改。日程没有改动。")
        case .eventNotFound: String(localized: "这件日程已经在别处删掉了。这一周已经刷新。")
        case .changedElsewhere: String(localized: "这件日程刚在别处改过，已经刷新成最新的样子，没有覆盖它。")
        case .invitation: String(localized: "这是别人发来的邀请，由组织者决定。日程没有改动。")
        case .hasAttendees: String(localized: "这件日程有参会人，改完后参会人恢复不了，所以没有动。请在系统“日历”里操作。")
        case .recurringCalendarChange: String(localized: "重复日程不能只把其中几次换到别的日历。日程没有改动。")
        case .ambiguousRecurrence: String(localized: "这种重复规则没法自动跟着挪。可以选“只改这一次”。日程没有改动。")
        case .invalidTime: String(localized: "结束时间早于开始时间。日程没有改动。")
        case .cannotRestore: String(localized: "没法恢复成和原来一模一样，所以什么都没动，日程保持现在的样子。")
        case .savedDifferently: String(localized: "系统日历存下来的和要的不一样。请看一眼这件日程现在的样子，不对可以再改或撤销。")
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

    // MARK: 时间

    static func day(_ day: CalendarDay, in zone: TimeZone) -> String {
        day.start(in: zone).formatted(style(zone).month(.wide).day().weekday(.wide))
    }

    static func week(_ week: Week, in zone: TimeZone) -> String {
        let style = style(zone).month().day()
        let last = week.monday.adding(days: 6)
        return String(localized: "\(week.monday.start(in: zone).formatted(style)) 到 \(last.start(in: zone).formatted(style))")
    }

    /// 从某一天来看，这件日程的时间。
    static func time(_ event: Event, on day: CalendarDay, in zone: TimeZone) -> String {
        guard case .allDay = event.fields.time else {
            let own = event.fields.time.interval(in: zone)
            let clock = style(zone).hour().minute()
            let start = CalendarDay(own.start, in: zone)
            let end = CalendarDay(own.end, in: zone)
            let from = start == day ? own.start.formatted(clock) : own.start.formatted(clock.month().day())
            let to = end == day ? own.end.formatted(clock) : own.end.formatted(clock.month().day())
            return String(localized: "\(from) 到 \(to)")
        }
        return String(localized: "全天")
    }

    private static func style(_ zone: TimeZone) -> Date.FormatStyle {
        // 界面是中文的，日期也用中文写法，不跟着系统语言变成“January 5”。
        var style = Date.FormatStyle(locale: Locale(identifier: "zh-Hans"), timeZone: zone)
        style.calendar = .init(identifier: .gregorian)
        return style
    }
}
