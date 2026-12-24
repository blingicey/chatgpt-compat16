#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private struct CCOldLazyLayout<Value> {
    var storage: CCLazyState<Value>.Storage
    var location: AnyObject?
}

private final class CCLazyMarker {
    let id: Int
    init(_ id: Int) { self.id = id }
}

private final class CCLazyProbe: ObservableObject {
    // Same outer generic shape as the iOS 16 scene root. It is never
    // attached to an application window.
    struct RootModifier: ViewModifier {
        func body(content: Content) -> some View { content }
    }
    @Published var showFirst = true
    @Published var revision = 0
    var generations = [0, 0]
    var values = ["", ""]
    var callbacks = [-1, -1]
    var actions: [Int: () -> Void] = [:]
    weak var first: CCLazyMarker?

    func make(_ row: Int) -> CCLazyMarker {
        generations[row] += 1
        let token = CCLazyMarker(generations[row])
        if row == 0 && generations[0] == 1 { first = token }
        return token
    }
}

private struct CCLazyRow: View {
    let probe: CCLazyProbe
    let row: Int
    let revision: Int
    @CCLazyState var left: Int
    @CCLazyState var right: Int
    @CCLazyState var marker: CCLazyMarker
    @CCLazyState var callback: (() -> Int)?

    init(_ probe: CCLazyProbe, row: Int, revision: Int) {
        self.probe = probe
        self.row = row
        self.revision = revision
        _left = CCLazyState(wrappedValue: 10 * row + 1)
        _right = CCLazyState(wrappedValue: 10 * row + 2)
        _marker = CCLazyState(wrappedValue: probe.make(row))
        _callback = CCLazyState<(() -> Int)?>(wrappedValue: { row * 10 + revision })
    }
    var body: some View {
        let value = "\(revision):\(left),\(right)#\(marker.id)"
        probe.values[row] = value
        probe.callbacks[row] = callback?() ?? -1
        let binding = $right
        probe.actions[row] = {
            left += 100
            binding.wrappedValue += 200
        }
        return Text(verbatim: value)
    }
}

private struct CCLazyPair: View {
    @ObservedObject var probe: CCLazyProbe
    var body: some View {
        VStack {
            if probe.showFirst { CCLazyRow(probe, row: 0, revision: probe.revision) }
            CCLazyRow(probe, row: 1, revision: probe.revision)
        }
    }
}

@MainActor @_cdecl("cc_selftest_lazy")
public func cc_selftest_lazy() {
    let log = CCRoundLog("lazy"), probe = CCLazyProbe()
    @MainActor func layout<T>(_ type: T.Type) {
        typealias Old = CCOldLazyLayout<T>
        typealias New = CCLazyState<T>
        let old = [MemoryLayout<Old>.size, MemoryLayout<Old>.stride, MemoryLayout<Old>.alignment]
        let new = [MemoryLayout<New>.size, MemoryLayout<New>.stride, MemoryLayout<New>.alignment]
        let position = MemoryLayout<New>.offset(of: \.location)
        let expected = MemoryLayout<Old>.offset(of: \.location)
        log.check(old == new && position != nil && position == expected, "layout.\(T.self)",
                  "\(old) @\(expected ?? -1)", "\(new) @\(position ?? -1)")
    }
    layout(Int.self)
    layout(Bool.self)
    layout(CCLazyMarker.self)
    layout(CCLazyMarker?.self)
    layout(Task<Void, Never>?.self)
    layout(Optional<() -> Int>.self)
    layout(String?.self)
    layout(CGRect.self)
    var literal = CCLazyState(wrappedValue: 0)
    literal.storage = .value(2345)
    let bytes = withUnsafeBytes(of: literal) { raw -> Bool in
        guard let offset = MemoryLayout<CCOldLazyLayout<Int>>.offset(of: \.location),
              offset + MemoryLayout<UInt>.size <= raw.count else { return false }
        return raw.loadUnaligned(as: Int.self) == 2345 && raw.loadUnaligned(fromByteOffset: offset, as: UInt.self) == 0
    }
    log.check(bytes, "layout.value", "payload then empty location", "\(bytes)")
    let stateFields = ccObservedFields(State<Void>.self)
    let offset = stateFields.first { $0.0 == "_location" }?.1
    log.check(MemoryLayout<State<Void>>.size == MemoryLayout<AnyObject?>.size && offset == 0,
              "layout.identity", "location pointer at 0",
              "size=\(MemoryLayout<State<Void>>.size) offset=\(offset ?? -1)")
    #if !CC_LEGACY_LAZY
    literal.update()
    log.check(literal.location == nil && literal.wrappedValue == 2345, "unmounted", "nil location, original value",
              "location=\(literal.location != nil) value=\(literal.wrappedValue)")
    #endif
    let missing = "cc_test_missing_asset"
    let color = UIColor(resource: CCColorResource(name: missing, bundle: .main))
    let image = UIImage(resource: CCImageResource(name: missing, bundle: .main))
    log.check(color.cgColor.alpha == 0 && image.size == .zero, "missing", "clear and empty",
              "alpha=\(color.cgColor.alpha) size=\(image.size)")
    let host = UIHostingController(rootView: AnyView(Text("first")).modifier(CCLazyProbe.RootModifier()))
    let other = host.ccReplaceRootAnyView(AnyView(EmptyView()), ifStorageContains: "Rectangle")
    let first = host.ccReplaceRootAnyView(AnyView(EmptyView()), ifStorageContains: "Text")
    let second = host.ccReplaceRootAnyView(AnyView(EmptyView()), ifStorageContains: "Text")
    log.check(!other && first && !second, "replace", "reject, accept, reject", "\(other), \(first), \(second)")
    guard log.host(CCLazyPair(probe: probe)) != nil else { return }
    @MainActor func snapshot(_ id: String, _ values: [String], _ generations: [Int]) {
        log.check(values == probe.values && generations == probe.generations, id,
                  "\(values) inits=\(generations)", "\(probe.values) inits=\(probe.generations)")
    }
    let steps: [() -> Void] = [
        {
            snapshot("initial", ["0:1,2#1", "0:11,12#1"], [1, 1])
            probe.actions[0]?()
        }, {
            snapshot("independent", ["0:101,202#1", "0:11,12#1"], [1, 1])
            probe.actions[1]?()
            probe.revision = 1
        }, {
            snapshot("rerender", ["1:101,202#1", "1:111,212#1"], [1, 1])
            log.check(probe.callbacks == [0, 10], "callback.persist", "[0, 10]", "\(probe.callbacks)")
            probe.actions[0] = nil
            probe.showFirst = false
        }, {
            probe.revision = 2
        }, {
            log.check(probe.first == nil, "released", "removed value released", "alive=\(probe.first != nil)")
            probe.showFirst = true
        }, {
            snapshot("reinsert", ["2:1,2#2", "2:111,212#1"], [2, 1])
            log.check(probe.callbacks == [2, 10], "callback.replace", "[2, 10]", "\(probe.callbacks)")
            probe.actions.removeAll()
            log.done()
        }
    ]
    // During scene reactivation several absolute deadlines can expire
    // together. Give each mutation one full interval to reach the next frame.
    @MainActor func perform(_ index: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            log.trace("lazy step=\(index)")
            steps[index]()
            if index + 1 < steps.count { perform(index + 1) }
        }
    }
    perform(0)
}

// A button action can initialize a lazy property before any body has
// read it. A weak attribute captured at that first access will be nil.
// Both views must still subscribe once they appear.
private final class CCLateProbe: ObservableObject {
    @Published var show = false
    var write: ((Int) -> Void)?
    var direct = -1
    var projected = -1
    var entries: Int32?
}

private struct CCLateDirect: View {
    let probe: CCLateProbe
    let read: () -> Int
    var body: some View {
        if probe.entries == nil {
            probe.entries = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_lazy_entries")
                .map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self)() }
        }
        let value = read()
        probe.direct = value
        return Text(verbatim: "direct \(value)")
    }
}

private struct CCLateProjected: View {
    let probe: CCLateProbe
    @Binding var value: Int
    var body: some View {
        let current = value
        probe.projected = current
        return Text(verbatim: "binding \(current)")
    }
}

private struct CCLateRoot: View {
    @ObservedObject var probe: CCLateProbe
    @CCLazyState var value = 1
    var body: some View {
        probe.write = { value = $0 }
        return VStack {
            if probe.show {
                CCLateDirect(probe: probe) { value }
                CCLateProjected(probe: probe, value: $value)
            }
            CCObsPumpView()
        }
    }
}

@MainActor @_cdecl("cc_selftest_lazyread")
public func cc_selftest_lazyread() {
    let log = CCRoundLog("lazyread"), probe = CCLateProbe()
    let before = ccObsTestStats()
    guard log.host(CCLateRoot(probe: probe)) != nil else { return }
    @MainActor func check(_ tag: String, _ expected: Int) {
        log.check(probe.direct == expected && probe.projected == expected, tag,
                  "both \(expected)", "direct=\(probe.direct) projected=\(probe.projected)")
    }
    ccReadSteps([
        (0.7, {
            let owner = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_current_weak")
                .map { unsafeBitCast($0, to: (@convention(c) () -> UInt64).self)() }
            log.check(owner == 0 && probe.write != nil, "first.write", "outside graph",
                      "owner=\(owner ?? ~UInt64(0)) action=\(probe.write != nil)")
            probe.write?(41)
            probe.show = true
        }),
        (0.7, {
            check("initial", 41)
            log.check(probe.entries == 1, "dedup", "128 reads, 1 entry, 0 after release",
                      "entries=\(probe.entries ?? -3)")
            probe.write?(42)
        }),
        (0.7, {
            check("update", 42)
            probe.write?(43)
        }),
        (0.7, {
            check("repeat", 43)
            let after = ccObsTestStats()
            log.check(after[4] == before[4], "root", "no root reads", "\(after[4] - before[4])")
            probe.write = nil
            log.done()
        })
    ])
}
#endif
