#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import Observation

private struct CoverRenderer: CCTextRenderer {
    var animatableData: Double
    func draw(layout: CCTextLayout, in ctx: inout GraphicsContext) {}
}

// SideMenuBackgroundModifier abae626. Preserve the conditional shape inside
// the PlaceholderContentView returned by the transaction body.
private struct CoverMenuBackground: ViewModifier {
    let n: Int
    func body(content: Content) -> some View {
        content.transaction({ $0.disablesAnimations = true }) { placeholder in
            placeholder.background {
                if n == 1 { Capsule().fill(Color.blue) }
                else { RoundedRectangle(cornerRadius: 8).fill(Color.gray) }
            }
        }
    }
}

private enum CoverSpark: CaseIterable { case start, end }
private struct CoverRotation: ViewModifier {
    let degrees: Double
    func body(content: Content) -> some View { content.rotationEffect(.degrees(degrees)) }
}

// ReorderJiggle acd5c36, including the nested KeyframeTrack builder.
private struct CoverJiggle: ViewModifier {
    let n: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, repeating: true) { v, a in
            v.modifier(CoverRotation(degrees: a)).animation(.linear, value: n == 1)
        } keyframes: { _ in
            CCKeyframeTrack {
                CCLinearKeyframe(1.0, duration: 0.25)
                CCMoveKeyframe(0.0)
            }
        }
    }
}

// Use the same two Environment initializers as the client. The source
// compiler requires iOS 17 for Observable. The test entry runs via dlsym.
@available(iOS 17, *)
private struct CoverReader: View {
    @Environment(CCTModel.self) private var required: CCTModel
    @Environment(CCTModel.self) private var optional: CCTModel?
    let expected: CCTModel
    let revision: Int
    let input: CoverInput
    var body: some View {
        let binding = CCBindable(wrappedValue: required).projectedValue.x
        let _ = input.require(revision, required === expected && optional === expected &&
                              CCBindable(required).wrappedValue === expected && binding.wrappedValue == revision)
        Text(verbatim: "\(binding.wrappedValue)")
    }
}

@available(iOS 17, *)
@MainActor @_cdecl("cc_selftest_coverenv")
public func cc_selftest_coverenv() {
    let models = (0..<3).map { i -> CCTModel in let m = CCTModel(); m.x = i; return m }
    coverRun("coverenv", [
        CoverCase("environment") { n, p in
            CoverReader(expected: models[n], revision: n, input: p)
                .transformEnvironment(\.ccObsStore) { $0[ObjectIdentifier(CCTModel.self)] = models[n] }
        }
    ])
}

@MainActor @_cdecl("cc_selftest_coverink")
public func cc_selftest_coverink() {
    coverRun("coverink", [
        // StructuredInputOptionLabel b3649f6
        CoverCase("hierarchy") { n, _ in
            HStack {
                if n != 1 {
                    Circle().fill(CCHierarchicalShapeStyleModifier(base: CCFillShapeStyle(), level: n))
                }
                Text("B").foregroundStyle(n == 1 ? Color.green : Color.primary)
            }
        },
        CoverCase("link") { n, _ in
            Rectangle().fill(CCLinkShapeStyle()).frame(width: 40 + CGFloat(n), height: 40)
        },
        // ActivityText b032d90, BazaarCompletedImageAdCallToAction aa03076
        CoverCase("renderer") { n, _ in
            Text("A").lineLimit(1).modifier(CC_TextRendererViewModifier(renderer: CoverRenderer(animatableData: Double(n))))
                .preference(key: CCTextLayoutKey.self, value: []).onPreferenceChange(CCTextLayoutKey.self) { _ in }
        },
        CoverCase("safeArea") { n, _ in
            VStack { Text(verbatim: "\(n)") }
                .modifier(CCSafeAreaPaddingModifier(edges: .bottom, insets: n == 1 ? nil : EdgeInsets()))
                .modifier(CC_GeometryGroupEffect())
        },
        CoverCase("transaction") { n, _ in
            Text("A").modifier(CoverMenuBackground(n: n))
        },
        CoverCase("animation") { n, _ in
            Text("A").animation(.linear) { $0.scaleEffect(n == 1 ? 0.9 : 1) }
        },
        CoverCase("subtraction") { n, _ in
            CC_ShapeSubtraction(lhs: Rectangle(), rhs: Circle(), eoFill: n == 1)
                .fill(Color.red).frame(width: 50, height: 40)
        },
        CoverCase("sized") { n, _ in
            HStack {
                Circle().size(width: CGFloat(20+n), height: 20, anchor: .leading).fill(Color.red)
                Rectangle().size(CGSize(width: 15, height: CGFloat(20+n)), anchor: .center).fill(Color.blue)
            }
        },
        CoverCase("selectionTrait") { n, _ in
            Picker("A", selection: Binding<Int?>.constant(n)) {
                ForEach([0, 1, 2], id: \.self) { i in
                    Text(verbatim: "\(i)")._trait(CCIsSelectionEnabledTraitKey.self, true).tag(Optional(i))
                }
            }.labelsVisibility(.hidden)
        }
    ])
}

@MainActor @_cdecl("cc_selftest_covermotion")
public func cc_selftest_covermotion() {
    coverRun("covermotion", [
        // MessageInputThinkingEffortMeterSource b36a552
        CoverCase("phase") { n, _ in
            CCPhaseAnimator([false, true], trigger: n) { big in
                Text(verbatim: "\(n)").scaleEffect(big ? 1.1 : 1)
            }
        },
        CoverCase("phaseModifier") { n, _ in
            Image(systemName: "star").font(.body).phaseAnimator(CoverSpark.allCases, trigger: n) { v, phase in
                v.rotationEffect(.degrees(phase == .end ? 5 : 0))
            }
        },
        // PersistentLoopIcon af73630, CalpicoDotTypingSurface b14ffa8
        CoverCase("keyRepeat") { n, _ in
            CCKeyframeAnimator(initialValue: CGFloat(1), repeating: true) { v in
                Path(ellipseIn: CGRect(x: 0, y: 0, width: CGFloat(24+n), height: 24)).strokedPath(StrokeStyle(lineWidth: v))
            } keyframes: { _ in
                CCMoveKeyframe(CGFloat(1))
                CCLinearKeyframe(CGFloat(2), duration: 0.25)
            }
        },
        CoverCase("keyTrigger") { n, _ in
            CCKeyframeAnimator(initialValue: 1.0, trigger: n) { v in
                Text("A").opacity(v)
            } keyframes: { _ in
                CCMoveKeyframe(0.7)
                CCLinearKeyframe(1.0, duration: 0.25)
            }
        },
        CoverCase("keyModifier") { n, _ in
            // DocumentScanningShutterEffect b0ca0a8
            Color.black.keyframeAnimator(initialValue: 1.0, trigger: n == 1 ? Optional(n) : nil) { v, a in
                v.opacity(a)
            } keyframes: { _ in
                CCKeyframeTrack {
                    CCMoveKeyframe(0.2)
                    CCCubicKeyframe(0.9, duration: 0.25)
                }
            }
        },
        CoverCase("keyLoop") { n, _ in
            Text(verbatim: "\(n)").modifier(CoverJiggle(n: n))
        }
    ])
}
#endif
