import KeCore
import SwiftUI

/// 还不能读日历时的那一页。每种情况都说清楚原因，并给一个能走下去的按钮。
struct AccessPage: View {
    let model: CalendarModel
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.song(titleSize, bold: true)).accessibilityAddTraits(.isHeader)
                Text(reason).font(.body).lineSpacing(5).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                switch model.access {
                case .notDetermined: button(String(localized: "允许访问日历")) { Task { await model.requestAccess() } }
                case .denied, .writeOnly: button(String(localized: "打开系统设置"), action: openSettings)
                default: EmptyView()
                }
            }
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Color.ink)
        .background(Color.paper, ignoresSafeAreaEdges: .all)
        #if os(macOS)
            .frame(minWidth: 900, minHeight: 548)
        #endif
    }

    private func button(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(name).foregroundStyle(Color.paper) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).tint(.nowRed)
            .padding(.top, 10)
    }

    private var title: String {
        switch model.access {
        case .notDetermined: String(localized: "先让“刻”看到你的日程")
        case .writeOnly: String(localized: "只能添加，看不到日程")
        case .restricted: String(localized: "这台设备不允许访问日历")
        default: String(localized: "没有日历权限")
        }
    }

    private var reason: String {
        switch model.access {
        case .notDetermined: String(localized: "日程都留在系统日历里，“刻”不另存，也不上传。")
        case .writeOnly: String(localized: "现在的权限是“仅添加日程”。请在系统设置里把“刻”的日历权限改成“完全访问”。")
        case .restricted: String(localized: "可能是屏幕使用时间或公司管理的设置，需要由管理的人打开。")
        default: String(localized: "之前选了不允许。请在系统设置里把“刻”的日历权限改成“完全访问”，回来就能看到日程。")
        }
    }

    private func openSettings() {
        #if os(iOS)
            let address = UIApplication.openSettingsURLString
        #else
            let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        #endif
        if let url = URL(string: address) { openURL(url) }
    }
}
