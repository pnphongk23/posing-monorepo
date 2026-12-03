import SwiftUI

/// What Add pose needs from the app to gate its Create pose button: whether the current customer must
/// see the paywall first, and a way to show it. The root owns the entitlement and the paywall cover;
/// the form owns the draft, which is why it survives the cover closing.
struct CreatePoseGate {
    var needsPaywall: @MainActor () -> Bool = { false }
    var showPaywall: @MainActor () -> Void = {}
}

private struct CreatePoseGateKey: EnvironmentKey {
    static let defaultValue = CreatePoseGate()
}

extension EnvironmentValues {
    var createPoseGate: CreatePoseGate {
        get { self[CreatePoseGateKey.self] }
        set { self[CreatePoseGateKey.self] = newValue }
    }
}
