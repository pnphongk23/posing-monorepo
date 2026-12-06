import SwiftUI

/// One image size a pose is drawn at somewhere in the app, in the image cache's own terms.
struct PoseOfflineImageTarget: Equatable {
    let url: URL
    let points: CGSize
    let contentMode: ContentMode
}

/// Makes "opened once online" mean "usable offline": the hero, camera overlay and viewer sizes.
@MainActor
enum PoseOfflinePrefetch {
    static func targets(for pose: NativePose) -> [PoseOfflineImageTarget] {
        []
    }

    static func isReady(_ pose: NativePose) -> Bool {
        false
    }

    static func prefetch(
        _ pose: NativePose,
        load: (PoseOfflineImageTarget) async -> Void = { _ in }
    ) async {}
}
