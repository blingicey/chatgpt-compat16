#if targetEnvironment(simulator)
import Observation
import SwiftUI
import UIKit

// Standalone synthetic gallery. No app code, assets, URLs, accounts or text
// entry. Track presented views independently of their SwiftUI body calls.
private final class CCLibraryMark: UIView {
    var kind = ""
    @MainActor static func find(_ kind: String, in base: UIView) -> CCLibraryMark? {
        if let mark = base as? CCLibraryMark, mark.kind == kind, let window = mark.window,
           !mark.bounds.isEmpty, mark.convert(mark.bounds, to: window).intersects(window.bounds) {
            return mark
        }
        for child in base.subviews {
            if let mark = find(kind, in: child) { return mark }
        }
        return nil
    }
}

private struct CCLibraryStamp: UIViewRepresentable {
    let kind: String
    init(_ kind: String) { self.kind = kind }
    func makeUIView(context: Context) -> CCLibraryMark {
        let view = CCLibraryMark()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: CCLibraryMark, context: Context) { view.kind = kind }
}

private enum CCLibraryTrait: CCUITraitBridgedEnvironmentKey {
    static let defaultValue = 0
    static func read(from traitCollection: UITraitCollection) -> Int { 0 }
    static func write(to mutableTraits: inout any CCUIMutableTraits, value: Int) {}
}

@MainActor private func ccLibraryAttachment(_ pixels: Data) -> Bool {
    let selector = NSSelectorFromString("attributedStringWithAttachment:attributes:")
    guard let method = class_getClassMethod(NSAttributedString.self, selector),
          let image = UIImage(data: pixels) else { return false }
    let attachment = NSTextAttachment()
    attachment.image = image
    let attrs = [NSAttributedString.Key.foregroundColor: UIColor.gray] as NSDictionary
    typealias Make = @convention(c) (AnyObject, Selector, NSTextAttachment, NSDictionary) -> Unmanaged<NSAttributedString>?
    let make = unsafeBitCast(method_getImplementation(method), to: Make.self)
    guard let text = make(NSAttributedString.self as AnyObject, selector, attachment, attrs)?.takeUnretainedValue(),
          text.length == 1 else { return false }
    return (text.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment) === attachment &&
        (text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor) == UIColor.gray
}

private final class CCLibraryProbe: ObservableObject {
    @Published var detail: Int?
    @Published var sheet = false
    @Published var query = ""
    var selection: Binding<Bool>?
    var geometry = 0
    var phases = 0
    var appeared = Set<Int>()
    var visible = Set<Int>()
    let pixels: Data
    @MainActor init() {
        pixels = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
    }
}

// Use Observation and Bindable on the image-grid path. Keep the directory
// view below typed against iOS 16 so overload resolution uses our modifiers.
@available(iOS 17.0, *)
private final class CCLibraryModel: Observable {
    let registrar = ObservationRegistrar()
    private var value = false
    var list: Bool {
        get { registrar.access(self, keyPath: \.list); return value }
        set { registrar.withMutation(of: self, keyPath: \.list) { value = newValue } }
    }
}

@available(iOS 17.0, *)
private struct CCLibraryOwner: View {
    let model: CCLibraryModel
    let probe: CCLibraryProbe
    var body: some View {
        CCLibraryDirectory(probe: probe, list: CCBindable(model).list)
            .background(CCObsPumpView())
    }
}

// The card preview owns a separate hosting controller. Use the same
// safe-area setter as that controller, including when it is reconfigured.
private struct CCLibraryPreview: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIHostingController<Image> {
        let host = UIHostingController(rootView: Image(uiImage: image).resizable())
        host.g16_safeAreaRegions = []
        return host
    }
    func updateUIViewController(_ host: UIHostingController<Image>, context: Context) {
        host.rootView = Image(uiImage: image).resizable()
        host.g16_safeAreaRegions = []
    }
}

private struct CCLibraryTile: View {
    let probe: CCLibraryProbe
    let id: Int
    let selected: Bool
    let space: Namespace.ID
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).allowedDynamicRange(CCImageDynamicRange.standard)
                    .resizable().scaledToFill()
                    .background(CCLibraryStamp(selected ? "selected" : "loaded"))
            } else {
                ProgressView()
            }
            if id % 3 == 0 { Image(systemName: "play.fill") }
            if selected { Image(systemName: "checkmark.circle.fill") }
        }
        .frame(height: 108).clipped()
        .matchedTransitionSource(id: id, in: space)
        .contextMenu {
            Button("Preview") { probe.detail = id }.g16_menuActionDismissBehavior(.enabled)
        } preview: {
            if let image { CCLibraryPreview(image: image).frame(width: 128, height: 128) }
        }
        .onScrollVisibilityChange { if $0 { probe.visible.insert(id) } }
        .task(id: id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            image = UIImage(data: probe.pixels)
            if image != nil { probe.appeared.insert(id) }
        }
    }
}

private struct CCLibraryDirectory: View {
    @ObservedObject var probe: CCLibraryProbe
    @Binding var list: Bool
    @CCLazyState private var selected = false
    @Namespace private var space
    @State private var search = false
    @State private var id: Int?
    @State private var position = CCScrollPosition(idType: Int.self, edge: .top)

    private var shelf: some View {
        Group(subviews: TupleView((Text("One"), Text("Two")))) { children in
            if children.count == 2 {
                HStack {
                    children[children.startIndex]
                    children[1..<2]
                }.background(CCLibraryStamp("shelf"))
            }
        }
    }

    private var content: some View {
        ScrollView {
            if !probe.query.isEmpty {
                CCContentUnavailableView.search(text: "")
                    .background(CCLibraryStamp("empty"))
            } else if list {
                LazyVStack(spacing: 0) {
                    ForEach(0..<40, id: \.self) { index in
                        Label("Item \(index)", systemImage: "doc")
                            .containerRelativeFrame(.horizontal)
                            .frame(height: 52)
                            .background(CCLibraryStamp("row"))
                    }
                }.scrollTargetLayout()
            } else {
                shelf
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                    ForEach(0..<64, id: \.self) { index in
                        CCLibraryTile(probe: probe, id: index, selected: selected, space: space)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollClipDisabled()
        .scrollPosition($position, anchor: .top)
        .scrollPosition(id: $id, anchor: .top)
        .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
        .onScrollPhaseChange { (_: CCScrollPhase, _: CCScrollPhase) in probe.phases += 1 }
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, _ in probe.geometry += 1 }
        .contentMargins(.horizontal, 6, for: CCContentMarginPlacement.scrollContent)
        .contentMargins(.bottom, 4, for: CCContentMarginPlacement.scrollIndicators)
        .g16_scrollBounceBehavior(list ? .basedOnSize : .always, axes: .vertical)
        .modifier(CCSafeAreaPaddingModifier(edges: .bottom, insets: nil))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Library")
                .toolbarTitleDisplayMode(CCToolbarTitleDisplayMode.inline)
                .toolbar {
                    CCLimitedAvailabilityToolbarContent(erasing:
                        ToolbarItem(id: "switch", placement: .topBarLeading) {
                            Button("List") { list.toggle() }.background(CCLibraryStamp("toolbar"))
                        })
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Select") { selected.toggle() }.buttonBorderShape(.g16_circle)
                    }
                }
                .searchable(text: $probe.query, isPresented: $search, prompt: Text("Find"))
                .onAppear { probe.selection = $selected }
                .navigationDestination(item: $probe.detail) { item in
                    Text("Preview \(item)")
                        .background(CCLibraryStamp("detail"))
                        .navigationTransition(CCZoomNavigationTransition.zoom(sourceID: item, in: space))
                        .sheet(isPresented: $probe.sheet) {
                            Text("Info").background(CCLibraryStamp("sheet"))
                                .presentationDetents([.medium, .large])
                                .g16_presentationBackground(Color.gray)
                                .g16_presentationCornerRadius(18)
                                .g16_presentationContentInteraction(.resizes)
                                .g16_presentationBackgroundInteraction(.enabled(upThrough: .medium))
                                .g16_presentationCompactAdaptation(.automatic)
                        }
                }
        }
    }
}

// Ask for the configuration at an actual tile. Run both providers without
// synthesising a touch. A registered interaction alone is not sufficient.
@MainActor private func ccLibraryMenu(_ marker: UIView, _ window: UIWindow, _ log: CCRoundLog) {
    let point = marker.convert(CGPoint(x: marker.bounds.midX, y: marker.bounds.midY), to: window)
    var actions = 0, preview = false, configurations = 0
    func scan(_ v: UIView) {
        let local = v.convert(point, from: window)
        for case let interaction as UIContextMenuInteraction in v.interactions where v.bounds.contains(local) {
            guard let config = interaction.delegate?.contextMenuInteraction(interaction,
                      configurationForMenuAtLocation: local) else { continue }
            configurations += 1
            if config.responds(to: NSSelectorFromString("actionProvider")),
               let block = config.value(forKey: "actionProvider") {
                typealias Actions = @convention(block) ([UIMenuElement]) -> UIMenu?
                let provider = unsafeBitCast(block as AnyObject, to: Actions.self)
                actions += provider([])?.children.count ?? 0
            }
            if config.responds(to: NSSelectorFromString("previewProvider")),
               let block = config.value(forKey: "previewProvider") {
                typealias Preview = @convention(block) () -> UIViewController?
                if let vc = unsafeBitCast(block as AnyObject, to: Preview.self)() {
                    vc.view.layoutIfNeeded()
                    preview = true
                }
            }
        }
        for child in v.subviews { scan(child) }
    }
    scan(window)
    log.check(actions > 0 && preview, "contextMenu", "actions and preview",
              "configs=\(configurations) actions=\(actions) preview=\(preview)")
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_library16")
public func cc_selftest_library16() {
    // Last in the host run. This includes nine UI transactions, including
    // a navigation push and two sheet animations, on a cold simulator.
    let log = CCRoundLog("library16", afterHost: true, timeout: 35)
    let model = CCLibraryModel()
    log.trace("model")
    let probe = CCLibraryProbe()
    log.trace("pixels")
    log.check(ccLibraryAttachment(probe.pixels), "attachment", "image and attributes retained", "local image")
    log.trace("attachment")
    var env = EnvironmentValues()
    env[CCLibraryTrait.self] = 7
    log.check(env[CCLibraryTrait.self] == 7, "traits", "round trip", "value=\(env[CCLibraryTrait.self])")
    log.trace("traits")
    _ = log.host(CCLibraryOwner(model: model, probe: probe), staged: true) { window in
        @MainActor func visible(_ kind: String) -> Bool { CCLibraryMark.find(kind, in: window) != nil }
        var initial = Set<Int>()
        // Wait for the observed presentation state instead of accumulating
        // fixed sleeps. Keep both the per-step limits and the round deadline.
        // Let navigation and sheet animations settle before the next action.
        typealias Step = (delay: Double, ready: @MainActor () -> Bool, check: @MainActor () -> Void)
        @MainActor func advance(_ steps: ArraySlice<Step>) {
            guard let step = steps.first, !window.isHidden else { return }
            @MainActor func poll(_ left: Int) {
                guard !window.isHidden else { return }
                if left == 0 || step.ready() {
                    step.check()
                    advance(steps.dropFirst())
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll(left - 1) }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + step.delay) { poll(60) }
        }
        log.afterInitialLayout(in: window) {
            advance([
                (0.05, { visible("loaded") && visible("toolbar") && visible("shelf") }, {
                    window.layoutIfNeeded()
                    initial = probe.appeared
                    log.check(visible("shelf") && !initial.isEmpty && visible("loaded"), "grid",
                              "group and decoded thumbnail", "shelf=\(visible("shelf")) decoded=\(initial.count) visible=\(probe.visible.count)")
                    log.check(visible("toolbar"), "toolbar", "mounted leading item", "visible=\(visible("toolbar"))")
                    if let tile = CCLibraryMark.find("loaded", in: window) {
                        ccLibraryMenu(tile, window, log)
                    } else {
                        log.check(false, "contextMenu", "loaded tile", "missing")
                    }
                    probe.selection?.wrappedValue = true
                }),
                (0.1, { visible("selected") }, {
                    log.check(visible("selected"), "selection", "LazyState propagated", "visible=\(visible("selected"))")
                    if let scroll = CCRoundLog.find(CCScrollProbeView.self, in: window)?.hook.scrollView {
                        let maxY = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
                        scroll.setContentOffset(CGPoint(x: 0, y: maxY), animated: false)
                    }
                }),
                (0.1, { !probe.appeared.isSubset(of: initial) && probe.geometry > 0 }, {
                    let new = probe.appeared.subtracting(initial).count
                    log.check(new > 0 && probe.geometry > 0, "reuse", "scrolled and decoded new cells",
                              "new=\(new) geometry=\(probe.geometry) phases=\(probe.phases)")
                    model.list = true
                }),
                (0.1, { visible("row") }, {
                    log.check(visible("row"), "list", "Bindable changed directory", "visible=\(visible("row"))")
                    probe.query = "fixture"
                }),
                (0.1, { visible("empty") }, {
                    log.check(visible("empty"), "search", "empty result mounted", "visible=\(visible("empty"))")
                    probe.query = ""
                    model.list = false
                }),
                (0.1, { visible("selected") }, {
                    log.check(visible("selected"), "gridAgain", "selection survived", "visible=\(visible("selected"))")
                    probe.detail = 1
                }),
                (0.7, { visible("detail") }, {
                    log.check(visible("detail"), "zoom", "navigation destination mounted", "visible=\(visible("detail"))")
                    probe.sheet = true
                }),
                (0.7, { visible("sheet") }, {
                    log.check(visible("sheet"), "sheet", "presented information", "visible=\(visible("sheet"))")
                    probe.sheet = false
                }),
                (0.4, { !visible("sheet") }, {
                    probe.selection = nil
                    log.check(!visible("sheet"), "dismiss", "information dismissed", "visible=\(visible("sheet"))")
                    log.trace("completed")
                    log.done()
                })
            ])
        }
    }
}
#endif
