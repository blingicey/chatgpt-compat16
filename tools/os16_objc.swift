// Exercise the reflection assumptions in Scroll.swift without mounting a view.
import SwiftUI
import Darwin

@MainActor @_cdecl("os16_scroll_layout")
public func scrollLayout(_ out: UnsafeMutablePointer<FILE>) {
    func record(_ key: String, _ value: String) {
        fputs("L\t\(key)\t\(value)\n", out)
    }
    let list = ForEach([1, 2], id: \.self) { i in
        if i > 1 { Text("two") } else { Color.clear }
    }
    var identity = "missing"
    for field in Mirror(reflecting: list).children {
        if field.value is KeyPath<Int, Int> { identity = "direct"; break }
        let value = Mirror(reflecting: field.value)
        if value.displayStyle == .enum && value.children.contains(where: {
            $0.label == "keyPath" && $0.value is KeyPath<Int, Int>
        }) { identity = "keyPath"; break }
    }
    record("ForEach.id", identity)
    func inspect(_ key: String, _ stack: Any) {
        for child in Mirror(reflecting: stack).children {
            let fields = Mirror(reflecting: child.value).children
            guard let root = fields.first(where: { $0.label == "root" }),
                  fields.contains(where: { $0.label == "content" }) else { continue }
            let pinned = Mirror(reflecting: root.value).children.contains {
                ($0.value as? PinnedScrollableViews)?.isEmpty == false
            }
            record(key, "root,content,pinned=\(pinned)")
            return
        }
        record(key, "missing")
    }
    inspect("VStack", VStack { list })
    inspect("HStack", HStack { list })
    inspect("LazyVStack", LazyVStack(pinnedViews: [.sectionHeaders]) { list })
    inspect("LazyHStack", LazyHStack(pinnedViews: [.sectionHeaders]) { list })
}
