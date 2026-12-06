import Kingfisher
import SwiftUI

/// The one line every offline surface uses for art that is not on the device yet, so it never
/// promises that something "will appear" in place of data that is already here.
enum OfflineCopy {
    static let availableWhenOnline = "Available when you're back online."
}

/// What counts as "the device cannot reach the server", shared by every offline surface so the private
/// detail, the camera outline and the photo viewer agree.
enum OfflineFailure {
    static func isConnectivity(_ error: URLError) -> Bool {
        error.code != .cancelled
    }

    /// An image-pipeline error: a transport failure underneath, or a cache-only load (the offline
    /// fixture) that found nothing.
    static func isConnectivity(_ error: Error) -> Bool {
        if let urlError = error as? URLError { return isConnectivity(urlError) }
        guard let kingfisher = error as? KingfisherError else { return false }
        switch kingfisher {
        case .responseError(reason: .URLSessionError(let underlying)):
            return (underlying as? URLError).map(isConnectivity) ?? false
        case .cacheError(reason: .imageNotExisting):
            return true
        default:
            return false
        }
    }
}

/// One image size a pose is drawn at somewhere in the app, in the image cache's own terms.
struct PoseOfflineImageTarget: Equatable {
    let url: URL
    let points: CGSize
    let contentMode: SwiftUI.ContentMode
}

/// Makes "opened once online" mean "usable offline": the hero, camera overlay and viewer sizes.
///
/// The image cache keys an entry by URL **and** processor, so the grid thumbnail of a pose does not
/// serve its detail, camera or viewer. Each target here is the exact processor one of those screens
/// draws with.
@MainActor
enum PoseOfflinePrefetch {
    static func targets(for pose: NativePose) -> [PoseOfflineImageTarget] {
        var targets: [PoseOfflineImageTarget] = []
        if let photo = pose.imageURL {
            targets.append(PoseOfflineImageTarget(url: photo, points: PoseDetailLayoutMetrics.heroArtworkPoints, contentMode: .fit))
            targets.append(PoseOfflineImageTarget(url: photo, points: FullScreenImageTarget.drawSize, contentMode: .fit))
        }
        // The camera overlay and the viewer's skeleton are drawn at the same size, so one entry serves both.
        if let guide = pose.guideURL {
            targets.append(PoseOfflineImageTarget(url: guide, points: FullScreenImageTarget.drawSize, contentMode: .fit))
        }
        return targets
    }

    private static func isCached(_ target: PoseOfflineImageTarget) -> Bool {
        AppImage.isCached(target.url, points: target.points, contentMode: target.contentMode)
    }

    static func isReady(_ pose: NativePose) -> Bool {
        targets(for: pose).allSatisfy(isCached)
    }

    /// Loads only the sizes that are missing; a pose opened before costs no request.
    static func prefetch(
        _ pose: NativePose,
        load: (PoseOfflineImageTarget) async -> Void = { target in
            _ = try? await AppImage.load(from: target.url, points: target.points, contentMode: target.contentMode)
        }
    ) async {
        for target in targets(for: pose) where !isCached(target) {
            if Task.isCancelled { return }
            await load(target)
        }
    }
}

/// Keeps a private (created) pose's art on the device, outside Caches, and puts it back into the image
/// cache when iOS has purged it. The signed-in Account is the only one whose copy exists: a session
/// change removes every Account's folder.
@MainActor
enum CreatedPoseOffline {
    private static let accountKey = "signed-in"
    private static let longEdge: CGFloat = 1600

    static let store = CreatedPoseArtStore(
        rootDirectory: CreatedPoseArtStore.rootDirectory(accountId: accountKey, base: CreatedPoseArtStore.defaultBase)
    )

    static func keep(_ pose: NativePose) {
        restore(pose)
        Task {
            await PoseOfflinePrefetch.prefetch(pose)
            await persist(pose)
        }
    }

    /// Re-seeds the image cache entries a screen is about to draw from the durable copy.
    static func restore(_ pose: NativePose) {
        for target in PoseOfflinePrefetch.targets(for: pose)
        where !AppImage.isCached(target.url, points: target.points, contentMode: target.contentMode) {
            let kind: CreatedPoseArtStore.Kind = target.url == pose.guideURL ? .overlay : .hero
            guard let data = store.read(kind: kind, poseId: pose.id), let image = UIImage(data: data) else { continue }
            ImageCache.default.store(
                image,
                forKey: target.url.cacheKey,
                processorIdentifier: AppImage.downsample(points: target.points, contentMode: target.contentMode).identifier
            )
        }
    }

    private static func persist(_ pose: NativePose) async {
        let art: [(URL?, CreatedPoseArtStore.Kind)] = [(pose.imageURL, .hero), (pose.guideURL, .overlay)]
        for (url, kind) in art {
            guard let url, store.read(kind: kind, poseId: pose.id) == nil,
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let small = kind == .overlay
                ? CreatedPoseArtStore.downsampledPNG(from: data, maxLongEdge: longEdge)
                : CreatedPoseArtStore.downsampledJPEG(from: data, maxLongEdge: longEdge)
            if let small { try? store.write(small, kind: kind, poseId: pose.id) }
        }
    }
}
