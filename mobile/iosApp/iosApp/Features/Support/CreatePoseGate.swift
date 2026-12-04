import SwiftUI

/// What Add pose needs from the app to gate its Create pose button: whether the current customer must
/// see the paywall first, and a way to show it. The root owns the entitlement and the paywall cover;
/// the form owns the draft, which is why it survives the cover closing.
struct CreatePoseGate {
    var needsPaywall: @MainActor () -> Bool = { false }
    /// Same answer, but a customer whose entitlement is still being read gets a bounded wait first, so
    /// the decision right after a sign-in is not made on "unknown".
    var needsPaywallAfterSettling: @MainActor () async -> Bool = { false }
    var isEntitled: @MainActor () -> Bool = { false }
    /// Sends a purchase the server may not know about before the draft is submitted; false = it failed.
    var syncEntitlementIfNeeded: @MainActor () async -> Bool = { true }
    /// A 402 for an entitled customer: the next submit syncs first.
    var markEntitlementSyncPending: @MainActor () -> Void = {}
    /// The client's own gate asked for it.
    var showPaywall: @MainActor () -> Void = {}
    /// The server said 402: same paywall, its own funnel source.
    var showPaywallForServerDecline: @MainActor () -> Void = {}

    /// A 402 from the server: the paywall, unless this customer already holds Premium (the purchase
    /// is newer than the server's entitlement), in which case the caller shows "activating".
    @MainActor func handleServerDecline() -> PremiumRequiredResponse {
        let response = handleServerDeclineKind()
        if response == .paywall { showPaywallForServerDecline() }
        return response
    }

    /// The answer without the effect, for a caller that has to order the paywall after something else.
    @MainActor func handleServerDeclineKind() -> PremiumRequiredResponse {
        let response = PremiumRequiredResponse.resolve(isEntitled: isEntitled())
        if response == .activating { markEntitlementSyncPending() }
        return response
    }
}

/// What tapping Create pose does, in order: no session asks to sign in, a confirmed free customer sees
/// the paywall, everyone else uploads. Shared by the tap and the post-sign-in continuation.
enum CreatePoseSubmitDecision: Equatable {
    case askSignIn
    case showPaywall
    case upload

    static func decide(hasSession: Bool, needsPaywall: Bool) -> CreatePoseSubmitDecision {
        if !hasSession { return .askSignIn }
        return needsPaywall ? .showPaywall : .upload
    }
}

/// The 402 the server returns for a customer the app already considers entitled: a purchase that has
/// not reached the server yet. Re-opening the paywall for someone who just paid helps nobody.
enum PremiumRequiredResponse: Equatable {
    case paywall
    case activating

    static let activatingMessage = "Premium is activating… try again in a moment."
    static let neededMessage = "Premium is needed to create poses."

    static func resolve(isEntitled: Bool) -> PremiumRequiredResponse {
        isEntitled ? .activating : .paywall
    }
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
