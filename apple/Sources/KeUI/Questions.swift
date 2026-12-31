import KeCore
import SwiftUI

/// 动手之前要问的，和没做成时要说的。周视图和编辑页都用它，谁在最上面谁来问。
struct Questions: ViewModifier {
    @Bindable var desk: Desk
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .alert(scopeTitle, isPresented: asksScope, presenting: scoped) { change in
                let isDeleting = if case .delete = change { true } else { false }
                // 改了重复规则，就不可能只改一次。
                if !changesRule(change) {
                    Button(
                        isDeleting ? String(localized: "只删这一次") : String(localized: "只改这一次"),
                        role: isDeleting ? .destructive : nil
                    ) { desk.proceed(change, .thisOnly) }
                }
                Button(
                    isDeleting ? String(localized: "删这次及以后") : String(localized: "改这次及以后"), role: isDeleting ? .destructive : nil
                ) { desk.proceed(change, .thisAndFuture) }
                Button("取消", role: .cancel) { desk.cancelQuestion() }
            }
            .alert("删除后不能撤销", isPresented: asksForGood, presenting: goner) { event, scope in
                Button("删除", role: .destructive) { desk.deleteForGood(event, scope) }
                Button("取消", role: .cancel) { desk.cancelQuestion() }
            } message: { event, _ in
                Text(Wording.forGood(event))
            }
            .alert(failure.map { Wording.title(of: $0.action) } ?? "", isPresented: hasFailed) {
                Button("好") {}
            } message: {
                Text(failure.map { Wording.reason($0.error) } ?? "")
            }
    }

    private var scoped: Desk.Change? { if case .scope(let change) = desk.question { change } else { nil } }
    private var goner: (Event, EditScope)? {
        if case .forGood(let event, let scope) = desk.question { (event, scope) } else { nil }
    }

    private var scopeTitle: String {
        if case .delete = scoped { String(localized: "这是重复日程，要删哪些？") } else { String(localized: "这是重复日程，要改哪些？") }
    }
    private func changesRule(_ change: Desk.Change) -> Bool {
        if case .update(let event, let fields) = change { event.fields.recurrence != fields.recurrence } else { false }
    }

    // 选了范围以后可能接着问下一个问题，所以关掉时只收起自己这一个。
    private var asksScope: Binding<Bool> {
        Binding(get: { isActive && scoped != nil }, set: { if !$0, scoped != nil { desk.cancelQuestion() } })
    }
    private var asksForGood: Binding<Bool> {
        Binding(get: { isActive && goner != nil }, set: { if !$0, goner != nil { desk.cancelQuestion() } })
    }

    // MARK: 没做成

    private var failure: (action: CalendarModel.Action, error: CalendarError)? {
        if case .failed(let action, let error) = desk.model.notice { (action, error) } else { nil }
    }
    private var hasFailed: Binding<Bool> {
        Binding(get: { isActive && failure != nil }, set: { if !$0 { closeFailure() } })
    }
    private func closeFailure() {
        guard let error = failure?.error else { return }
        desk.model.notice = nil
        // 编辑页里这份已经对不上了，留着也存不进去。其他情况留在这里，写好的内容不丢。
        switch error {
        case .eventNotFound, .changedElsewhere, .noAccess: desk.editing = nil
        default: break
        }
    }
}
