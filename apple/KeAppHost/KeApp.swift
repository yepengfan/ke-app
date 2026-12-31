import KeCore
import KeEventKit
import KeUI
import SwiftUI

@main
struct KeApp: App {
    @State private var desk: Desk?

    #if os(macOS)
        var body: some Scene {
            // 只有一扇窗：两扇窗会抢同一份撤销记录。
            Window("刻", id: "week") { page }
                .defaultSize(width: 1440, height: 900)
                .windowResizability(.contentMinSize)
                .commands { if let desk { KeCommands(desk: desk) } }
        }
    #else
        var body: some Scene { WindowGroup { page } }
    #endif

    private var page: some View {
        Group {
            if let desk { WeekScreen(desk: desk) } else { Color.clear }
        }
        .task { if desk == nil { desk = await Launch.desk(ProcessInfo.processInfo.arguments) } }
    }
}

/// 按启动参数选日历。规则在 LaunchChoice 里，有测试。
private enum Launch {
    @MainActor static func desk(_ arguments: [String]) async -> Desk {
        #if os(macOS) && DEBUG
            let choice = LaunchChoice(arguments: arguments, isGuarded: true)
        #else
            let choice = LaunchChoice(arguments: arguments, isGuarded: false)
        #endif
        let zone = TimeZone.current
        switch choice {
        case .sample(let options):
            let clock = options.clock(in: zone)
            let store = await InMemoryCalendarStore.sample(options.week, now: clock(), zone: zone, access: options.access)
            return Desk(model: WeekModel(store: store, zone: zone, clock: clock), isSample: true)
        case .system(let only):
            return Desk(model: WeekModel(store: EventKitCalendarStore(onlyCalendar: only), zone: zone))
        }
    }
}
