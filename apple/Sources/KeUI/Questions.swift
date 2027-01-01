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
            } message: { change in
                // 有参会人的，下一步会说不能撤销。
                if case .delete(let event) = change, event.attendees.isEmpty { Text(Wording.notAll) }
            }
            .alert("要删除这件日程吗？", isPresented: asksDelete, presenting: single) { event in
                Button("删除", role: .destructive) { desk.proceed(.delete(event), .thisOnly) }
                Button("取消", role: .cancel) { desk.cancelQuestion() }
            } message: { _ in
                Text(Wording.notAll)
            }
            .alert(forGoodTitle, isPresented: asksForGood, presenting: forGood) { change, scope, _ in
                if case .delete = change {
                    Button("删除", role: .destructive) { desk.proceedForGood(change, scope) }
                } else {
                    Button("仍然修改", role: .destructive) { desk.proceedForGood(change, scope) }
                }
                Button("取消", role: .cancel) { desk.cancelQuestion() }
            } message: { change, _, losses in
                Text(Wording.forGood(change.event, losses))
            }
            .alert(failure.map { Wording.title(of: $0.action, $0.error) } ?? "", isPresented: hasFailed) {
                Button("好") {}
            } message: {
                Text(failure.map { Wording.reason($0.error, of: $0.action, today: desk.model.today) } ?? "")
            }
    }

    private var scoped: Desk.Change? { if case .scope(let change) = desk.question { change } else { nil } }
    private var single: Event? { if case .delete(let event) = desk.question { event } else { nil } }
    private var forGood: (Desk.Change, EditScope, Set<CalendarError.Loss>)? {
        if case .forGood(let change, let scope, let losses) = desk.question { (change, scope, losses) } else { nil }
    }

    private var scopeTitle: String {
        if case .delete = scoped { String(localized: "这是重复日程，要删哪些？") } else { String(localized: "这是重复日程，要改哪些？") }
    }
    private var forGoodTitle: String {
        if case .delete = forGood?.0 { String(localized: "删除后不能撤销") } else { String(localized: "改完后不能撤销") }
    }
    private func changesRule(_ change: Desk.Change) -> Bool {
        if case .update(let event, let fields) = change { event.fields.recurrence != fields.recurrence } else { false }
    }

    // 选了范围以后可能接着问下一个问题，所以关掉时只收起自己这一个。
    private var asksScope: Binding<Bool> {
        Binding(get: { isActive && scoped != nil }, set: { if !$0, scoped != nil { desk.cancelQuestion() } })
    }
    private var asksDelete: Binding<Bool> {
        Binding(get: { isActive && single != nil }, set: { if !$0, single != nil { desk.cancelQuestion() } })
    }
    private var asksForGood: Binding<Bool> {
        Binding(get: { isActive && forGood != nil }, set: { if !$0, forGood != nil { desk.cancelQuestion() } })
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
