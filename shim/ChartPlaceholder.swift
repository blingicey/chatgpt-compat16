import SwiftUI

// Shown in place of the app's chart views that iOS 16 cannot build (see ChartGuard.c).
// It must stay an empty struct: the replacement body getter returns it without writing anything.
struct CCChartUnavailable: View {
    var body: some View {
        Text("此图表在 iOS 16 上无法显示\nChart unavailable on iOS 16")
            .font(.footnote)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding(12)
            .frame(maxWidth: .infinity)
    }
}

@_cdecl("cc_chart_placeholder_type")
public func cc_chart_placeholder_type() -> UnsafeRawPointer {
    unsafeBitCast(CCChartUnavailable.self as Any.Type, to: UnsafeRawPointer.self)
}
