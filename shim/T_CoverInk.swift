#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import Observation

private struct CoverRenderer: CCTextRenderer {
    var animatableData: Double
    func draw(layout: CCTextLayout, in ctx: inout GraphicsContext) {}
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
                Text("A").background(Circle().fill(CCHierarchicalShapeStyleModifier(base: CCFillShapeStyle(), level: n)))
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
            Text("A").transaction({ $0.disablesAnimations = true }) { $0.opacity(n == 1 ? 0.7 : 1) }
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
            Image(systemName: "star").phaseAnimator([false, true], trigger: n) { v, large in
                v.scaleEffect(large ? 1.1 : 1)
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
            Text("A").keyframeAnimator(initialValue: 1.0, trigger: n) { v, a in
                v.opacity(a)
            } keyframes: { _ in CCLinearKeyframe(0.9, duration: 0.25) }
        },
        CoverCase("keyLoop") { n, _ in
            Text(verbatim: "\(n)").keyframeAnimator(initialValue: 1.0, repeating: true) { v, a in
                v.opacity(a)
            } keyframes: { _ in CCLinearKeyframe(0.8, duration: 0.25) }
        }
    ])
}
#endif
