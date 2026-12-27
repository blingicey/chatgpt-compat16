#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Check the two lazy presentation closures, separately from the first
// render of their presenters. No file UI or external actions are triggered.
private struct CoverPopupItem: Identifiable { let id: Int }
private final class CoverPopupModel: ObservableObject {
    @Published var shown = false
    @Published var item: CoverPopupItem?
    @Published var revision = 0
    weak var view: UIView?
    var made = 0
    var removed = 0
}
private struct CoverPopupStamp: UIViewRepresentable {
    let model: CoverPopupModel
    let revision: Int
    func makeCoordinator() -> CoverPopupModel { model }
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        model.made += 1
        model.view = v
        return v
    }
    func updateUIView(_ view: UIView, context: Context) { view.tag = revision + 1 }
    static func dismantleUIView(_ view: UIView, coordinator: CoverPopupModel) { coordinator.removed += 1 }
}
private struct CoverPopupDetail: View {
    @ObservedObject var state: CoverPopupModel
    var body: some View {
        Text(verbatim: "\(state.revision)").frame(width: 120, height: 100)
            .background(CoverPopupStamp(model: state, revision: state.revision))
            .presentationSizing(CCFittedPresentationSizing())
    }
}
private struct CoverPopupRoot: View {
    @ObservedObject var state: CoverPopupModel
    var body: some View {
        HStack {
            Button("A") {}.popover(isPresented: $state.shown, attachmentAnchor: .rect(.bounds)) {
                CoverPopupDetail(state: state)
            }
            Button("B") {}.popover(item: $state.item, attachmentAnchor: .rect(.bounds)) { item in
                CoverPopupDetail(state: state).id(item.id)
            }
        }
    }
}

@MainActor @_cdecl("cc_selftest_coverpopup")
public func cc_selftest_coverpopup() {
    let log = CCRoundLog("coverpopup", afterHost: true, timeout: 50)
    let state = CoverPopupModel()
    _ = log.host(CoverPopupRoot(state: state), staged: true) { window in
        let prior = window.windowScene?.windows.first(where: { $0.isKeyWindow })
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        @MainActor func step(_ i: Int) {
            guard i < 10 else { prior?.makeKey(); log.done(); return }
            let item = i >= 5
            let revision: Int? = [0, 1, nil, 2, nil][i % 5]
            let base = item ? 2 : 0
            let label = item ? "item" : "presented"
            if let n = revision { state.revision = n }
            if i % 5 != 1 {
                if item { state.item = revision.map { CoverPopupItem(id: $0) } }
                else { state.shown = revision != nil }
            }
            @MainActor func check(_ retries: Int) {
                let v = state.view
                let live = v?.window != nil && v?.bounds.isEmpty == false
                let count = base + (i % 5 > 2 ? 2 : 1)
                let ok: Bool
                if let n = revision {
                    ok = live && v?.tag == n+1 && state.made == count
                } else {
                    ok = v?.window == nil && state.removed == count
                }
                if !ok && retries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { check(retries - 1) }
                    return
                }
                log.check(ok, "\(label).\(i % 5)", "popover content lifecycle",
                          "live=\(live) made=\(state.made) removed=\(state.removed) tag=\(v?.tag ?? 0)")
                step(i+1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { check(18) }
        }
        log.afterInitialLayout(in: window) { step(0) }
    }
}
#endif
