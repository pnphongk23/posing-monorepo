import SwiftUI

/// The destination a finished job pushes. It is on screen from the tap: the job's own name over a
/// loading state while the guide is fetched, a retryable error if that fails, and the shared pose
/// detail once it lands.
struct JobPoseDetailLoader: View {
    @ObservedObject var presenter: JobDetailPresenter
    @ObservedObject var posesModel: PosesViewModel
    var onTryPose: (CameraPoseRequest) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let route = presenter.route {
            switch route.state {
            case .loaded(let pose):
                PoseDetailScreen(pose: pose, model: posesModel, onTryPose: onTryPose, isPrivate: true)
            case .loading:
                placeholder(route) {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Loading pose")
                        .accessibilityIdentifier("jobPoseDetail.loading")
                }
            case .failed(let message):
                placeholder(route) {
                    APErrorStateView(
                        title: JobDetailCopy.failureTitle(for: message),
                        message: message,
                        retryTitle: "Try again",
                        retry: { presenter.retry() },
                        style: .plain,
                        actionIdentifier: "jobPoseDetail.retry"
                    )
                }
            }
        } else {
            // Popped: the route is already cleared and the screen is leaving.
            Color.clear
        }
    }

    private func placeholder<Content: View>(_ route: JobDetailRoute, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            APPageHeader(title: route.name, backIdentifier: "poseDetail.back", onBack: { dismiss() })
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AP.Color.background)
        .neoHiddenNavigationBar()
    }
}
