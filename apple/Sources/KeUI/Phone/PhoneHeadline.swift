#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 接下来：唯一的大字。
    struct PhoneHeadline: View {
        let desk: Desk
        let scale: CGFloat
        let width: CGFloat
        /// 点了一下。nil：回到今天。
        let act: (DayItem?) -> Void

        var body: some View {
            let headline = desk.headline
            let isMonth = desk.model.page.kind == .month
            // 大字本来就大，跟着放大到 1.5 倍为止。
            let big = min(1.5, scale)
            let room = width - 2 * RowLayout.margin
            // 月视图里，一行放得下就一直用大号：翻月时下面的月历才不会上下跳。
            let isLong = isMonth ? Words.width(headline.name, 30 * big) > room : headline.name.count > 10
            let (size, line) = ((isLong ? 26 : 30) * big, (isLong ? 33 : 37) * big)
            // 按词断行；宋体自带的行距太大，所以一行一行放。
            let all = Words.rows(headline.name, size, room, .byWord)
            // 月视图的大字不跟着滚，最多两行。
            let rows = scale > 1.2 && !isMonth ? all : Words.cut(all, to: 2, size, room)
            Button {
                act(headline.item)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if !headline.when.isEmpty {
                        Text(headline.when).foregroundStyle(Color.nowRed).fixedSize().frame(height: line)
                    }
                    ForEach(Array(rows.enumerated()), id: \.offset) { Text($1).fixedSize().frame(height: line) }
                    if !headline.detail.isEmpty {
                        Text(headline.detail)
                            .font(.system(size: 15 * scale)).monospacedDigit().foregroundStyle(Color.soft)
                            .lineLimit(scale <= 1.2 ? 1 : isMonth ? 2 : nil).fixedSize(horizontal: false, vertical: isMonth)
                            .frame(minHeight: 19 * scale).padding(.top, 4)
                    }
                }
                .font(.song(size, bold: true))
                .foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RowLayout.margin)
            }
            .buttonStyle(Bare())
            .overlay(alignment: .topTrailing) {
                if desk.isSample {
                    Text("虚构数据").font(.system(size: 11)).foregroundStyle(Color.soft).padding(.trailing, RowLayout.margin).padding(
                        .top, 14
                    )
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .disabled(!headline.isEnabled)
            .accessibilityLabel(headline.spoken)
            .accessibilityIdentifier("next")
        }
    }
#endif
