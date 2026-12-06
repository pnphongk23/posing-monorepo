import Kingfisher
import SwiftUI
import XCTest
@testable import iosApp

/// Opening a community detail online must leave every size the camera and the viewer draw in the image
/// cache, otherwise "I opened it" does not mean "it works offline".
@MainActor
final class PoseOfflinePrefetchTests: XCTestCase {
    private var stored: [(String, String)] = []

    override func tearDown() async throws {
        for (key, identifier) in stored {
            try? await ImageCache.default.removeImage(forKey: key, processorIdentifier: identifier, fromMemory: true, fromDisk: true)
        }
        stored = []
    }

    private func makePose(image: String? = "photo", guide: String? = "line") -> NativePose {
        let token = UUID().uuidString
        return NativePose(
            id: "p-\(token)", name: "Tree", category: "Standing",
            imageURL: image.flatMap { URL(string: "https://offline.test/\(token)/\($0).jpg") },
            instructions: [], isSaved: false,
            guideURL: guide.flatMap { URL(string: "https://offline.test/\(token)/\($0).png") }
        )
    }

    private func seed(_ target: PoseOfflineImageTarget) {
        let identifier = AppImage.downsample(points: target.points, contentMode: target.contentMode).identifier
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        ImageCache.default.store(image, forKey: target.url.cacheKey, processorIdentifier: identifier, toDisk: false)
        stored.append((target.url.cacheKey, identifier))
    }

    func testTargetsAreTheHeroTheOverlayAndTheViewerPhoto() {
        let pose = makePose()

        let targets = PoseOfflinePrefetch.targets(for: pose)

        XCTAssertEqual(targets.count, 3)
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.imageURL!, points: PoseDetailLayoutMetrics.heroArtworkPoints, contentMode: .fit)),
                      "the detail hero")
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.imageURL!, points: FullScreenImageTarget.drawSize, contentMode: .fit)),
                      "the viewer's original photo")
        XCTAssertTrue(targets.contains(PoseOfflineImageTarget(url: pose.guideURL!, points: FullScreenImageTarget.drawSize, contentMode: .fit)),
                      "the camera overlay and the viewer skeleton share one entry")
    }

    func testAPoseWithoutALineDrawingHasNoOverlayTarget() {
        let targets = PoseOfflinePrefetch.targets(for: makePose(guide: nil))
        XCTAssertEqual(targets.count, 2)
    }

    func testAPoseWithoutArtHasNothingToPrefetch() {
        XCTAssertTrue(PoseOfflinePrefetch.targets(for: makePose(image: nil, guide: nil)).isEmpty)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(makePose(image: nil, guide: nil)), "nothing to wait for is ready, not stuck")
    }

    func testReadyOnlyOnceEverySizeIsCached() {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        XCTAssertFalse(PoseOfflinePrefetch.isReady(pose))

        for target in targets.dropLast() { seed(target) }
        XCTAssertFalse(PoseOfflinePrefetch.isReady(pose), "the grid thumbnail alone, or two of three sizes, is not offline-ready")

        seed(targets.last!)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose))
    }

    func testPrefetchLoadsEveryMissingTargetOnceAndLeavesThePoseReady() async {
        let pose = makePose()
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { target in
            loaded.append(target)
            self.seed(target)
        }

        XCTAssertEqual(Set(loaded.map(\.url)), Set([pose.imageURL!, pose.guideURL!]))
        XCTAssertEqual(loaded.count, 3)
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose))
    }

    func testPrefetchSkipsWhatIsAlreadyCached() async {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        targets.forEach(seed)
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { loaded.append($0) }

        XCTAssertTrue(loaded.isEmpty, "a second open must not download anything")
    }

    func testPrefetchOnlyLoadsTheTargetsStillMissing() async {
        let pose = makePose()
        let targets = PoseOfflinePrefetch.targets(for: pose)
        seed(targets[0])
        var loaded: [PoseOfflineImageTarget] = []

        await PoseOfflinePrefetch.prefetch(pose) { loaded.append($0) }

        XCTAssertEqual(loaded.count, targets.count - 1)
        XCTAssertFalse(loaded.contains(targets[0]))
    }

    // MARK: - Network use and the device copy

    func testOpeningAnUnavailablePoseDownloadsNothing() async {
        let pose = makePose()
        var prefetched = 0

        let available = await PoseOfflinePrefetch.openOnline(pose, isPrivate: false, confirmPublished: { false }) { _ in prefetched += 1 }

        XCTAssertFalse(available)
        XCTAssertEqual(prefetched, 0, "a pose the server no longer confirms is not worth a download")
    }

    func testOpeningAConfirmedPoseOnlinePrefetchesIt() async {
        var prefetched = 0
        let available = await PoseOfflinePrefetch.openOnline(makePose(), isPrivate: false, confirmPublished: { true }) { _ in prefetched += 1 }
        XCTAssertTrue(available)
        XCTAssertEqual(prefetched, 1)
    }

    func testAPrivatePoseIsNeitherConfirmedNorPrefetchedHere() async {
        var confirmed = 0
        var prefetched = 0
        let available = await PoseOfflinePrefetch.openOnline(makePose(), isPrivate: true, confirmPublished: { confirmed += 1; return false }) { _ in prefetched += 1 }
        XCTAssertTrue(available)
        XCTAssertEqual(confirmed, 0)
        XCTAssertEqual(prefetched, 0, "the load that opened it keeps a private pose")
    }

    func testPrefetchFetchesEachPhotoOnceAndNeverOnAnExpensiveOrConstrainedPath() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()

        await PoseOfflinePrefetch.prefetch(pose, pipeline: harness.pipeline)

        XCTAssertEqual(harness.requests.count, 2, "the hero and the viewer share one photo download; the outline is the second")
        XCTAssertEqual(Set(harness.requests.map(\.url)), Set([pose.imageURL!, pose.guideURL!]))
        XCTAssertTrue(harness.requests.allSatisfy { !$0.allowsExpensive && !$0.allowsConstrained },
                      "an extra download never uses cellular data or Low Data Mode")
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose, pipeline: harness.pipeline), "every drawn size is in the cache afterwards")
    }

    func testASecondPrefetchMakesNoRequest() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        await PoseOfflinePrefetch.prefetch(pose, pipeline: harness.pipeline)
        let first = harness.requests.count

        await PoseOfflinePrefetch.prefetch(pose, pipeline: harness.pipeline)

        XCTAssertEqual(harness.requests.count, first)
    }

    func testPersistingTheDeviceCopyReadsTheCacheAndMakesNoRequest() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        for target in PoseOfflinePrefetch.targets(for: pose) { harness.seed(target) }
        let store = makeArtStore()

        await CreatedPoseOffline.persist(pose, pipeline: harness.pipeline, store: store, generation: store.generation)

        XCTAssertEqual(harness.requests.count, 0, "the copy is cut from what is already decoded, never downloaded again")
        XCTAssertTrue(store.contains(kind: .hero, poseId: pose.id))
        XCTAssertTrue(store.contains(kind: .overlay, poseId: pose.id))
    }

    func testPersistingDoesNothingForAnArtThatIsNotInTheCache() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        let store = makeArtStore()

        await CreatedPoseOffline.persist(pose, pipeline: harness.pipeline, store: store, generation: store.generation)

        XCTAssertEqual(store.poseCount, 0)
        XCTAssertEqual(harness.requests.count, 0)
    }

    func testAPersistThatBeganBeforeAWipeWritesNothing() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        for target in PoseOfflinePrefetch.targets(for: pose) { harness.seed(target) }
        let store = makeArtStore()
        let began = store.generation

        store.removeAll()
        await CreatedPoseOffline.persist(pose, pipeline: harness.pipeline, store: store, generation: began)

        XCTAssertEqual(store.poseCount, 0, "the previous Account's art does not come back after a session change")
    }

    func testRestoreRefillsEverySizeFromTheDeviceCopyWithoutTheNetwork() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        let store = makeArtStore()
        let art = PipelineHarness.pngData(width: 800, height: 600)
        try store.write(art, kind: .hero, poseId: pose.id)
        try store.write(art, kind: .overlay, poseId: pose.id)
        XCTAssertFalse(PoseOfflinePrefetch.isReady(pose, pipeline: harness.pipeline), "iOS purged the image cache")

        await CreatedPoseOffline.restore(pose, pipeline: harness.pipeline, store: store)

        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose, pipeline: harness.pipeline), "hero, viewer photo and outline are all back")
        XCTAssertEqual(harness.requests.count, 0)
    }

    func testRestoreLeavesWhatIsStillCachedAlone() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let pose = makePose()
        for target in PoseOfflinePrefetch.targets(for: pose) { harness.seed(target) }
        let store = makeArtStore()

        await CreatedPoseOffline.restore(pose, pipeline: harness.pipeline, store: store)

        XCTAssertEqual(store.poseCount, 0, "restoring never writes")
        XCTAssertTrue(PoseOfflinePrefetch.isReady(pose, pipeline: harness.pipeline))
    }

    func testAPoseFetchedBeforeASignOutLeavesNoArtOnTheDevice() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let store = makeArtStore()

        let kept = try await CreatedGuideLoader.loadAndKeepTracking(
            poseId: "p1", baseURL: "https://offline.test", cache: nil, pipeline: harness.pipeline, store: store
        ) { _ in
            // The Account signs out while the guide is on the wire.
            store.removeAll()
            return makeCreatedGuide("p1", name: "Tree")
        }
        await kept.persisting.value

        XCTAssertEqual(store.poseCount, 0, "the generation is taken before the fetch, so the previous Account's art is dropped")
    }

    func testAPoseFetchedWithoutASignOutIsKeptOnTheDevice() async throws {
        let harness = PipelineHarness()
        defer { harness.cleanUp() }
        let store = makeArtStore()

        let kept = try await CreatedGuideLoader.loadAndKeepTracking(
            poseId: "p1", baseURL: "https://offline.test", cache: nil, pipeline: harness.pipeline, store: store
        ) { _ in makeCreatedGuide("p1", name: "Tree") }
        await kept.persisting.value

        XCTAssertTrue(store.contains(kind: .hero, poseId: "p1"))
        XCTAssertTrue(store.contains(kind: .overlay, poseId: "p1"))
    }

    private func makeArtStore() -> CreatedPoseArtStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("prefetch-art-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return CreatedPoseArtStore(rootDirectory: root)
    }
}

/// One image cache and one downloader of the test's own, with every download answered by a counting stub.
@MainActor
private final class PipelineHarness {
    struct Recorded: Sendable {
        let url: URL
        let allowsExpensive: Bool
        let allowsConstrained: Bool
    }

    let cache: ImageCache
    let pipeline: PoseOfflinePipeline
    private let name = "offline-test-\(UUID().uuidString)"

    var requests: [Recorded] { RecordingImageProtocol.requests() }

    init() {
        RecordingImageProtocol.reset()
        cache = ImageCache(name: name)
        let downloader = ImageDownloader(name: name)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingImageProtocol.self]
        downloader.sessionConfiguration = configuration
        pipeline = PoseOfflinePipeline(manager: KingfisherManager(downloader: downloader, cache: cache))
    }

    func seed(_ target: PoseOfflineImageTarget) {
        let identifier = pipeline.processor(for: target).identifier
        cache.store(
            UIImage(data: Self.pngData(width: 400, height: 300))!,
            forKey: target.url.cacheKey, processorIdentifier: identifier, toDisk: false
        )
    }

    func cleanUp() {
        RecordingImageProtocol.reset()
        cache.clearMemoryCache()
        cache.clearDiskCache()
    }

    nonisolated static func pngData(width: Int, height: Int) -> Data {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
        }
    }
}

private final class RecordingImageProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var recorded: [PipelineHarness.Recorded] = []
    private static let lock = NSLock()

    static func requests() -> [PipelineHarness.Recorded] {
        lock.withLock { recorded }
    }

    static func reset() {
        lock.withLock { recorded = [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.withLock {
            Self.recorded.append(PipelineHarness.Recorded(
                url: request.url!,
                allowsExpensive: request.allowsExpensiveNetworkAccess,
                allowsConstrained: request.allowsConstrainedNetworkAccess
            ))
        }
        let data = PipelineHarness.pngData(width: 800, height: 600)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
