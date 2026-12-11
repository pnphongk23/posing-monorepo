import Combine
import SwiftUI

/// The app root's "show the Poses catalogue" action, handed to screens that are not the Poses root
/// itself (the Saved empty panel's Browse, TC-SAV-004).
///
/// `nil` outside the app root — a preview, or a test that mounts one screen alone — so such a surface
/// keeps its own dismiss instead of doing nothing.
///
/// `@unchecked Sendable` on purpose: the box only holds the root's routing closure, and it is only ever
/// called from the main actor (a Button action), which is the actor that owns the state it writes. The
/// environment needs the conformance for its `defaultValue`.
struct APBrowsePosesAction: @unchecked Sendable {
    private let perform: () -> Void

    init(_ perform: @escaping () -> Void) { self.perform = perform }

    func callAsFunction() { perform() }
}

private struct APBrowsePosesKey: EnvironmentKey {
    static let defaultValue: APBrowsePosesAction? = nil
}

extension EnvironmentValues {
    /// What "Browse poses" does when a surface offers it: select the Poses tab and land at its root.
    var apBrowsePoses: APBrowsePosesAction? {
        get { self[APBrowsePosesKey.self] }
        set { self[APBrowsePosesKey.self] = newValue }
    }
}

/// What "Browse poses" has to do to app routing. Pure, so what the button promises is assertable
/// without a screen.
///
/// Saved is pushed from Settings (the Account tab root, or Explore's "…" menu), so dismissing one screen lands
/// on Settings or on the menu's host rather than on the catalogue. Selecting the tab pops nothing (it is
/// already selected) and a view-link stack has no `NavigationPath` to clear, so the tab is selected here and its navigation
/// container is popped to its root in one step (`APPushedStack`).
enum APBrowsePosesRule {
    /// The action the empty panel's Browse runs: the app root's action when there is one, otherwise the
    /// caller's own dismiss, so a surface mounted outside the app still closes instead of doing nothing.
    static func browse(action: APBrowsePosesAction?, fallback: @escaping () -> Void) -> () -> Void {
        guard let action else { return fallback }
        return { action() }
    }
}

/// Pops the navigation container that is on screen back to its root — the mechanism `APBrowsePosesRule`
/// describes. The container is a `UINavigationController`, so one call reaches the root from any depth.
@MainActor
enum APPushedStack {
    static func popToRoot(in window: UIWindow?) -> Bool {
        guard let navigation = window.flatMap({ findNavigationController(in: $0.rootViewController) }) else {
            return false
        }
        return navigation.popToRootViewController(animated: true) != nil
            || navigation.viewControllers.count <= 1
    }

    private static func findNavigationController(in controller: UIViewController?) -> UINavigationController? {
        guard let controller else { return nil }
        if let navigation = controller as? UINavigationController { return navigation }
        if let presented = controller.presentedViewController,
           let found = findNavigationController(in: presented) {
            return found
        }
        for child in controller.children {
            if let found = findNavigationController(in: child) { return found }
        }
        return nil
    }
}

struct AppFeatureRoot: View {
    let poseService: any PoseServing
    var bookmarkService: (any PoseBookmarkServing)?
    var galleryStore: any GalleryStoring
    var cameraGuide: Binding<NativePose?>
    @State private var tab: AppTab = AppTabRouting.launchTab(extractEnabled: AppConfig.shared.isExtractPoseEnabled)
    /// Which tab the camera returns to, and which one re-pushes the pose detail it was opened from.
    /// Kept here (not in `CameraEntry`) because the camera does not know which tab opened it.
    @State private var cameraReturn = APCameraReturn(
        launchTab: AppTabRouting.launchTab(extractEnabled: AppConfig.shared.isExtractPoseEnabled)
    )
    /// The Library segment on screen; the camera's gallery thumbnail sets it to Shots before switching.
    @State private var librarySegment: LibrarySegment = .saved
    /// Mirrors the remote extraction flag so the dock shows or hides Create when the config lands.
    @State private var extractEnabled = AppConfig.shared.isExtractPoseEnabled
    @State private var pendingGuide: NativePose?
    /// Set by `PosesScreen` while its in-place Search overlay is up. Search is not a tab, so the
    /// dock must render with no active pill (`reference/search-blank.png`), unlike the Poses list.
    @State private var isSearchPresented = false
    /// FEAT-011: the capture gate's live inputs. One instance for the app, so the camera and any
    /// other entry point read the same entitlement (and the same session-scoped reset).
    @StateObject private var premiumGate = PremiumGateModel()
    private let freeCameraGate = FreeCameraGate()
    /// One presenter for the paywall: the camera asks for it, the root shows it. No event bus. The
    /// state is a small pure model (`PaywallPresentation`), so "one sheet, dismissed once" is tested
    /// without a sheet.
    @State private var paywall = PaywallPresentation()
    /// A guest's first purchase ends in a one-time invitation that lives on the paywall: the cover stays
    /// up while it can still appear, and the paywall closes it once it is answered.
    @ObservedObject private var postPurchaseInvite = PostPurchaseInvite.shared
    /// BUG-261029-04: the pose the camera falls back to when the entry point chose none. Session-scoped,
    /// so an Account switch drops the previous Account's reference instead of opening the next
    /// Account's camera on someone else's pose.
    @StateObject private var lastPose = CameraLastPoseModel()
    /// BUG-261029-05: where the camera was opened from, so its Close control can land back on the pose
    /// detail instead of the catalogue.
    @State private var cameraEntry: CameraEntry = .home
    @State private var paywallTrigger: PaywallTrigger = .createPose
    /// The detail the Poses tab has to re-push the moment its stack is rebuilt (one-shot).
    @State private var posesResume = PosesResumeSlot()
    /// The Gallery `+` has no destination of its own: it asks the Poses tab to open Add pose, the same
    /// flow the Poses header `+` runs. Latched rather than delivered straight through, because the
    /// Poses tab (and the `onChange` watching this signal) is rebuilt when the tab changes.
    @State private var addPoseRequest = APAddPoseRequest()
    /// F7: the appearance preference lives in Settings now; the root is the one place that applies it.
    @ObservedObject private var appearance = APAppearanceStore.shared

    init(
        poseService: any PoseServing,
        bookmarkService: (any PoseBookmarkServing)? = nil,
        galleryStore: any GalleryStoring,
        cameraGuide: Binding<NativePose?> = .constant(nil)
    ) {
        self.poseService = poseService
        self.bookmarkService = bookmarkService
        self.galleryStore = galleryStore
        self.cameraGuide = cameraGuide
    }

    var body: some View {
        screenContent
            .environment(\.apBrowsePoses, APBrowsePosesAction { showPosesCatalogue() })
            // Create pose is the paid action: Add pose asks here before it uploads.
            .environment(\.createPoseGate, CreatePoseGate(
                needsPaywall: { premiumGate.createPoseNeedsPaywall },
                needsPaywallAfterSettling: { await premiumGate.createPoseNeedsPaywallAfterSettling() },
                isEntitled: { premiumGate.entitlement == .entitled },
                syncEntitlementIfNeeded: { await premiumGate.syncEntitlementIfNeeded() },
                markEntitlementSyncPending: { premiumGate.markEntitlementSyncPending() },
                showPaywall: {
                    paywallTrigger = .createPose
                    paywall.send(.createPoseRequested)
                },
                showPaywallForServerDecline: {
                    paywallTrigger = .createPoseServerDecline
                    paywall.send(.createPoseRequested)
                }
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AIPoseColor.background.ignoresSafeArea())
            .onAppear {
                premiumGate.start()
                // The remote config can turn the paywall on after launch (the flag is applied when it
                // arrives), so the first screen kicks the same read the launch path does. The holder
                // de-duplicates, and a build whose kill switch stays off never asks the store.
                if AppConfig.shared.isPaywallEnabled {
                    OfferingPrefetcher.shared.prefetch(using: RevenueCatAdapter.shared)
                }
            }
            // The paywall can be requested from any paid trigger; the cover owns dismissal, and
            // dismissing it changes nothing, so no access is granted on the way out.
            .paywallCover(isPresented: paywallSheetBinding, trigger: paywallTrigger)
            // A purchase or a restore that lands while the sheet is open closes it exactly once. The
            // press that opened it is never re-fired: the user is back on the camera, nothing more.
            .onChange(of: premiumGate.entitlement) { _ in settlePaywall() }
            .onChange(of: premiumGate.isSignedIn) { _ in settlePaywall() }
            .onChange(of: postPurchaseInvite.holdsPaywallOpen) { _ in settlePaywall() }
            .preferredColorScheme(appearance.appearance.colorScheme)
            .onReceive(NotificationCenter.default.publisher(for: AppConfig.extractPoseDidChange).receive(on: DispatchQueue.main)) { _ in
                extractEnabled = AppConfig.shared.isExtractPoseEnabled
                tab = AppTabRouting.resolved(tab, extractEnabled: extractEnabled)
                cameraReturn.extractionFlagChanged(extractEnabled: extractEnabled)
            }
            .onChange(of: tab) { newTab in
                cameraReturn.tabChanged(to: newTab)
                if newTab != .camera {
                    pendingGuide = nil
                    // Leaving the camera by any route other than its Close control (the gallery
                    // thumbnail, the dock) drops the return target: only Close replays it, and it has
                    // already recorded it before switching tabs.
                    cameraEntry = .home
                }
                if newTab != .explore { isSearchPresented = false }
            }
    }

    /// Kept out of `body` on purpose: `Group { switch … }` makes the compiler fall back to
    /// SwiftUI's `TableColumnBuilder` overload of `Group.init` and the file stops type-checking.
    @ViewBuilder
    private var screenContent: some View {
        switch tab {
        case .create:
            RootNavigation {
                tabRoot {
                    CreateHomeScreen(
                        posesModel: PosesViewModel(
                            service: poseService,
                            bookmarkService: bookmarkService,
                            boundary: ServiceLocator.sessionBoundary
                        ),
                        onTryPose: { openCamera(with: $0) },
                        onUseInCamera: { openCamera(with: $0, from: .card) },
                        onBrowseExplore: { tab = .explore },
                        resumePose: cameraReturn.resumePose(for: .create, slot: posesResume),
                        onResumeHandled: { posesResume.consume() },
                        addPoseRequest: addPoseRequest.signal
                    )
                    // A request taken in another tab is delivered once this rebuilt screen is on
                    // screen (see `APAddPoseRequest`).
                    .modifier(APAddPoseDelivery(request: $addPoseRequest))
                }
            }
        case .library:
            RootNavigation {
                tabRoot {
                    LibraryScreen(
                        posesModel: PosesViewModel(
                            service: poseService,
                            bookmarkService: bookmarkService,
                            boundary: ServiceLocator.sessionBoundary
                        ),
                        galleryStore: galleryStore,
                        segment: $librarySegment,
                        onTryPose: { openCamera(with: $0) },
                        // The Shots empty state's only way out is the camera.
                        onOpenCamera: { tab = .camera },
                        // The photo detail's Add pose runs the Create flow.
                        onAddPose: {
                            addPoseRequest.ask()
                            tab = .create
                        },
                        resumePose: cameraReturn.resumePose(for: .library, slot: posesResume),
                        onResumeHandled: { posesResume.consume() }
                    )
                }
            }
        case .explore:
            RootNavigation {
                tabRoot {
                    PosesScreen(
                        // The Account can change under this screen (Settings → Account, delete
                        // account), so the model follows the session boundary and drops the previous
                        // Account's saved state instead of showing it to the next one.
                        model: PosesViewModel(
                            service: poseService,
                            bookmarkService: bookmarkService,
                            boundary: ServiceLocator.sessionBoundary
                        ),
                        onTryPose: { openCamera(with: $0) },
                        onSearchVisibilityChange: { isSearchPresented = $0 },
                        resumePose: cameraReturn.resumePose(for: .explore, slot: posesResume),
                        onResumeHandled: { posesResume.consume() }
                    )
                }
            }
        case .account:
            RootNavigation {
                tabRoot {
                    // The Settings hub is the Account tab's root: no Back, the dock stays. Saved and
                    // Account push from it and pop back to it.
                    SettingsScreen(
                        posesModel: PosesViewModel(
                            service: poseService,
                            bookmarkService: bookmarkService,
                            boundary: ServiceLocator.sessionBoundary
                        ),
                        onTryPose: { openCamera(with: $0) },
                        resumePose: cameraReturn.resumePose(for: .account, slot: posesResume),
                        onResumeHandled: { posesResume.consume() }
                    )
                }
            }
        case .camera:
            RootNavigation {
                CameraScreen(
                    guide: Binding(
                        // An explicitly chosen pose always wins; the remembered one is only the
                        // fallback for an entry point that chose nothing (BUG-261029-04).
                        get: {
                            CameraGuidePolicy.openingGuide(
                                explicit: pendingGuide ?? cameraGuide.wrappedValue,
                                remembered: lastPose.remembered
                            )
                        },
                        set: { newGuide in
                            pendingGuide = newGuide
                            cameraGuide.wrappedValue = newGuide
                            // A pose chosen inside the camera is a pose the user used, so it becomes
                            // the one the dock entry opens with next time.
                            // The picker only lists catalogue poses, so a pick is never private.
                            if let newGuide { lastPose.remember(newGuide, isPrivate: false) }
                        }
                    ),
                    poseService: poseService,
                    onClose: closeCamera,
                    // The camera's gallery thumbnail: the photos live in the Library's Shots segment.
                    onOpenGallery: {
                        librarySegment = .shots
                        tab = .library
                    },
                    // The camera is free: the shutter never asks for the paywall. Premium gates Create pose.
                    premiumGate: freeCameraGate
                )
                // Reads the remembered pose while the screen comes up, and revalidates it on every
                // Home entry (deleted / unsaved since it was used): a dock entry opened before the
                // first read still ends up drawing the guide, or none on a first launch.
                .task {
                    await lastPose.cameraOpened(
                        explicitPoseChosen: (pendingGuide ?? cameraGuide.wrappedValue) != nil
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func tabRoot<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .bottom) {
            content()
            // Design B: the Search workspace is a full screen of its own, so the dock steps out of
            // the way while it is up (`03-search-idle` has no dock). Every other tab keeps it.
            if !isSearchPresented {
                NeoDockTabBar(
                    selection: $tab,
                    activeTab: tab,
                    tabs: AppTab.pillTabs(extractEnabled: extractEnabled)
                )
                    .transition(.opacity)
            }
        }
        // The dock floats at `bottom: 16pt + safe area`, anchored to the screen — not to the
        // keyboard, or it ends up floating in the middle of the results grid while the user types.
        // Search is the exception: it hides the dock and its state panels must stay above the
        // keyboard (`03-search-no-results`), so the keyboard inset is honoured there.
        .ignoresSafeArea(isSearchPresented ? [.container] : [.container, .keyboard], edges: .bottom)
    }

    /// "Use this pose" from a pose detail: the explicit pose wins over the remembered one, it becomes
    /// the remembered one, and closing the camera has to land back on that same detail — in the same
    /// lane, so a private (Jobs / Add pose) detail is restored as private.
    private func openCamera(with request: CameraPoseRequest, from source: CameraOpenSource = .detail) {
        if source == .detail { cameraReturn.openedFromDetail() }
        pendingGuide = request.pose
        cameraGuide.wrappedValue = request.pose
        lastPose.remember(request.pose, isPrivate: request.isPrivate)
        cameraEntry = source.entry(for: request)
        tab = .camera
    }

    /// The camera's Close control. Closing lands on the tab the camera was opened from; a pose-detail
    /// entry is re-pushed on that tab's stack, any other entry shows its root (BUG-261029-05).
    private func closeCamera() {
        let destination = cameraReturn.closed(extractEnabled: extractEnabled)
        posesResume.cameraClosed(after: cameraEntry)
        cameraEntry = .home
        pendingGuide = nil
        tab = destination
    }

    /// "Browse poses" (Saved's empty panel, TC-SAV-004): select Explore and pop its stack, so the tap
    /// lands on the catalogue instead of on a pushed screen.
    private func showPosesCatalogue() {
        tab = .explore
        APPushedStack.popToRoot(in: Self.keyWindow)
    }

    /// The window the tabs are drawn in. The pop needs the live container, not a scene descriptor.
    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    private var paywallSheetBinding: Binding<Bool> {
        Binding(
            get: { paywall.isPresented },
            // SwiftUI writes `false` when the user dismisses (swipe or the paywall's own close).
            set: { presented in if !presented { paywall.send(.userDismissed) } }
        )
    }

    private func settlePaywall() {
        // Premium arriving is not the end of a guest's first purchase while the invitation is pending.
        guard !postPurchaseInvite.holdsPaywallOpen else { return }
        paywall.send(.gateSettled(entitlement: premiumGate.entitlement))
    }
}

// MARK: - Add pose asked for from another tab

/// A request to open the Add pose flow, taken in one tab and run by the Poses tab.
///
/// The Poses tab — and with it `PosesScreen`'s `onChange(of: addPoseRequest)` — is rebuilt whenever the
/// selected tab changes, so a signal raised *before* the switch arrives as the new screen's initial
/// value and nothing fires: SwiftUI only reports a change, and a value that was never different is not
/// a change. The request is therefore latched here and the signal is raised on appearance, which is
/// the same consume-once shape `PosesResumeSlot` uses for the camera's return target.
struct APAddPoseRequest: Equatable {
    /// The signal `PosesScreen` watches; every delivery is a new value, so a second request fires again.
    private(set) var signal = 0
    /// A request arrived while the Poses tab was not on screen yet.
    private(set) var isPending = false

    /// The Gallery `+` was tapped.
    mutating func ask() {
        isPending = true
    }

    /// The Poses tab is on screen: hand the pending request over exactly once.
    /// - Returns: `true` when a request was delivered.
    @discardableResult
    mutating func deliver() -> Bool {
        guard isPending else { return false }
        isPending = false
        signal &+= 1
        return true
    }
}

/// Delivers a latched request the moment the receiving tab is on screen.
struct APAddPoseDelivery: ViewModifier {
    @Binding var request: APAddPoseRequest

    func body(content: Content) -> some View {
        content.onAppear { request.deliver() }
    }
}

// MARK: - The Add pose entry's session gate

/// The session gate every Add pose entry runs through: the Poses header `+`, the More menu row, the
/// Gallery header `+` and the Gallery detail's Add pose.
///
/// The Gallery entries hand their request to the Poses tab, which rebuilds `PosesScreen` — and with it
/// the `SessionPresenceModel` — so the request arrives before the session has been read back from
/// storage. Answering at that instant treats a signed-in user as signed out and shows the sign-in
/// prompt. A request that lands before the first read is therefore held, not answered: the prompt
/// only appears once the session is known, and a restored session opens the flow instead.
struct APAddPoseGate {
    enum Step: Equatable {
        /// The session is signed in: open the Add pose flow.
        case open
        /// The session is signed out: ask the user to sign in.
        case askSignIn
        /// The session has not been read yet: hold the request and show nothing.
        case waitForSession
    }

    /// The answer for the session state right now.
    static func step(isResolved: Bool, isSignedIn: Bool) -> Step {
        guard isResolved else { return .waitForSession }
        return isSignedIn ? .open : .askSignIn
    }

    /// `true` while a request waits for the first session read.
    private(set) var isHolding = false

    /// An Add pose entry was used.
    mutating func request(isResolved: Bool, isSignedIn: Bool) -> Step {
        let step = Self.step(isResolved: isResolved, isSignedIn: isSignedIn)
        isHolding = step == .waitForSession
        return step
    }

    /// The session was read: answer the held request now, exactly once.
    mutating func sessionRead(isSignedIn: Bool) -> Step? {
        guard isHolding else { return nil }
        isHolding = false
        return Self.step(isResolved: true, isSignedIn: isSignedIn)
    }
}
