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
    /// Only a failure to reach the server counts: a TLS or certificate failure, a malformed reply or a bad
    /// URL is a real error, and calling it "offline" would serve a stale copy over it.
    static let connectivityCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
        .timedOut, .dataNotAllowed, .internationalRoamingOff, .callIsActive
    ]

    static func isConnectivity(_ error: URLError) -> Bool {
        connectivityCodes.contains(error.code)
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
struct PoseOfflineImageTarget: Equatable, Sendable {
    let url: URL
    let points: CGSize
    let contentMode: SwiftUI.ContentMode
}

/// The image pipeline the offline work reads and fills. The app's own is the shared one; tests hand it a
/// cache and a downloader of their own.
struct PoseOfflinePipeline {
    let manager: KingfisherManager
    var cache: ImageCache { manager.cache }

    static let shared = PoseOfflinePipeline(manager: .shared)

    @MainActor
    func processor(for target: PoseOfflineImageTarget) -> DownsamplingImageProcessor {
        AppImage.downsample(points: target.points, contentMode: target.contentMode)
    }

    @MainActor
    func isCached(_ target: PoseOfflineImageTarget) -> Bool {
        cache.isCached(forKey: target.url.cacheKey, processorIdentifier: processor(for: target).identifier)
    }

    /// The bitmap already decoded at `target`'s size, from memory or disk; never the network.
    @MainActor
    func cachedImage(_ target: PoseOfflineImageTarget) async -> UIImage? {
        let options: KingfisherOptionsInfo = [.processor(processor(for: target))]
        return await withCheckedContinuation { continuation in
            cache.retrieveImage(forKey: target.url.cacheKey, options: options) { result in
                switch result {
                case .success(.memory(let image)), .success(.disk(let image)): continuation.resume(returning: image)
                default: continuation.resume(returning: nil)
                }
            }
        }
    }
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

    static func isReady(_ pose: NativePose, pipeline: PoseOfflinePipeline = .shared) -> Bool {
        targets(for: pose).allSatisfy(pipeline.isCached)
    }

    /// Extra downloads are a courtesy to the user, never worth cellular data or Low Data Mode: a request
    /// made here is refused on an expensive or constrained path. What the user actually looks at is drawn
    /// by the views' own loads and caches as usual.
    nonisolated static let requestModifier = AnyModifier { request in
        var request = request
        request.allowsExpensiveNetworkAccess = false
        request.allowsConstrainedNetworkAccess = false
        return request
    }

    /// What opening a pose's detail does online: a published pose that the server no longer confirms is
    /// unavailable and costs no download; a confirmed one is prefetched. A private pose is kept by the load
    /// that opened it, so it is never prefetched here. Returns whether the pose is still available.
    static func openOnline(
        _ pose: NativePose,
        isPrivate: Bool,
        confirmPublished: () async -> Bool,
        prefetch: (NativePose) async -> Void = { await PoseOfflinePrefetch.prefetch($0) }
    ) async -> Bool {
        guard !isPrivate else { return true }
        guard await confirmPublished() else { return false }
        await prefetch(pose)
        return true
    }

    /// Loads only the sizes that are missing; a pose opened before costs no request. The original is kept
    /// by the first load, so a second size of the same photo is cut from it instead of fetched again.
    static func prefetch(
        _ pose: NativePose,
        pipeline: PoseOfflinePipeline = .shared,
        load: ((PoseOfflineImageTarget) async -> Void)? = nil
    ) async {
        for target in targets(for: pose) where !pipeline.isCached(target) {
            if Task.isCancelled { return }
            if let load {
                await load(target)
            } else {
                let options: KingfisherOptionsInfo = [
                    .processor(pipeline.processor(for: target)), .cacheOriginalImage, .waitForCache, .requestModifier(requestModifier)
                ]
                _ = try? await pipeline.manager.retrieveImage(with: target.url, options: options)
            }
        }
    }
}

/// Keeps a private (created) pose's art on the device, outside Caches, and puts it back into the image
/// cache when iOS has purged it. The signed-in Account is the only one whose copy exists: a session
/// change removes every Account's folder.
@MainActor
enum CreatedPoseOffline {
    private nonisolated static let accountKey = "signed-in"
    private nonisolated static let longEdge: CGFloat = 1600

    nonisolated static let store = CreatedPoseArtStore(
        rootDirectory: CreatedPoseArtStore.rootDirectory(accountId: accountKey, base: CreatedPoseArtStore.defaultBase)
    )

    /// A session change: nothing of the previous Account stays, and a copy still being made for it is
    /// dropped when it lands.
    nonisolated static func removeEverything() {
        store.removeAll()
        CreatedPoseArtStore.removeAllAccounts(base: CreatedPoseArtStore.defaultBase)
    }

    /// Puts the durable copy back before the screen draws, then makes sure there is one. `generation` is the
    /// store's generation when the caller began (before its fetch); a session change since then drops the
    /// copy when it lands. The returned task is the background copy, for a caller that needs to await it.
    @discardableResult
    static func keep(
        _ pose: NativePose,
        pipeline: PoseOfflinePipeline = .shared,
        store: CreatedPoseArtStore = CreatedPoseOffline.store,
        generation: Int? = nil
    ) async -> Task<Void, Never> {
        let began = generation ?? store.generation
        await restore(pose, pipeline: pipeline, store: store)
        return Task {
            await PoseOfflinePrefetch.prefetch(pose, pipeline: pipeline)
            await persist(pose, pipeline: pipeline, store: store, generation: began)
        }
    }

    /// Re-seeds the image cache entries a screen is about to draw from the durable copy.
    static func restore(
        _ pose: NativePose,
        pipeline: PoseOfflinePipeline = .shared,
        store: CreatedPoseArtStore = CreatedPoseOffline.store
    ) async {
        let missing = PoseOfflinePrefetch.targets(for: pose).filter { !pipeline.isCached($0) }
        guard !missing.isEmpty else { return }
        let guideURL = pose.guideURL
        let poseId = pose.id
        let seeds = await Task.detached(priority: .userInitiated) { () -> [Seed] in
            missing.compactMap { target in
                let kind: CreatedPoseArtStore.Kind = target.url == guideURL ? .overlay : .hero
                guard let data = store.read(kind: kind, poseId: poseId), let image = UIImage(data: data) else { return nil }
                return Seed(image: image, target: target)
            }
        }.value
        for seed in seeds {
            pipeline.cache.store(
                seed.image,
                forKey: seed.target.url.cacheKey,
                processorIdentifier: pipeline.processor(for: seed.target).identifier,
                completionHandler: nil
            )
        }
    }

    /// Writes the art the image cache already holds, at the size the screens draw, into the durable store.
    /// Nothing is fetched here: the prefetch before it is the only network use.
    static func persist(
        _ pose: NativePose,
        pipeline: PoseOfflinePipeline = .shared,
        store: CreatedPoseArtStore = CreatedPoseOffline.store,
        generation: Int
    ) async {
        let fullScreen = PoseOfflinePrefetch.targets(for: pose).filter { $0.points == FullScreenImageTarget.drawSize }
        for target in fullScreen {
            let kind: CreatedPoseArtStore.Kind = target.url == pose.guideURL ? .overlay : .hero
            let poseId = pose.id
            guard !store.contains(kind: kind, poseId: poseId),
                  let image = await pipeline.cachedImage(target) else { continue }
            let art = Seed(image: image, target: target)
            await Task.detached(priority: .utility) {
                guard let source = kind == .overlay ? art.image.pngData() : art.image.jpegData(compressionQuality: 0.9) else { return }
                let small = kind == .overlay
                    ? CreatedPoseArtStore.downsampledPNG(from: source, maxLongEdge: longEdge)
                    : CreatedPoseArtStore.downsampledJPEG(from: source, maxLongEdge: longEdge)
                if let small { try? store.write(small, kind: kind, poseId: poseId, generation: generation) }
            }.value
        }
    }

    private struct Seed: @unchecked Sendable {
        let image: UIImage
        let target: PoseOfflineImageTarget
    }
}
