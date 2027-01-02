#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// 底下：短提示，周和月来回切，加号。两个画面都在同一个位置。
    struct PhoneBar: View {
        let desk: Desk
        let scale: CGFloat
        let bottom: CGFloat
        let isHidden: Bool

        var body: some View {
            let isMonth = desk.model.page.kind == .month
            // 提示有两行时往上长，按钮不动。
            HStack(alignment: .bottom, spacing: RowLayout.buttonGap) {
                if let toast = desk.toast { paper(toast) } else { Spacer(minLength: 0) }
                // 写着要去的地方。
                round(isMonth ? "看这一周" : "看整月") {
                    desk.show(isMonth ? .week : .month)
                } face: {
                    Text(isMonth ? "周" : "月").font(.system(size: 18))
                }
                round("新建日程") {
                    desk.ask()
                } face: {
                    Image(systemName: "plus").font(.system(size: 22, weight: .regular))
                }
            }
            .padding(.horizontal, RowLayout.buttonEdge)
            .padding(.bottom, bottom + RowLayout.buttonLift)
            .opacity(isHidden ? 0 : 1)
        }

        private func round(_ name: LocalizedStringKey, act: @escaping () -> Void, @ViewBuilder face: () -> some View) -> some View
        {
            Button(action: act) { face().foregroundStyle(Color.ink).frame(width: 38, height: 38) }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .frame(width: RowLayout.button, height: RowLayout.button)
                // 按钮不跟着字变；大字时按住，系统会放大显示。
                .dynamicTypeSize(.large)
                .accessibilityShowsLargeContentViewer {
                    face()
                    Text(name)
                }
                .accessibilityLabel(name)
        }

        private func paper(_ toast: Desk.Toast) -> some View {
            HStack(spacing: 0) {
                Text(toast.text).lineLimit(scale > 1.2 || toast.next == nil ? 3 : 2).truncationMode(.middle)
                    .padding(.vertical, 8).padding(.trailing, toast.next == nil ? 16 : 0)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .accessibilityIdentifier("toast")
                if let next = toast.next {
                    Button(next == .undo ? "撤销" : "重做") { Task { await next == .undo ? desk.undo() : desk.redo() } }
                        .fontWeight(.semibold).padding(.horizontal, 16).frame(minHeight: 48).contentShape(.rect)
                        .buttonStyle(Bare())
                }
            }
            .font(.system(size: 15 * min(1.6, scale)))
            .foregroundStyle(Color.ink)
            .padding(.leading, 18)
            .background(Color.float, in: .rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.line, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.14), radius: 14, y: 8)
            .transition(.opacity)
        }
    }
#endif
