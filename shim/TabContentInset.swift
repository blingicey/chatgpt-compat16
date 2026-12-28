import Foundation
import SwiftUI

// On iOS 16 a system TabView can keep the device safe area on each
// child even when a bottom safeAreaInset reduces the outer content area.
// Pass a page's actual bounds out to its nearest scroll-content margin.
// No title, tab index, screen metrics, or search control is assumed.
private enum CCTabMarginOwner: EnvironmentKey {
    static let defaultValue: ObjectIdentifier? = nil
}
private extension EnvironmentValues {
    var ccTabMarginOwner: ObjectIdentifier? {
        get { self[CCTabMarginOwner.self] }
        set { self[CCTabMarginOwner.self] = newValue }
    }
}
private struct CCTabPageArea: Identifiable {
    let id: UUID
    let owner: ObjectIdentifier
    let bounds: Anchor<CGRect>
    let bottom: Binding<CGFloat>

    func apply(_ amount: CGFloat) {
        if abs(bottom.wrappedValue - amount) > 0.25 { bottom.wrappedValue = amount }
    }
}
private enum CCTabPageAreas: PreferenceKey {
    static var defaultValue: [CCTabPageArea] { [] }
    static func reduce(value: inout [CCTabPageArea], nextValue: () -> [CCTabPageArea]) {
        value.append(contentsOf: nextValue())
    }
}

struct CCTabPageInset: ViewModifier {
    let unlabelled: Bool
    @Environment(\.ccTabMarginOwner) private var owner
    @State private var id = UUID()
    @State private var extra: CGFloat = 0

    func body(content: Content) -> some View {
        if unlabelled, let owner {
            // Measure outside our own inset, so applying it cannot subtract
            // the same space from the next measurement.
            content.safeAreaInset(edge: .bottom, spacing: 0) { ccSpacer16(height: extra) }
                .anchorPreference(key: CCTabPageAreas.self, value: .bounds) {
                    [CCTabPageArea(id: id, owner: owner, bounds: $0, bottom: $extra)]
                }
        } else {
            content
        }
    }
}

struct CCTabMarginHost: ViewModifier {
    let owner: ObjectIdentifier?

    private func overlap(_ rect: CGRect, _ size: CGSize) -> CGFloat {
        // Only reconcile a full-width, top-aligned page. In particular a
        // subview nested in a scrolled or offset region is not a viewport.
        guard size.width > 0, size.height > 0, abs(rect.minX) <= 1,
              abs(rect.minY) <= 1, abs(rect.width - size.width) <= 1 else { return 0 }
        return max(0, rect.maxY - size.height)
    }

    func body(content: Content) -> some View {
        content.environment(\.ccTabMarginOwner, owner)
            .backgroundPreferenceValue(CCTabPageAreas.self) { pages in
                if let owner, !pages.isEmpty {
                    GeometryReader { proxy in
                        ForEach(pages.filter { $0.owner == owner }) { page in
                            let amount = overlap(proxy[page.bounds], proxy.size)
                            Color.clear
                                .onAppear { page.apply(amount) }
                                .onChange(of: amount) { page.apply($0) }
                        }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}
