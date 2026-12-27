#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct CoverDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    init() {}
    init(configuration: ReadConfiguration) throws {}
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data())
    }
}

private struct CoverItem: Identifiable, Hashable { let id: Int }
private struct CoverHold: CCUIGestureRecognizerRepresentable {
    typealias UIGestureRecognizerType = UILongPressGestureRecognizer
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        UILongPressGestureRecognizer(target: nil, action: nil)
    }
}
private struct CoverZoom: View {
    @Namespace var space
    let revision: Int
    var body: some View {
        NavigationStack {
            VStack {
                Rectangle().matchedTransitionSource(id: CoverItem(id: revision), in: space) {
                    $0.clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Circle().matchedTransitionSource(id: revision, in: space)
            }
            .navigationTransition(CCZoomNavigationTransition.zoom(sourceID: revision, in: space))
        }
    }
}

// ConversationMessageScrollKeys abc7fda and ModelConfigurationSheetSizing ade166a.
@available(iOS 17, *)
private struct CoverScrollKeys: ViewModifier {
    func body(content: Content) -> some View {
        content.onKeyPress(keys: [.upArrow, .downArrow], phases: CCKeyPress.Phases.down) { _ in .handled }
    }
}
private struct CoverFit: CCPresentationSizing {
    func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize {
        .unspecified
    }
}
private struct CoverSheetSizing: ViewModifier {
    func body(content: Content) -> some View {
        content.presentationDetents([.medium, .large]).presentationSizing(CoverFit())
    }
}

@available(iOS 17, *)
@MainActor @_cdecl("cc_selftest_coverkeys")
public func cc_selftest_coverkeys() {
    coverRun("coverkeys", [
        CoverCase("keys") { n, _ in
            ScrollView { Text(verbatim: "\(n)") }.modifier(CoverScrollKeys())
        },
    ])
}

// Paired field controls. There is no TextSelection on iOS 16. The shim
// accepts the extra Binding but delegates to the same native constructor.
@MainActor @_cdecl("cc_selftest_coverfield")
public func cc_selftest_coverfield() {
    coverRun("coverfield", [
        CoverCase("nativeField") { n, _ in
            TextField(String("A"), text: .constant(""),
                      prompt: Text("B"), axis: n == 1 ? .vertical : .horizontal)
        },
        CoverCase("shimField") { n, _ in
            TextField(String("A"), text: .constant(""), selection: Binding<CCTextSelection?>.constant(nil),
                      prompt: Text("B"), axis: n == 1 ? .vertical : .horizontal)
        }
    ])
}

@MainActor @_cdecl("cc_selftest_coverinput")
public func cc_selftest_coverinput() {
    coverRun("coverinput", [
        // StringProtocol overload, Binding<TextSelection?>, optional axis.
        CoverCase("field") { n, _ in
            TextField(String("A"), text: .constant(""), selection: Binding<CCTextSelection?>.constant(nil),
                      prompt: Text("B"), axis: n == 1 ? .vertical : .horizontal)
        },
        CoverCase("editor") { n, _ in
            TextEditor(text: .constant("")).textEditorStyle(CCPlainTextEditorStyle()).frame(height: CGFloat(n + 90))
        },
        CoverCase("key") { n, _ in
            Button("A") {}
                .onKeyPress(.return) { () -> CCKeyPress.Result in n == 0 ? .handled : .ignored }
                .onKeyPress(.escape) { () -> CCKeyPress.Result in .ignored }
                .onKeyPress(.tab) { () -> CCKeyPress.Result in .handled }
        },
        CoverCase("phases") { n, _ in
            ScrollView { LazyVGrid(columns: [GridItem()]) { Text(verbatim: "\(n)") } }
                .focusEffectDisabled(n == 1).onKeyPress(phases: CCKeyPress.Phases.down) { _ in .ignored }
        },
        CoverCase("hover") { n, _ in
            Button("A") {}.hoverEffect(CCAutomaticHoverEffect(), isEnabled: n != 1)
        },
        CoverCase("continuous") { n, _ in
            Rectangle().onContinuousHover(coordinateSpace: CCLocalCoordinateSpace()) { _ in }
                .frame(height: CGFloat(n + 30))
        },
        CoverCase("tap") { n, _ in
            Rectangle().onTapGesture(count: 1, coordinateSpace: CCLocalCoordinateSpace()) { _ in }
                .coordinateSpace(CCNamedCoordinateSpace.named(n))
        },
        CoverCase("hold") { n, _ in
            Text(verbatim: "\(n)").gesture(CoverHold())
        },
        CoverCase("feedback") { n, _ in
            Text("A").sensoryFeedback(CCSensoryFeedback.selection, trigger: n)
        },
        CoverCase("feedbackIf") { n, _ in
            Text("A").sensoryFeedback(CCSensoryFeedback.impact(weight: .light), trigger: n) { a, b in a != b }
        },
        CoverCase("feedbackChoice") { n, _ in
            Text("A").sensoryFeedback(trigger: n) { _, _ -> CCSensoryFeedback? in nil }
        }
    ])
}

@MainActor @_cdecl("cc_selftest_covernav")
public func cc_selftest_covernav() {
    coverRun("covernav", [
        // No user files, picker actions or external destinations.
        CoverCase("export") { n, _ in
            NavigationStack(path: .constant(NavigationPath())) {
                Text(verbatim: "\(n)").toolbar { ToolbarItem { Button("A") {} } }
            }
            .alert(String("A"), isPresented: .constant(false)) { Button("B") {} } message: { Text("C") }
            .fileExporter(isPresented: .constant(false), document: CoverDocument(),
                          contentTypes: [.plainText], defaultFilename: nil,
                          onCompletion: { _ in }, onCancellation: {})
        },
        CoverCase("popover") { n, _ in
            Button(String(n)) {}.popover(isPresented: .constant(false), attachmentAnchor: .rect(.bounds)) {
                Text(verbatim: "\(n)")
            }
        },
        CoverCase("popoverItem") { n, _ in
            Button(String(n)) {}.popover(item: Binding<CoverItem?>.constant(nil), attachmentAnchor: .rect(.bounds)) {
                item in Text(verbatim: "\(item.id + n)")
            }
        },
        CoverCase("zoom") { n, _ in CoverZoom(revision: n) },
        CoverCase("chrome") { n, _ in
            NavigationStack {
                Text(verbatim: "\(n)").navigationTitle("A")
                    .toolbarTitleDisplayMode(CCToolbarTitleDisplayMode.inline)
                    .toolbar(removing: CCToolbarDefaultItemKind.title)
                    .toolbarBackgroundVisibility(n == 1 ? .hidden : .visible, for: .navigationBar)
                    .containerBackground(Color.gray, for: CCContainerBackgroundPlacement.navigation)
            }
        },
        CoverCase("sizing") { n, _ in
            VStack {
                Text(verbatim: "\(n)").modifier(CoverSheetSizing())
                Text("A").presentationSizing(CCFittedPresentationSizing())
                Text("B").presentationSizing(CCFormPresentationSizing())
                Text("C").presentationSizing(CCPagePresentationSizing())
            }
        },
        CoverCase("sheetAxes") { n, _ in
            Text(verbatim: "\(n)").g16_presentationCompactAdaptation(horizontal: .none, vertical: .fullScreenCover)
        },
        CoverCase("empty") { n, _ in
            CCContentUnavailableView {
                Label("A", systemImage: "doc")
            } description: { Text(verbatim: "\(n)") } actions: { Button("B") {} }
        },
        CoverCase("searchEmpty") { n, _ in
            CCContentUnavailableView.search(text: n == 1 ? "A" : "")
        },
        CoverCase("tabsToolbar") { n, _ in
            NavigationStack {
                Text(verbatim: "\(n)").toolbar {
                    CCLimitedAvailabilityToolbarContent(erasing: ToolbarItem(id: "cover", placement: .topBarTrailing) {
                        Button("A") {}.buttonBorderShape(.g16_circle)
                    })
                }
            }
        }
    ])
}

@MainActor @_cdecl("cc_selftest_covertext")
public func cc_selftest_covertext() {
    let language = Locale.Language(identifier: "en")
    coverRun("covertext", [
        CoverCase("locale") { n, _ in
            HStack { Text("A").typesettingLanguage(language, isEnabled: n != 1) }
                .typesettingLanguage(language, isEnabled: n != 1)
        },
        CoverCase("typeset") { n, _ in
            HStack { Text(verbatim: "\(n)") }.typesettingLanguage(CCTypesettingLanguage.explicit(language))
        },
        CoverCase("font") { n, _ in
            Text("A").g16_fontDesign(n == 1 ? .serif : .monospaced)
        },
        CoverCase("a11yLabel") { n, _ in
            HStack {
                Button("A") {}.accessibilityLabel(Text("B"), isEnabled: n != 1)
                Button("A") {}.accessibilityLabel(String("B"), isEnabled: n != 1)
                Button("A") {}.accessibilityLabel { (_: CCPlaceholderContentView<Button<Text>>) in Text("B") }
            }
        },
        CoverCase("a11yValue") { n, _ in
            HStack {
                Text("A").accessibilityValue(Text("B"), isEnabled: n != 1)
                Text("A").accessibilityValue(String("B"), isEnabled: n != 1)
                Text("A").accessibilityHint(String("B"), isEnabled: n != 1)
            }
        },
        CoverCase("a11yAttached") { n, _ in
            let base = Button("A") {}.accessibilityLabel(Text("B"))
            let first: ModifiedContent<Button<Text>, AccessibilityAttachmentModifier> =
                base.accessibilityHint(String("C"), isEnabled: n != 1)
            HStack {
                first.accessibilityLabel(String("D"), isEnabled: n != 1)
                base.accessibilityValue(Text("B"), isEnabled: n != 1)
                base.accessibilityValue(String("B"), isEnabled: n != 1)
            }
        },
        CoverCase("a11yFlags") { n, _ in
            HStack {
                Text("A").accessibilityHidden(true, isEnabled: n == 1)
                Text("A").accessibilityIdentifier("fixture.cover", isEnabled: n != 1)
            }
        },
        CoverCase("resourceImage") { n, _ in
            Image(CCImageResource(name: "FixtureMissingImage", bundle: .main))
                .resizable().frame(width: 20, height: CGFloat(20 + n))
        },
        CoverCase("resourceColor") { n, _ in
            Rectangle().fill(Color(CCColorResource(name: "FixtureMissingColor", bundle: .main)))
                .frame(height: CGFloat(20+n))
        },
        CoverCase("mix") { n, _ in
            Circle().fill(Color.red.mix(with: .blue, by: Double(n)/2, in: CCGradientColorSpace.perceptual))
        },
        CoverCase("resolved") { n, _ in
            Color(CCColorResolved(red: Float(n)/2, green: 0.2, blue: 0.7))
        },
        CoverCase("shader") { n, _ in
            Rectangle().colorEffect(CCShaderLibrary.default.dotBall(._float(Float(n))), isEnabled: true)
        }
    ])
}
#endif
