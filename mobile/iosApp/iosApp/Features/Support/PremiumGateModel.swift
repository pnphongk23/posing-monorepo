import Combine
import Foundation

/// The gate's one collaborator: `PremiumGate.captureOutcome(...)` over live inputs.
///
/// The camera depends on this instead of on `AppConfig` + the purchase SDK, so its capture path can
/// be driven by a fake in `CameraFeatureTests` without a store, a session or a network.
@MainActor
protocol PremiumGateProviding: AnyObject {
    /// Fires after any input behind `captureOutcome` moves (entitlement, linked Account, session), so
    /// a control whose enabled state depends on the gate re-renders instead of staying stale.
    var gateUpdates: AnyPublisher<Void, Never> { get }
    /// Pure decision over the current inputs. `cameraReady` is the camera's own readiness, which the
    /// gate deliberately consults last (see `PremiumGate`).
    func captureOutcome(cameraReady: Bool) -> CaptureGateOutcome
}

/// Read-only side of the purchase gateway: everything the gate needs, nothing it could misuse.
@MainActor
protocol PurchaseSnapshotReading: AnyObject {
    var snapshot: PurchaseSnapshot { get }
    var snapshots: AnyPublisher<PurchaseSnapshot, Never> { get }
    /// The Account the provider customer is bound to, `nil` until a link is confirmed. The gate needs
    /// it to tell a failed/never-finished link (unknown → fail open) from a confirmed answer.
    var linkedAccountID: String? { get }
}

/// The purchase-context precondition the gate reads, with its Debug-only QA override.
///
/// `-AIPosePurchasesConfigured YES|NO` exists because the Dev build ships a placeholder RevenueCat
/// key, so the adapter is `unconfigured` and rule G3 correctly fails open — which also means the
/// paywall surface is unreachable for automation (TC-PAY-001/003/008). The override only re-states the
/// *precondition* the gate was missing; it never fakes an entitlement, an offering or a purchase.
///
/// A Release build has no override to read: the `#else` returns `nil`, and the argument reader it would
/// have used is itself compiled out (`DebugLaunchArgumentOverride`).
enum PremiumGateDebugOverride {
    static var purchasesConfigured: Bool? {
        #if DEBUG
        return AppConfig.debugPurchasesConfiguredOverride
        #else
        return nil
        #endif
    }
}

/// The live implementation already published both members for the paywall.
extension RevenueCatAdapter: PurchaseSnapshotReading {}

/// Live inputs for `PremiumGate`, and the one piece of account-scoped state the gate needs.
///
/// **Why this is its own model.** The camera should not have to know about the kill switches, the
/// RevenueCat snapshot or the session boundary; and the entitlement must be readable synchronously
/// from a shutter tap (a gate that awaited the SDK would let the press through while it waited).
///
/// **Why `SessionScoped`.** Entitlement is per Account (NFR-001), and the provider's own snapshot for
/// a new identity arrives a turn after the session changes. Until it does, the mirrored state is the
/// previous Account's. Adopting the scope resets it inside the same main-actor turn that delivers the
/// session event, so no shutter tap can read Account A's access while B (or nobody) is signed in.
/// The reset is what makes the gate independent of the provider's timing — see
/// `PremiumGateModelTests.testSignOutDropsEntitlementBeforeTheProviderPushes`.
@MainActor
final class PremiumGateModel: ObservableObject, PremiumGateProviding, SessionScoped {
    /// Last provider snapshot state. `.loading` until the gateway reports something: an unresolved
    /// entitlement is not access, so the gate reads it as "not entitled".
    @Published private(set) var entitlement: PurchaseGatewayState = .loading
    @Published private(set) var isSignedIn = false

    private let gateway: any PurchaseSnapshotReading
    private let boundary: SessionBoundary
    private let scope: SessionScope
    private let paywallEnabled: () -> Bool
    private let purchasesConfiguredOverride: () -> Bool?
    /// Set once the provider context was seen empty since the last session change, so the link that
    /// follows can be attributed to the new session (see `purchasesLinked`). True at launch.
    private var hasObservedEmptyLinkSinceSessionChange = true
    /// False until the stored session was read once (or a session event told us). Until then
    /// "signed out" is only the default, so a guest's answer cannot be told from a subscriber's.
    private(set) var isSessionResolved = false
    private var cancellable: AnyCancellable?
    private let entitlementSync: () async throws -> Void
    private let syncTracker: EntitlementSyncTracker
    var entitlementSyncPending: Bool { syncTracker.isPending }
    private var startTask: Task<Void, Never>?

    init(
        gateway: any PurchaseSnapshotReading = RevenueCatAdapter.shared,
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        paywallEnabled: @escaping () -> Bool = { AppConfig.shared.isPaywallEnabled },
        purchasesConfiguredOverride: @escaping () -> Bool?
            = { PremiumGateDebugOverride.purchasesConfigured },
        entitlementSync: @escaping () async throws -> Void
            = { try await ServiceLocator.makePoseAPIService().syncEntitlement() },
        syncTracker: EntitlementSyncTracker = .shared
    ) {
        self.syncTracker = syncTracker
        self.entitlementSync = entitlementSync
        self.gateway = gateway
        self.boundary = boundary
        self.scope = SessionScope.of(boundary)
        self.paywallEnabled = paywallEnabled
        self.purchasesConfiguredOverride = purchasesConfiguredOverride
    }

    /// Idempotent. Call once from the app root; the camera only reads `captureOutcome`.
    func start() {
        guard cancellable == nil else { return }
        entitlement = gateway.snapshot.state
        cancellable = gateway.snapshots.sink { [weak self] snapshot in
            guard let self else { return }
            self.observeProviderContext()
            self.entitlement = snapshot.state
        }
        // Adoption is what subscribes the reset; the boundary itself is not replayed, so the current
        // session is read once here (the same convergence rule every other projection follows).
        scope.adopt(self)
        startTask = Task { [weak self] in
            guard let self else { return }
            let signedIn = await self.boundary.hasStoredSession()
            guard !Task.isCancelled else { return }
            // A session event that landed while the keychain was read is newer than this answer.
            guard !self.isSessionResolved else { return }
            self.isSignedIn = signedIn
            self.isSessionResolved = true
        }
    }

    /// The kill switches are read at decision time, not cached: `paywall_enabled` can arrive on a late
    /// Firestore fetch, and a stale copy would keep the gate locked (or open) after the switch flipped.
    var purchasesConfigured: Bool {
        // `unconfigured` is the adapter's own "cannot sell from this build" answer (missing SDK key
        // or entitlement id, both of which fail closed at launch).
        purchasesConfiguredOverride() ?? (entitlement != .unconfigured)
    }

    /// Whether the provider's answer belongs to the *current* session and may be trusted for a paywall.
    ///
    /// A non-nil link is not enough. After a sign-out or an account switch the provider still holds the
    /// **previous** Account until `SessionScopeCoordinator` finishes its cache cleanup and calls
    /// `clearAccount()`, so reading that link as "confirmed" turned the old Account's still-standing
    /// answer into a confident "no" for the new one — a subscriber who switched accounts got a paywall
    /// for an answer that was never about them. The link only counts once the provider context has been
    /// seen **empty** since the session change (`observeProviderContext()`), which is exactly the
    /// coordinator's clear landing; every answer after that belongs to the new session.
    ///
    /// With the QA override forcing `configured`, a placeholder-key build never links at all, so the
    /// forced value also stands in for the link — otherwise the override would pass G3 and then fail
    /// open at G6. The real link rule is kept whenever the override is absent or `NO`.
    ///
    /// A guest has no Account to link: its answer comes from the provider's anonymous customer, so it
    /// is confirmed exactly while the adapter has no Account bound (a bound Account here is the
    /// previous session's, whose answer must not be read as the guest's).
    private var purchasesLinked: Bool {
        if purchasesConfiguredOverride() == true { return true }
        guard isSessionResolved else { return false }
        if !isSignedIn { return gateway.linkedAccountID == nil }
        return gateway.linkedAccountID != nil && hasObservedEmptyLinkSinceSessionChange
    }

    /// Records that the provider context is empty, i.e. no Account's answer can be misread as this
    /// session's. True at launch: the first link belongs to the stored session, so it needs no reset.
    private func observeProviderContext() {
        if gateway.linkedAccountID == nil { hasObservedEmptyLinkSinceSessionChange = true }
    }

    /// What to hold while the answer is unknown.
    ///
    /// `.loading` is the honest value and the gate fails open on it. Under the QA override there is no
    /// provider to ever resolve it, and the override's meaning is precisely "configured, and the
    /// signed-in user holds no access" — so the unknown value is the one the override maps to that
    /// confirmed negative, which is the only reading that keeps the paywall reachable for automation.
    /// Neither value can grant access: they differ only in which side of the paywall they land on.
    private var unknownEntitlement: PurchaseGatewayState {
        purchasesConfiguredOverride() == true ? .unconfigured : .loading
    }

    /// The entitlement the gate decides on.
    ///
    /// `.unconfigured` normally means "this build cannot sell", which G3 already turns into a pass. A
    /// build forced configured has no such answer to give, so the value is read as `.notEntitled`,
    /// i.e. **"configured, and the signed-in user holds no access"** — showing a paywall requires a
    /// *confirmed negative* answer, and that is the only meaning a forced-configured build can
    /// defensibly give its unknown state. It grants nothing and denies nothing permanently: it can
    /// only put the user on a paywall that truthfully reports itself unavailable, and it is a
    /// DEBUG-only path. In a Release build this is the identity, because `purchasesConfigured` is
    /// false whenever the snapshot is `.unconfigured`.
    private var gateEntitlement: PurchaseGatewayState {
        entitlement == .unconfigured && purchasesConfigured ? .notEntitled : entitlement
    }

    func captureOutcome(cameraReady: Bool) -> CaptureGateOutcome {
        PremiumGate.captureOutcome(inputs, cameraReady: cameraReady)
    }

    /// Read at tap time, like every other gate input.
    var createPoseNeedsPaywall: Bool {
        PremiumGate.createPoseNeedsPaywall(inputs)
    }

    /// The live inputs, read at tap time: the kill switches can arrive on a late Firestore fetch and
    /// the link can land mid-session, so nothing here is cached in a decision.
    private var inputs: PremiumGateInputs {
        // The link can have gone empty without a push; read it before deciding, not after.
        observeProviderContext()
        return PremiumGateInputs(
            paywallEnabled: paywallEnabled(),
            purchasesConfigured: purchasesConfigured,
            purchasesLinked: purchasesLinked,
            entitlement: gateEntitlement
        )
    }

    /// `$entitlement`/`$isSignedIn` cover the link too: the adapter assigns `linkedAccountID` and the
    /// snapshot together on every transition, so a link change always arrives with a push.
    var gateUpdates: AnyPublisher<Void, Never> {
        Publishers.Merge(
            $entitlement.map { _ in () },
            $isSignedIn.map { _ in () }
        )
        .eraseToAnyPublisher()
    }

    /// `createPoseNeedsPaywall`, after giving a still-loading entitlement up to `timeout` to answer.
    /// Right after a sign-in the entitlement is unknown (fail-open); asking at once would let the first
    /// upload through for a customer the next read would have gated.
    func createPoseNeedsPaywallAfterSettling(timeout: UInt64 = 3_000_000_000) async -> Bool {
        if entitlement == .loading {
            let waiter = Task { @MainActor in
                for await state in self.$entitlement.values {
                    if state != .loading { break }
                }
            }
            let timer = Task {
                try? await Task.sleep(nanoseconds: timeout)
                waiter.cancel()
            }
            await waiter.value
            timer.cancel()
        }
        return createPoseNeedsPaywall
    }

    /// Tells the server about a purchase it may not have seen, before the next submit. True when nothing
    /// is pending or the sync landed; false when it failed (the flag stays, so the next call tries again).
    /// Callers go on regardless: the server re-reads RevenueCat itself, and only its 402 says "wait".
    func syncEntitlementIfNeeded() async -> Bool {
        guard entitlementSyncPending else { return true }
        do {
            try await entitlementSync()
            syncTracker.clear()
            return true
        } catch {
            return false
        }
    }

    /// The server declined an entitled customer: its view is behind, so the next tap syncs again.
    func markEntitlementSyncPending() {
        syncTracker.markPending()
    }

    // MARK: - Session scope

    /// Account-derived state dies with the session. `signedIn` is re-armed on `.signedIn` because the
    /// boundary tells us the new session exists; the previous session's access is never inherited —
    /// the provider's link + refresh decides that, and until it lands the gate fails **open** (unknown
    /// is not a "no" when the thing at stake is a photo the user cannot take again).
    ///
    /// `.unconfigured` is preserved on purpose: it is not "no access", it is "this build cannot
    /// sell" (placeholder entitlement id / missing SDK key). Downgrading it to `.notEntitled` on a
    /// sign-in would re-enable the gate and lock the camera behind a paywall nobody can complete —
    /// exactly what rule G3 exists to prevent.
    func resetForSessionChange(_ event: SessionEvent) {
        isSignedIn = (event == .signedIn)
        isSessionResolved = true
        syncTracker.clear()
        // UNKNOWN, never a confirmed "no" (P1): the next Account's answer has not arrived, and holding
        // `.notEntitled` here is what paywalled a subscriber who switched accounts.
        if entitlement != .unconfigured {
            entitlement = unknownEntitlement
        }
        // The provider still holds the previous Account until the coordinator's clear lands.
        hasObservedEmptyLinkSinceSessionChange = false
    }
}

/// Whether the server may not know about a purchase yet. Set only by a purchase or restore that succeeded
/// in this session and by a 402 for a customer the app sees as entitled — never by the entitlement read at
/// launch or sign-in, so an ordinary subscriber is never held up by a sync.
@MainActor
final class EntitlementSyncTracker {
    static let shared = EntitlementSyncTracker()
    private(set) var isPending = false
    func markPending() { isPending = true }
    func clear() { isPending = false }
}

/// The camera is free: its shutter never asks for the paywall. `CameraViewModel` still takes a gate,
/// so the app hands it this one, which reproduces the pre-gate behaviour (a ready camera captures, an
/// unready one ignores the press) and never changes.
@MainActor
final class FreeCameraGate: PremiumGateProviding {
    var gateUpdates: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }

    func captureOutcome(cameraReady: Bool) -> CaptureGateOutcome {
        cameraReady ? .capture : .unchanged
    }
}
