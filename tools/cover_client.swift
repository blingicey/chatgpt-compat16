#if targetEnvironment(simulator)
import SwiftUI
import Observation

// Built as a separate client, so the compiler sees only the public SDK
// overloads. The executable must bind all three names to the shim. In the
// compatibility module itself the two View.environment overloads collide.
@_silgen_name("cc_cover_install_client")
@MainActor private func installClient(
    _ build: @escaping @MainActor (Int, @escaping @MainActor (Bool) -> Void) -> AnyView)

@available(iOS 17, *)
private final class ClientModel: Observable {
    let value: Int
    init(_ value: Int) { self.value = value }
}

@available(iOS 17, *)
private struct ClientBody: View {
    @Environment(ClientModel.self) var required: ClientModel
    @Environment(ClientModel.self) var optional: ClientModel?
    let expected: ClientModel
    let report: @MainActor (Bool) -> Void
    var body: some View {
        let _ = report(required === expected && optional === expected)
        Text(verbatim: "\(required.value)")
    }
}

@available(iOS 17, *)
@MainActor @_cdecl("cc_cover_setup")
public func configureFixture() {
    installClient { value, report in
        let model = ClientModel(value)
        return AnyView(ClientBody(expected: model, report: report).environment(model))
    }
}
#endif
