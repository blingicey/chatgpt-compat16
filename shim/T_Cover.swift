#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Each case has a concrete root up to the observation boundary. Changing the
// published input leaves the tree identity intact. An empty branch must detach
// the first UIKit witness before another witness can qualify as a remount.
@MainActor final class CoverInput: ObservableObject {
    @Published var revision: Int? = nil
    weak var attached: UIView?
    var creates = 0
    var removes = 0
    var checks = [Int: Bool]()
    func require(_ revision: Int, _ condition: Bool) {
        checks[revision] = (checks[revision] ?? true) && condition
    }
}

private struct CoverStamp: UIViewRepresentable {
    let input: CoverInput
    let revision: Int
    func makeCoordinator() -> CoverInput { input }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        input.creates += 1
        input.attached = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { view.tag = revision + 1 }
    static func dismantleUIView(_ view: UIView, coordinator: CoverInput) {
        coordinator.removes += 1
    }
}

@MainActor struct CoverCase {
    let id: String
    let make: @MainActor (Int, CoverInput) -> AnyView
    init<V: View>(_ id: String, @ViewBuilder content: @escaping @MainActor (Int, CoverInput) -> V) {
        self.id = id
        make = { revision, input in
            AnyView(content(revision, input).background(CoverStamp(input: input, revision: revision)))
        }
    }
}

private struct CoverRoot: View {
    @ObservedObject var input: CoverInput
    let build: @MainActor (Int, CoverInput) -> AnyView
    var body: some View {
        if let value = input.revision { build(value, input) }
    }
}

@MainActor func coverRun(_ name: String, _ cases: [CoverCase]) {
    let log = CCRoundLog(name, afterHost: true, timeout: 75)
    let input = CoverInput()
    var index = 0
    let root = CoverRoot(input: input) { n, p in cases[index].make(n, p) }
    _ = log.host(root, staged: true) { window in
        var made = 0, removed = 0
        let steps: [Int?] = [0, 1, nil, 2, nil]
        @MainActor func next(_ step: Int) {
            guard index < cases.count else { log.done(); return }
            let id = cases[index].id
            if step == 0 {
                made = input.creates
                removed = input.removes
                input.checks.removeAll()
                log.trace("begin \(id)")
            }
            let value = steps[step]
            input.revision = value
            @MainActor func verify(_ remaining: Int) {
                window.layoutIfNeeded()
                let view = input.attached
                let current = input.creates - made
                let detached = input.removes - removed
                let live = view?.window === window && view?.bounds.isEmpty == false
                let matches: Bool
                if let n = value {
                    matches = live && view?.tag == n + 1 && current == (step == 3 ? 2 : 1)
                } else {
                    matches = view?.window == nil && detached == (step == 2 ? 1 : 2)
                }
                if !matches && remaining > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { verify(remaining - 1) }
                    return
                }
                let valid = matches && !input.checks.values.contains(false)
                log.check(valid, "\(id).\(step)", "attached, updated, detached, reattached, detached",
                          "live=\(live) tag=\(view?.tag ?? -1) made=\(current) removed=\(detached) values=\(input.checks.count)")
                if step == steps.count - 1 { index += 1; next(0) }
                else { next(step + 1) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) { verify(35) }
        }
        next(0)
    }
}
#endif
