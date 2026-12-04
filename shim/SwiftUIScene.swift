// Scene-level back-fills + Xcode 15 asset-symbol resources (DeveloperToolsSupport.ColorResource/ImageResource).
import SwiftUI
import UIKit

// MARK: - WindowGroup.init(id:title:lazyContent:)  (@usableFromInline, iOS 18 inlined convenience inits call it)

extension WindowGroup {
    public init(id: String? = nil, title: Text? = nil, lazyContent: @escaping () -> Content) {
        switch (id, title) {
        case let (i?, t?): self.init(t, id: i, content: lazyContent)
        case let (i?, nil): self.init(id: i, content: lazyContent)
        case let (nil, t?): self.init(t, content: lazyContent)
        case (nil, nil): self.init(content: lazyContent)
        }
    }
}

// MARK: - asset catalog resources  (aliased: DeveloperToolsSupport.XResource -> GPTCompat16.CCXResource)

public struct CCColorResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

public struct CCImageResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

extension Color {
    public init(_ resource: CCColorResource) { self.init(resource.name, bundle: resource.bundle) }
}

extension Image {
    public init(_ resource: CCImageResource) { self.init(resource.name, bundle: resource.bundle) }
}

extension UIColor {
    public convenience init(resource: CCColorResource) {
        self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
    }
}

extension UIImage {
    public convenience init(resource: CCImageResource) {
        self.init(named: resource.name, in: resource.bundle, with: nil)!
    }
}

// MARK: - UITraitBridgedEnvironmentKey  (aliased: SwiftUI.UITraitBridgedEnvironmentKey -> GPTCompat16.CCUITraitBridgedEnvironmentKey)
// iOS 16: the value lives only in the SwiftUI environment (no bridging to UIKit traits).

public protocol CCUITraitBridgedEnvironmentKey: EnvironmentKey {
    static func read(from traitCollection: UITraitCollection) -> Value
    static func write(to mutableTraits: inout any CCUIMutableTraits, value: Value)
}

extension EnvironmentValues {
    fileprivate func ccPlainGet<K: EnvironmentKey>(_ k: K.Type) -> K.Value { self[k] }
    fileprivate mutating func ccPlainSet<K: EnvironmentKey>(_ k: K.Type, _ v: K.Value) { self[k] = v }

    public subscript<K>(key: K.Type) -> K.Value where K: CCUITraitBridgedEnvironmentKey {
        get { ccPlainGet(key) }
        set { ccPlainSet(key, newValue) }
    }
}
