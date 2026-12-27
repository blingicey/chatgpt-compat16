import SwiftUI

// iOS 17 let a ShapeStyle supply only resolve(in:). On iOS 16 such a style draws nothing: the system calls
// _apply(to:), whose default there knows nothing of resolve(in:). The app's imports of that default come here.
// Ask the style for its result, as iOS 17 does, and apply that. See StyleResolve16.c for the lookup.

@_silgen_name("cc_style_resolver16")
private func ccResolver16(_ table: UnsafeRawPointer, _ result: UnsafeMutablePointer<UnsafeRawPointer?>) -> UnsafeRawPointer?
@_silgen_name("cc_style_resolve16")
private func ccResolve16(_ fn: UnsafeRawPointer, _ out: UnsafeMutableRawPointer, _ values: UnsafeRawPointer,
                         _ style: UnsafeRawPointer, _ type: UnsafeRawPointer, _ table: UnsafeRawPointer)
@_silgen_name("cc_style_default16")
private func ccDefault16(_ shape: UnsafeMutableRawPointer, _ style: UnsafeRawPointer,
                         _ type: UnsafeRawPointer, _ table: UnsafeRawPointer)

private func ccStyleParts16<S: ShapeStyle>(_ style: S) -> (type: UnsafeRawPointer, table: UnsafeRawPointer) {
    // An existential of one protocol: three words of value, the type, the witness table.
    withUnsafeBytes(of: style as any ShapeStyle) {
        ($0.load(fromByteOffset: 24, as: UnsafeRawPointer.self), $0.load(fromByteOffset: 32, as: UnsafeRawPointer.self))
    }
}

func ccStyleDefault16<S: ShapeStyle>(_ style: S, _ shape: inout _ShapeStyle_Shape) {
    let parts = ccStyleParts16(style)
    withUnsafePointer(to: style) { s in
        withUnsafeMutablePointer(to: &shape) { ccDefault16($0, s, parts.type, parts.table) }
    }
}

// The values the style is drawn with. They carry the graph's tracker, so a change of what was read redraws it.
private func ccStyleValues16(_ shape: _ShapeStyle_Shape) -> EnvironmentValues? {
    for child in Mirror(reflecting: shape).children {
        if let values = child.value as? EnvironmentValues { return values }
    }
    return nil
}

private func ccApplyResolved16<S: ShapeStyle, R: ShapeStyle>(_ style: S, _ kind: R.Type, _ fn: UnsafeRawPointer,
                                                             _ values: EnvironmentValues, _ shape: inout _ShapeStyle_Shape) {
    let parts = ccStyleParts16(style)
    let out = UnsafeMutablePointer<R>.allocate(capacity: 1)
    defer { out.deallocate() }
    withUnsafePointer(to: values) { v in
        withUnsafePointer(to: style) { s in ccResolve16(fn, out, v, s, parts.type, parts.table) }
    }
    out.move()._apply(to: &shape)
}

extension ShapeStyle {
    @_silgen_name("$s7SwiftUI10ShapeStylePAAE6_apply2toyAA01_cd1_C0Vz_tF")
    public func cc_applyResolved(to shape: inout _ShapeStyle_Shape) {
        var result: UnsafeRawPointer?
        if let fn = ccResolver16(ccStyleParts16(self).table, &result), let result {
            let type = unsafeBitCast(result, to: Any.Type.self)
            if type != Never.self, type != Self.self, let kind = type as? any ShapeStyle.Type,
               let values = ccStyleValues16(shape) {
                ccApplyResolved16(self, kind, fn, values, &shape)
                return
            }
        }
        ccStyleDefault16(self, &shape)
    }
}
