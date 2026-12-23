import SwiftUI

extension View {
    /// Shows what didn't happen and why. An alert can't open over a sheet from the window under it, so each
    /// sheet that can fail has its own, and the window's waits (`active` false) while one is open.
    func problemAlert(active: Bool = true) -> some View { modifier(ProblemAlert(active: active)) }

    /// Looks every two seconds, while this view shows, at which bottles are open: Steam opens and quits outside Hangar.
    func followsOpenBottles() -> some View { modifier(FollowsOpenBottles()) }
}

private struct ProblemAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let active: Bool

    func body(content: Content) -> some View {
        content.alert(model.problem?.title ?? "",
                      isPresented: Binding(get: { active && model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.problem?.reason ?? "")
        }
    }
}

private struct FollowsOpenBottles: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task {
            while !Task.isCancelled {
                await model.lookAtBottles()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
