import Kingfisher
import SwiftUI

/// What the Create home shows for the jobs it can see. Pure, so the five distinct situations
/// (loading, failed, offline over cached rows, nothing yet, rows) are asserted without a screen.
enum CreateHomeState: Equatable {
    case loading
    case failed(String)
    case empty
    /// Resolved session with no account: there is nothing to load, so no skeleton.
    case signedOut
    case content

    static func resolve(
        loadState: JobsLoadState,
        hasRows: Bool,
        isSessionResolved: Bool = false,
        isSignedIn: Bool = false
    ) -> CreateHomeState {
        if hasRows { return .content }
        if isSessionResolved && !isSignedIn { return .signedOut }
        switch loadState {
        case .idle, .loading: return .loading
        case .failed(let message): return .failed(message)
        case .loaded: return .empty
        }
    }

    /// Rows that belong in the Processing strip: still running, or failed (Retry lives there).
    static func processingRows(inProgress: [JobRow], finished: [JobRow]) -> [JobRow] {
        inProgress + finished.filter { $0.status == .failed }
    }

    /// Finished poses for the "Your poses" grid.
    static func poseRows(finished: [JobRow]) -> [JobRow] {
        finished.filter { $0.status == .succeeded && $0.poseId != nil }
    }
}

enum CreateHomeCopy {
    static let title = "Create"
    static let heroTitle = "Turn any photo into a pose"
    static let premiumTag = "Premium"
    static let choosePhoto = "Choose photo"
    static let processing = "Processing"
    static let yourPoses = "Your poses"
    static let emptyPoses = "Poses you create appear here"
    static let signedOutPoses = "Sign in to see the poses you create"
    static let exploreLead = "Or start from ready-made poses · "
    static let exploreLink = "Explore"
    static let useInCamera = "Use in camera"
    static let loadFailedTitle = "Couldn't load your poses"
}

/// The Create tab's home: turn a photo into a pose, watch what is processing, reuse what is done.
struct CreateHomeScreen: View {
    @StateObject var posesModel: PosesViewModel
    @ObservedObject var jobsService: JobsService = ServiceLocator.jobsService
    @StateObject private var session = SessionPresenceModel()
    var onTryPose: (CameraPoseRequest) -> Void = { _ in }
    /// The grid card's camera button: opens the camera without a detail to come back to.
    var onUseInCamera: (CameraPoseRequest) -> Void = { _ in }
    /// "Explore →": the root selects the Explore tab.
    var onBrowseExplore: () -> Void = {}
    /// The detail the camera was opened from, handed back once after it closes.
    var resumePose: CameraPoseRequest?
    var onResumeHandled: () -> Void = {}
    /// The Gallery `+` asks for Add pose; a counter so repeats are new values.
    var addPoseRequest: Int = 0

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.createPoseGate) private var createPoseGate
    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingSignIn: SignInIntent?
    @State private var showsAddPose = false
    @State private var addPoseGate = APAddPoseGate()
    @State private var detailedPose: NativePose?
    @State private var openingPoseId: String?
    @State private var actionMessage: String?

    private var processingRows: [JobRow] {
        CreateHomeState.processingRows(inProgress: jobsService.inProgress, finished: jobsService.finished)
    }

    private var poseRows: [JobRow] {
        CreateHomeState.poseRows(finished: jobsService.finished)
    }

    private var state: CreateHomeState {
        CreateHomeState.resolve(
            loadState: jobsService.loadState,
            hasRows: !processingRows.isEmpty || !poseRows.isEmpty,
            isSessionResolved: session.isResolved,
            isSignedIn: session.isSignedIn
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AP.Space.space24) {
                Text(CreateHomeCopy.title)
                    .font(AP.Font.display)
                    .foregroundStyle(AP.Color.primaryText)
                    .accessibilityAddTraits(.isHeader)

                hero

                if jobsService.isOffline {
                    APOfflineBanner(message: JobsCopy.offlineBanner, retry: nil)
                        .accessibilityIdentifier("create.offlineBanner")
                }

                if !processingRows.isEmpty {
                    processingStrip
                }

                posesSection
            }
            .padding(.horizontal, AP.Space.space16)
            .padding(.top, AP.Space.space8)
            .padding(.bottom, NeoDockTabBar.scrollClearance)
        }
        .refreshable { await jobsService.refresh() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AP.Color.background)
        .neoHiddenNavigationBar()
        .task {
            session.start()
            await jobsService.refresh()
        }
        .onAppear { jobsService.startPolling() }
        .onDisappear { jobsService.stopPolling() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await jobsService.refresh() } }
        }
        .onChange(of: session.isResolved) { resolved in
            guard resolved, let step = addPoseGate.sessionRead(isSignedIn: session.isSignedIn) else { return }
            applyAddPoseStep(step)
        }
        .onChange(of: addPoseRequest) { _ in openAddPose() }
        .signInPrompt($pendingSignIn) { intent in
            Task {
                await jobsService.refresh()
                if intent == .addPose { showsAddPose = true }
            }
        }
        .apSnackbar(actionMessage, tone: .error) { actionMessage = nil }
        .background(destinations)
        .modifier(APResumedDetail(model: posesModel, resumePose: resumePose, onResumeHandled: onResumeHandled, onTryPose: onTryPose))
    }

    // MARK: - Hero

    private var heroTitle: some View {
        Text(CreateHomeCopy.heroTitle)
            .font(AP.Font.heading)
            .foregroundStyle(AP.Color.primaryText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: AP.Space.space12) {
            CreateHeroIllustration()
                .accessibilityHidden(true)

            // At accessibility sizes the tag drops under the title instead of squeezing the title.
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: AP.Space.space8) { heroTitle; APPremiumTag() }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: AP.Space.space12) { heroTitle; APPremiumTag() }
                }
            }

            Button(action: openAddPose) {
                Label(CreateHomeCopy.choosePhoto, systemImage: "photo")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(APPrimaryButtonStyle())
            .accessibilityIdentifier("create.choosePhoto")
        }
        .padding(AP.Space.space12)
        .background(
            RoundedRectangle(cornerRadius: AP.Radius.radius24, style: .continuous)
                .fill(AP.Color.surface)
        )
        .apElevation(.e1, cornerRadius: AP.Radius.radius24)
    }

    // MARK: - Processing

    private var processingStrip: some View {
        VStack(alignment: .leading, spacing: AP.Space.space12) {
            sectionTitle(CreateHomeCopy.processing)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: AP.Space.space12) {
                    ForEach(processingRows) { row in
                        JobRowView(
                            row: row,
                            waitingForConnection: jobsService.isOffline,
                            onAction: handleRowAction
                        )
                        .frame(width: 280)
                    }
                }
                .padding(.bottom, AP.Space.space4)
            }
        }
        .accessibilityIdentifier("create.processing")
    }

    // MARK: - Your poses

    private var posesSection: some View {
        VStack(alignment: .leading, spacing: AP.Space.space12) {
            sectionTitle(CreateHomeCopy.yourPoses)
            switch state {
            case .loading:
                APSkeletonBar(height: 160)
                    .accessibilityIdentifier("create.loading")
            case .failed(let message):
                APErrorStateView(
                    title: CreateHomeCopy.loadFailedTitle,
                    message: message,
                    retry: { Task { await jobsService.refresh() } },
                    style: .plain,
                    expandsVertically: false,
                    actionIdentifier: "create.retry"
                )
            case .empty:
                emptyPoses
                exploreRow
            case .signedOut:
                emptyPoses(CreateHomeCopy.signedOutPoses)
                exploreRow
            case .content:
                if poseRows.isEmpty {
                    emptyPoses
                } else {
                    poseGrid
                }
            }
        }
    }

    private var emptyPoses: some View { emptyPoses(CreateHomeCopy.emptyPoses) }

    private func emptyPoses(_ message: String) -> some View {
        VStack(spacing: AP.Space.space12) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(AP.Color.secondaryText)
                .accessibilityHidden(true)
            Text(message)
                .font(AP.Font.supporting)
                .foregroundStyle(AP.Color.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AP.Space.space32)
        .background(
            RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous)
                .fill(AP.Color.secondaryBackground)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("create.empty")
    }

    private var exploreRow: some View {
        Button(action: onBrowseExplore) {
            HStack(spacing: AP.Space.space8) {
                (Text(CreateHomeCopy.exploreLead).foregroundColor(AP.Color.secondaryText)
                    + Text(CreateHomeCopy.exploreLink).bold().foregroundColor(AP.Color.accentText))
                    .font(AP.Font.supporting)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right")
                    .foregroundStyle(AP.Color.accentText)
                    .accessibilityHidden(true)
            }
            .padding(AP.Space.space16)
            .background(
                RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous)
                    .fill(AP.Color.surface)
            )
            .apElevation(.e1, cornerRadius: AP.Radius.radius16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start from ready-made poses. Explore")
        .accessibilityIdentifier("create.explore")
    }

    private var poseGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: AP.Space.space12),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
        return LazyVGrid(columns: columns, spacing: AP.Space.space12) {
            ForEach(poseRows) { row in
                CreatedPoseCard(
                    row: row,
                    isOpening: openingPoseId == row.jobId,
                    onOpen: { openDetail(row) },
                    onUseInCamera: { useInCamera(row) }
                )
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(AP.Font.heading)
            .foregroundStyle(AP.Color.primaryText)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Routing

    private var destinations: some View {
        Group {
            NavigationLink(
                destination: AddPoseScreen(posesModel: posesModel, onTryPose: onTryPose),
                isActive: Binding(
                    get: { showsAddPose },
                    set: { presented in
                        if !presented && showsAddPose {
                            showsAddPose = false
                            Task { await jobsService.refresh() }
                        }
                    }
                )
            ) { EmptyView() }
            .hidden()

            if let detailedPose {
                NavigationLink(
                    destination: PoseDetailScreen(
                        pose: detailedPose,
                        model: posesModel,
                        onTryPose: onTryPose,
                        isPrivate: true
                    ),
                    isActive: Binding(
                        get: { true },
                        set: { if !$0 { self.detailedPose = nil } }
                    )
                ) { EmptyView() }
                .hidden()
            }
        }
    }

    private func openAddPose() {
        guard AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled) else { return }
        applyAddPoseStep(addPoseGate.request(isResolved: session.isResolved, isSignedIn: session.isSignedIn))
    }

    private func applyAddPoseStep(_ step: APAddPoseGate.Step) {
        switch step {
        case .open: showsAddPose = true
        case .askSignIn: pendingSignIn = .addPose
        case .waitForSession: break
        }
    }

    private func handleRowAction(_ row: JobRow) {
        guard row.action == .retry,
              AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled) else { return }
        Task {
            _ = await createPoseGate.syncEntitlementIfNeeded()
            do {
                try await jobsService.retry(id: row.jobId)
            } catch JobsError.premiumRequired {
                if createPoseGate.handleServerDecline() == .activating {
                    actionMessage = PremiumRequiredResponse.activatingMessage
                }
            } catch {
                actionMessage = error.localizedDescription
            }
        }
    }

    /// Loads the finished pose's guide, then hands it to `use`. One fetch path for the card tap (detail)
    /// and the camera button.
    private func loadPose(_ row: JobRow, then use: @escaping (NativePose) -> Void) {
        guard let poseId = row.poseId, openingPoseId == nil else { return }
        openingPoseId = row.jobId
        Task {
            defer { openingPoseId = nil }
            do {
                let guide = try await jobsService.getGuide(id: poseId)
                use(GuidePoseMapper.map(guide, baseURL: AppConfig.shared.SERVER_BASE_URL))
            } catch {
                actionMessage = error.localizedDescription
            }
        }
    }

    private func openDetail(_ row: JobRow) {
        loadPose(row) { detailedPose = $0 }
    }

    private func useInCamera(_ row: JobRow) {
        loadPose(row) { onUseInCamera(CameraPoseRequest(pose: $0, isPrivate: true)) }
    }
}

// MARK: - Pieces

/// "Premium" tag: tells the user before the tap that creating a pose is a Premium feature.
struct APPremiumTag: View {
    var body: some View {
        Text(CreateHomeCopy.premiumTag)
            .font(AP.Font.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(AP.Color.primaryText)
            .padding(.horizontal, AP.Space.space12)
            .padding(.vertical, AP.Space.space4)
            .background(Capsule(style: .continuous).fill(AP.Color.controlFill))
            .accessibilityLabel("Premium feature")
            .accessibilityIdentifier("premium.tag")
    }
}

/// The promise in one picture: a real photo from the catalogue ("Pose Compilation 13 - Block Side-Sit"),
/// then the same photo with its outline, as the camera draws a guide. Both ship in the app, so the
/// hero needs no network call.
private struct CreateHeroIllustration: View {
    private static let tileHeight: CGFloat = 96

    var body: some View {
        HStack(spacing: AP.Space.space12) {
            tile(outlined: false)
            Image(systemName: "arrow.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AP.Color.accentText)
                .frame(width: 32, height: 32)
                .background(Circle().fill(AP.Color.selectedBackground))
            tile(outlined: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func tile(outlined: Bool) -> some View {
        ZStack {
            Image("CreateHeroPhoto").resizable().scaledToFill()
            if outlined {
                Image("CreateHeroOutline").resizable().scaledToFill()
            }
        }
        .frame(width: Self.tileHeight * 3 / 4, height: Self.tileHeight)
        .clipShape(RoundedRectangle(cornerRadius: AP.Radius.radius8, style: .continuous))
    }
}

/// One finished pose: its thumbnail, its name and the round "Use in camera" button.
private struct CreatedPoseCard: View {
    let row: JobRow
    let isOpening: Bool
    let onOpen: () -> Void
    let onUseInCamera: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AP.Space.space8) {
            // The camera button rides the picture's corner; the name sits under the picture, one line.
            ZStack(alignment: .bottomTrailing) {
                Button(action: onOpen) { thumbnail }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.name)
                    .accessibilityIdentifier("create.pose.\(row.jobId)")

                Button(action: onUseInCamera) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AP.Color.onAccent)
                        .frame(width: AP.HitTarget.minimum, height: AP.HitTarget.minimum)
                        .background(Circle().fill(AP.Color.accent))
                }
                .buttonStyle(.plain)
                .padding(AP.Space.space8)
                .accessibilityLabel("\(CreateHomeCopy.useInCamera): \(row.name)")
                .accessibilityIdentifier("create.useInCamera.\(row.jobId)")
            }
            Text(row.name)
                .font(AP.Font.supporting)
                .foregroundStyle(AP.Color.primaryText)
                .lineLimit(1)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(isOpening ? 0.6 : 1)
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous)
            .fill(AP.Color.controlFill)
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                Group {
                    if let url = row.thumbnailUrl.flatMap(URL.init(string:)) {
                        KFImage(url).resizable().scaledToFill()
                    } else {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 36))
                            .foregroundStyle(AP.Color.secondaryText)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous))
    }
}

/// Pushes the pose detail the camera was opened from, once, when a tab's stack is rebuilt after the
/// camera closes (the same hand-back `PosesScreen` runs). A private detail stays private.
struct APResumedDetail: ViewModifier {
    @ObservedObject var model: PosesViewModel
    let resumePose: CameraPoseRequest?
    let onResumeHandled: () -> Void
    var onTryPose: (CameraPoseRequest) -> Void
    @State private var resumed: CameraPoseRequest?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard resumed == nil, let resumePose else { return }
                resumed = resumePose
                onResumeHandled()
            }
            .background(
                Group {
                    if let resumed {
                        NavigationLink(
                            destination: PoseDetailScreen(
                                pose: resumed.pose,
                                model: model,
                                onTryPose: onTryPose,
                                isPrivate: resumed.isPrivate
                            ),
                            isActive: Binding(
                                get: { self.resumed != nil },
                                set: { if !$0 { self.resumed = nil } }
                            )
                        ) { EmptyView() }
                        .hidden()
                    }
                }
            )
    }
}
