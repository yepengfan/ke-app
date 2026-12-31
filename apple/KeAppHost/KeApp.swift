import KeCore
import KeEventKit
import KeUI
import SwiftUI

@main
struct KeApp: App {
    @State private var model: WeekModel?
    private let launch = Launch(arguments: ProcessInfo.processInfo.arguments)

    var body: some Scene {
        WindowGroup {
            Group {
                if let model { WeekScreen(model: model, isSample: launch.isSample) } else { ProgressView() }
            }
            .task { if model == nil { model = WeekModel(store: await launch.store(), zone: .current) } }
        }
        #if os(macOS)
            .defaultSize(width: 520, height: 720)
            .commands { if let model { KeCommands(model: model) } }
        #endif
    }
}

/// 按启动参数选日历。规则在 LaunchChoice 里，有测试。
private struct Launch {
    private let choice: LaunchChoice

    init(arguments: [String]) {
        #if os(macOS) && DEBUG
            choice = LaunchChoice(arguments: arguments, isGuarded: true)
        #else
            choice = LaunchChoice(arguments: arguments, isGuarded: false)
        #endif
    }

    var isSample: Bool {
        if case .sample = choice { true } else { false }
    }

    func store() async -> any CalendarStore {
        switch choice {
        case .sample(let access): await InMemoryCalendarStore.sample(access: access)
        case .system(let only): EventKitCalendarStore(onlyCalendar: only)
        }
    }
}
