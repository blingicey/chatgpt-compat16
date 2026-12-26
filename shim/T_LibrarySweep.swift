#if targetEnvironment(simulator)
import Darwin
import Foundation
import PencilKit
import StoreKit
import SwiftUI
import UIKit

// Exact set of 103 names introduced by JOB C in the five 328 genuine tables.
// arc16 exercises all register pairs, os16ui the mounted modifiers and setter,
// os16intents the async calls, witnesses, periods and reason. The noreturn
// function runs in a separate process (tools/library_abort.sh).
private let ccSweepModifiers = [
    "20scrollBounceBehavior_4axesQrAA06ScrolleF0V_AA4AxisO3SetVtF",
    "22presentationBackgroundyQrqd__AA10ShapeStyleRd__lF",
    "24presentationCornerRadiusyQr12CoreGraphics7CGFloatVSgF",
    "25menuActionDismissBehavioryQrAA04MenuefG0VF",
    "29presentationCompactAdaptation10horizontal8verticalQrAA012PresentationF0V_AHtF",
    "29presentationCompactAdaptationyQrAA012PresentationF0VF",
    "30presentationContentInteractionyQrAA012PresentationeF0VF",
    "33presentationBackgroundInteractionyQrAA012PresentationeF0VF"
].map { "$s7SwiftUI4ViewPAAE" + $0 }

private let ccSweepPurchase = "$s8StoreKit14PurchaseIntentV"
private let ccSweepEraser = "$s9PencilKit12PKEraserToolV"
private let ccSweepTypes: [(String, Any.Type)] = [
    ("$s7SwiftUI20ScrollBounceBehaviorV", CCScrollBounceBehavior.self),
    ("$s7SwiftUI22PresentationAdaptationV", CCPresentationAdaptation.self),
    ("$s7SwiftUI25MenuActionDismissBehaviorV", CCMenuActionDismissBehavior.self),
    ("$s7SwiftUI30PresentationContentInteractionV", CCPresentationContentInteraction.self),
    ("$s7SwiftUI33PresentationBackgroundInteractionV", CCPresentationBackgroundInteraction.self),
    (ccSweepPurchase, CCPurchaseIntent.self),
    (ccSweepPurchase + "0C7IntentsV", CCPurchaseIntent.PurchaseIntents.self)
]

private func ccSweepNames() -> [String] {
    var names = ["_swiftImmortalRefCount", "_ZNSt3__122__libcpp_verbose_abortEPKcz",
                 "$s7SwiftUI17ButtonBorderShapeV6circleACvgZ",
                 "$s7SwiftUI19UIHostingControllerC15safeAreaRegionsAA04SafefG0Vvs",
                 "$s8StoreKit7MessageV6ReasonV12billingIssueAEvgZ"]
    for i in [1, 2, 3, 4, 5, 8, 9, 10, 11, 12, 13] + Array(19...28) {
        names += ["swift_retain_x\(i)", "swift_release_x\(i)"]
    }
    names += ["swift_retain_x6", "swift_release_x14"]
    let intent = "$s10AppIntents27ForegroundContinuableIntent"
    let request = intent + "PAAE019requestToContinueInC0_12continuationqd__AA0E6DialogVSg_qd__yYaKScMYcXEtYaKs8SendableRd__lF"
    names += [intent + "Mp", intent + "PAA0aE0Tb", request, request + "Tu"]
    names += ["_5widthA2C10EraserTypeO_12CoreGraphics7CGFloatVtcfC",
              "10EraserTypeO15validWidthRangeSNy12CoreGraphics7CGFloatVGvg",
              "10EraserTypeO16fixedWidthBitmapyA2EmFWC"].map { ccSweepEraser + $0 }
    names += ccSweepModifiers.flatMap { [$0, $0 + "QOMQ"] }
    let suffixes = [
        ["11basedOnSizeACvgZ", "6alwaysACvgZ", "9automaticACvgZ"],
        ["15fullScreenCoverACvgZ", "4noneACvgZ", "7popoverACvgZ", "9automaticACvgZ"],
        ["7enabledACvgZ", "8disabledACvgZ", "9automaticACvgZ"],
        ["7resizesACvgZ", "7scrollsACvgZ"],
        ["7enabled9upThroughAcA0C6DetentV_tFZ", "7enabledACvgZ", "8disabledACvgZ", "9automaticACvgZ", "Mn"],
        ["Mn", "SQAAMc", "2idSSvg", "7intentsAC0C7IntentsVvgZ", "7productAA7ProductVvg"],
        ["Mn", "SciAAMc"]
    ]
    for (i, entry) in ccSweepTypes.enumerated() {
        names += (suffixes[i] + ["Ma"]).map { entry.0 + $0 }
    }
    return names
}

@MainActor
private func ccCheckSweepSymbols(_ log: CCRoundLog) {
    var info = Dl_info()
    guard let here = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_selftest_sweep16"),
          dladdr(here, &info) != 0, let path = info.dli_fname,
          let lib = dlopen(path, RTLD_NOLOAD | RTLD_NOW) else {
        log.check(false, "image", "libGPTCompat16", "no handle")
        return
    }
    defer { dlclose(lib) }
    let names = ccSweepNames()
    var entries = [String: UnsafeMutableRawPointer]()
    for name in names {
        guard let ptr = dlsym(lib, name) else { continue }
        if name == "_swiftImmortalRefCount" {
            guard UInt(bitPattern: ptr) == 0x80000004ffffffff else { continue }
        } else {
            var parent = Dl_info()
            guard dladdr(ptr, &parent) != 0, parent.dli_fbase == info.dli_fbase else { continue }
        }
        entries[name] = ptr
    }
    log.check(entries.count == 103 && names.count == 103, "exports", "103 distinct local answers",
              "local=\(entries.count) missing=\(names.filter { entries[$0] == nil })")

    typealias Accessor = @convention(thin) (UInt) -> (UnsafeRawPointer, UInt)
    for (base, type) in ccSweepTypes {
        let name = base + "Ma"
        guard let entry = entries[name] else { continue }
        log.trace(name)
        let (metadata, state) = unsafeBitCast(entry, to: Accessor.self)(0)
        log.check(metadata == unsafeBitCast(type, to: UnsafeRawPointer.self) && state == 0,
                  "metadata", "complete stand-in type", "\(base) state=\(state)")
    }
    // Resolve each SwiftUI alias with the generic arguments the app supplies.
    // The background modifier has an extra ShapeStyle parameter and witness.
    let view: any View.Type = Text.self, style: any ShapeStyle.Type = Color.self
    typealias Pair = (UnsafeRawPointer, UnsafeRawPointer)
    let (text, vw) = unsafeBitCast(view, to: Pair.self)
    let (color, sw) = unsafeBitCast(style, to: Pair.self)
    typealias Opaque = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> UnsafeRawPointer?
    guard let entry = dlsym(lib, "cc_test_opaque_metadata") else {
        log.check(false, "resolver", "opaque resolver", "absent")
        return
    }
    let resolveOpaque = unsafeBitCast(entry, to: Opaque.self)
    for name in ccSweepModifiers {
        guard let entry = entries[name + "QOMQ"] else { continue }
        let args = name.contains("ShapeStyle") ? [text, color, vw, sw] : [text, vw]
        log.trace(name + "QOMQ")
        let type = args.withUnsafeBufferPointer {
            resolveOpaque(UnsafeRawPointer($0.baseAddress!), UnsafeRawPointer(entry))
        }
        log.check(type == unsafeBitCast(AnyView.self as Any.Type, to: UnsafeRawPointer.self),
                  "opaque", "AnyView", name)
    }
    let tag = ccSweepEraser + "10EraserTypeO"
    let fixed = entries[tag + "16fixedWidthBitmapyA2EmFWC"]?.load(as: UInt32.self)
    let bitmap = dlsym(UnsafeMutableRawPointer(bitPattern: -2), tag + "6bitmapyA2EmFWC")?.load(as: UInt32.self)
    log.check(fixed != nil && fixed == bitmap, "fixedWidthBitmap", "native bitmap tag",
              "fixed=\(String(describing: fixed)) bitmap=\(String(describing: bitmap))")
}

// Product has no public initializer. This local value lives only inside the
// getter test. Decode the backing field using its own Decodable conformance,
// then require the runtime to confirm the full tuple layout before casting.
// No catalog lookup, purchase, transaction, signed data or store session.
private func ccSweepProduct() -> Product? {
    let fields = ccObservedFields(Product.self)
    guard let first = fields.first, first.0 == "backing",
          let decoder = first.2 as? any Decodable.Type else { return nil }
    func make<Backing: Decodable>(_ t: Backing.Type) -> Product? {
        guard let backing = try? JSONDecoder().decode(t, from: Data("{}".utf8)) else { return nil }
        let value = (backing, "local.fixture", Product.ProductType.nonConsumable, "Sample", "Local",
                     Decimal.zero, "0", false, Optional<Product.SubscriptionInfo>.none,
                     Locale(identifier: "en_US"))
        func checked<T>(_ tuple: T) -> Product? {
            let actual = ccObservedFields(T.self)
            guard fields.count == actual.count,
                  zip(fields, actual).allSatisfy({ $0.0.1 == $0.1.1 && $0.0.2 == $0.1.2 }),
                  MemoryLayout<T>.size == MemoryLayout<Product>.size,
                  MemoryLayout<T>.stride == MemoryLayout<Product>.stride,
                  MemoryLayout<T>.alignment == MemoryLayout<Product>.alignment else { return nil }
            return unsafeBitCast(tuple, to: Product.self)
        }
        return checked(value)
    }
    return make(decoder)
}

@MainActor @_optimize(none) @_cdecl("cc_selftest_sweep16")
public func cc_selftest_sweep16() {
    let log = CCRoundLog("sweep16")
    ccCheckSweepSymbols(log)
    let bounce: [CCScrollBounceBehavior] = [.automatic, .always, .basedOnSize]
    let menu: [CCMenuActionDismissBehavior] = [.automatic, .enabled, .disabled]
    let adaptation: [CCPresentationAdaptation] = [.automatic, .none, .popover, .fullScreenCover]
    let content: [CCPresentationContentInteraction] = [.resizes, .scrolls]
    let background: [CCPresentationBackgroundInteraction] = [.automatic, .enabled, .disabled, .enabled(upThrough: .medium)]
    log.check(bounce.map(\.mode) == [0, 1, 2] && menu.map(\.mode) == [0, 1, 2],
              "scroll.menu", "all six modes", "bounce=\(bounce.map(\.mode)) menu=\(menu.map(\.mode))")
    log.check(adaptation.map(\.mode) == [0, 1, 2, 3] && content.map(\.mode) == [1, 2] &&
              background.map(\.mode) == [0, 1, 2, 1] && background.last?.detent == .medium,
              "presentation", "ten modes and bound", "background=\(background.map(\.mode))")
    for i in adaptation.indices {
        let row = ScrollView { Text("Sample").buttonBorderShape(.g16_circle) }
            .g16_scrollBounceBehavior(bounce[i % 3], axes: .vertical)
            .g16_menuActionDismissBehavior(menu[i % 3])
            .g16_presentationBackground(Color.gray)
            .g16_presentationCornerRadius(i == 0 ? nil : 16)
            .g16_presentationCompactAdaptation(adaptation[i])
            .g16_presentationCompactAdaptation(horizontal: adaptation[i], vertical: .automatic)
            .g16_presentationBackgroundInteraction(background[i])
            .g16_presentationContentInteraction(content[i % 2])
        let host = UIHostingController(rootView: row)
        host.g16_safeAreaRegions = i == 0 ? [] : .all
        let size = host.sizeThatFits(in: CGSize(width: 240, height: 360))
        log.check(size.width > 0 && size.height > 0, "layout.\(i)", "positive size", "\(size)")
    }
    log.trace("PurchaseIntent.product")
    if let product = ccSweepProduct() {
        let intent = CCPurchaseIntent(product: product)
        let copy = CCPurchaseIntent(product: intent.product)
        log.check(intent == copy && intent.id == "local.fixture" && copy.product.id == intent.id && copy.offer == nil,
                  "purchase", "local value round-trips", "equal=\(intent == copy) offer=\(copy.offer != nil)")
    } else {
        let shape = ccObservedFields(Product.self).map { "\($0.0):\($0.2)@\($0.1)" }
        log.check(false, "purchase", "verified layout for local test", "\(shape)")
    }
    log.done()
}
#endif
