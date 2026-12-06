import SwiftUI

/// The Library tab's segments. Pure, so which ones a given configuration shows is asserted without a
/// screen.
enum LibrarySegment: String, CaseIterable, Identifiable {
    case saved, created, shots

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: return "Saved"
        case .created: return "Created"
        case .shots: return "Shots"
        }
    }

    /// Created follows the extraction flag. Saved is always there: a guest keeps saves on the device, so
    /// the remote account flag does not hide it. Shots is the device's own gallery.
    static func visible(extractEnabled: Bool, accountEnabled: Bool) -> [LibrarySegment] {
        allCases.filter { segment in
            switch segment {
            case .saved: return true
            case .created: return extractEnabled
            case .shots: return true
            }
        }
    }

    /// The segment to show for a requested one: a hidden segment falls back to the first visible one.
    static func resolved(
        _ requested: LibrarySegment,
        extractEnabled: Bool,
        accountEnabled: Bool
    ) -> LibrarySegment {
        let shown = visible(extractEnabled: extractEnabled, accountEnabled: accountEnabled)
        return shown.contains(requested) ? requested : (shown.first ?? .shots)
    }
}

/// The Library tab: what the user keeps — saved poses, poses they created, photos they shot. Each
/// segment is the screen that already owned that list, embedded without its own header.
struct LibraryScreen: View {
    @StateObject var posesModel: PosesViewModel
    var galleryStore: any GalleryStoring
    @Binding var segment: LibrarySegment
    var onTryPose: (CameraPoseRequest) -> Void = { _ in }
    var onOpenCamera: () -> Void = {}
    var onAddPose: () -> Void = {}
    var resumePose: CameraPoseRequest?
    var onResumeHandled: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var session = SessionPresenceModel()

    private var shown: [LibrarySegment] {
        LibrarySegment.visible(
            extractEnabled: AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled),
            accountEnabled: AppConfig.shared.isAccountFeatureEnabled
        )
    }

    private var current: LibrarySegment {
        LibrarySegment.resolved(
            segment,
            extractEnabled: AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled),
            accountEnabled: AppConfig.shared.isAccountFeatureEnabled
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Library")
                .font(AP.Font.display)
                .foregroundStyle(AP.Color.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AP.Space.space16)
                .padding(.top, AP.Space.space8)
                .padding(.bottom, AP.Space.space12)
                .accessibilityAddTraits(.isHeader)

            segmentControl

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AP.Color.background)
        .neoHiddenNavigationBar()
        .task { session.start() }
        .modifier(APResumedDetail(model: posesModel, resumePose: resumePose, onResumeHandled: onResumeHandled, onTryPose: onTryPose))
    }

    @ViewBuilder private var content: some View {
        switch current {
        case .saved:
            SavedPosesScreen(model: posesModel, onTryPose: onTryPose, showsHeader: false)
        case .created where session.isResolved && !session.isSignedIn:
            createdSignedOut
        case .created:
            JobsScreen(
                posesModel: posesModel,
                initialTab: .finish,
                onTryPose: onTryPose,
                showsHeader: false
            )
        case .shots:
            GalleryScreen(
                model: GalleryViewModel(store: galleryStore),
                onOpenCamera: onOpenCamera,
                onAddPose: onAddPose,
                showsTitleBar: false
            )
        }
    }

    private var createdSignedOut: some View {
        VStack(spacing: AP.Space.space12) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(AP.Color.secondaryText)
                .accessibilityHidden(true)
            Text(CreateHomeCopy.signedOutPoses)
                .font(AP.Font.supporting)
                .foregroundStyle(AP.Color.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AP.Space.space16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.created.signedOut")
    }

    private var segmentControl: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 0) { segmentButtons }
            } else {
                HStack(spacing: 0) { segmentButtons }
            }
        }
        .padding(AP.Space.space4)
        .background(
            RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous)
                .fill(AP.Color.controlFill)
        )
        .padding(.horizontal, AP.Space.space16)
        .padding(.bottom, AP.Space.space12)
    }

    @ViewBuilder private var segmentButtons: some View {
        ForEach(shown) { candidate in
            segmentButton(candidate)
        }
    }

    private func segmentButton(_ candidate: LibrarySegment) -> some View {
        let isSelected = current == candidate
        return Button { segment = candidate } label: {
            Text(candidate.title)
                .font(AP.Font.heading)
                .foregroundStyle(isSelected ? AP.Color.selectedForeground : AP.Color.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: AP.HitTarget.minimum)
                .background(
                    RoundedRectangle(cornerRadius: AP.Radius.radius16 - AP.Space.space4, style: .continuous)
                        .fill(isSelected ? AP.Color.selectedBackground : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("library.segment.\(candidate.rawValue)")
    }
}
