import KeCore
import SwiftUI

/// 不用拖也能改时间和日期：旁白在每件日程上都能选。
struct NudgeActions: View {
    let desk: Desk
    let item: DayItem

    var body: some View {
        if !item.id.isUnsaved, desk.model.whyFixed(item.event) == nil {
            if !item.isStrip {
                Button("提前 15 分钟") { desk.nudge(item, minutes: -15) }
                Button("推后 15 分钟") { desk.nudge(item, minutes: 15) }
                Button("加长 15 分钟") { desk.nudge(item, .bottom, minutes: 15) }
                Button("缩短 15 分钟") { desk.nudge(item, .bottom, minutes: -15) }
            }
            Button("提前一天") { desk.nudge(item, days: -1) }
            Button("推后一天") { desk.nudge(item, days: 1) }
            if desk.model.page.kind == .month {
                Button("提前一周") { desk.nudge(item, days: -7) }
                Button("推后一周") { desk.nudge(item, days: 7) }
            }
        }
    }
}
