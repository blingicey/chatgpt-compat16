#if targetEnvironment(simulator)
import SwiftUI
import UIKit

@MainActor private var ccEmptyWindow: UIWindow?

/// Shows a UIHostingController<V?> that holds nil. UIKit asks for the controller's class name when it gets its
/// view, and SwiftUI prepares the type of the content. V itself is never created.
@MainActor @_cdecl("cc_mount_empty_host")
public func ccMountEmptyHost(_ metadata: UnsafeRawPointer) -> Int32 {
    guard let view = unsafeBitCast(metadata, to: Any.Type.self) as? any View.Type else { return -1 }
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return 0 }
    func mount<V: View>(_ type: V.Type) -> Int32 {
        let host = UIHostingController<V?>(rootView: nil)
        let window = ccEmptyWindow ?? UIWindow(windowScene: scene)
        ccEmptyWindow = window
        window.windowLevel = UIWindow.Level(rawValue: -13)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        CATransaction.flush()
        let name = NSStringFromClass(Swift.type(of: host))
        let ok = host.view.window === window && name.contains("HostingController")
        window.rootViewController = nil
        return ok ? 1 : 0
    }
    return mount(view)
}
#endif
