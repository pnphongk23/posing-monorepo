import Kingfisher
import XCTest
@testable import iosApp

/// A guide request the test releases by hand, so "the network is slow" is a state, not a sleep.
@MainActor
private final class GatedGuideSource {
    private(set) var calls = 0
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    var failure: Error?

    func load(_ poseId: String) async throws -> GuidePose {
        calls += 1
        if let failure { throw failure }
        await withCheckedContinuation { waiters[poseId, default: []].append($0) }
        return GuidePose(
            poseId: poseId, ownerAccountId: nil, name: "Tree", description: "Step 1\nStep 2", tags: ["balance"],
            difficulty: nil, bodyParts: [], status: "local", originalUrl: nil,
            skeletonUrl: "/poses/\(poseId)/skeleton.png", thumbnailUrl: "/poses/\(poseId)/thumbnail.png", currentJobId: nil,
            createdAt: "2026-12-04T00:00:00Z", updatedAt: "2026-12-04T00:00:00Z"
        )
    }

    /// Releases the pending guide requests for `poseId`, or every pending request when nil.
    func release(_ poseId: String? = nil) {
        let keys = poseId.map { [$0] } ?? Array(waiters.keys)
        for key in keys {
            let pending = waiters.removeValue(forKey: key) ?? []
            pending.forEach { $0.resume() }
        }
    }
}

private struct StubError: LocalizedError {
    var errorDescription: String? { "boom" }
}

private final class MemoryTokenStorage: TokenStoring, @unchecked Sendable {
    private var credentials: SessionCredentials? = SessionCredentials(accessToken: "a", refreshToken: "b")
    func saveCredentials(_ credentials: SessionCredentials) { self.credentials = credentials }
    func loadCredentials() -> SessionCredentials? { credentials }
    func clearCredentials() { credentials = nil }
}

@MainActor
final class JobDetailLatencyTests: XCTestCase {
    private let row = JobRow(jobId: "job-1", name: "Tree", status: .succeeded, poseId: "pose-1")

    private func makePresenter(_ source: GatedGuideSource) -> JobDetailPresenter {
        JobDetailPresenter(baseURL: "https://api.test", boundary: SessionBoundary(tokenStorage: MemoryTokenStorage())) { try await source.load($0) }
    }

    func testViewPoseOpensDetailBeforeTheGuideArrives() async {
        let source = GatedGuideSource()
        let presenter = makePresenter(source)

        presenter.open(row)
        await Task.yield()

        XCTAssertEqual(presenter.route?.poseId, "pose-1", "the detail must exist while getGuide is still pending")
        XCTAssertEqual(presenter.route?.name, "Tree")
        XCTAssertEqual(presenter.route?.state, .loading)

        source.release()
        await presenter.loadTask?.value
        guard case .loaded(let pose)? = presenter.route?.state else { return XCTFail("guide never landed") }
        XCTAssertEqual(pose.id, "pose-1")
    }

    func testSecondTapWhileLoadingDoesNotOpenOrFetchAgain() async {
        let source = GatedGuideSource()
        let presenter = makePresenter(source)

        presenter.open(row)
        presenter.open(row)
        await Task.yield()
        source.release()
        await presenter.loadTask?.value

        XCTAssertEqual(source.calls, 1)
    }

    func testGuideFailureShowsErrorAndRetryRecovers() async {
        let source = GatedGuideSource()
        source.failure = StubError()
        let presenter = makePresenter(source)

        presenter.open(row)
        await presenter.loadTask?.value
        XCTAssertEqual(presenter.route?.state, .failed("boom"))

        source.failure = nil
        presenter.retry()
        await Task.yield()
        XCTAssertEqual(presenter.route?.state, .loading)
        source.release()
        await presenter.loadTask?.value
        guard case .loaded? = presenter.route?.state else { return XCTFail("retry did not load") }
    }

    func testLateGuideOfAClosedDetailDoesNotLandInTheNextOne() async {
        let source = GatedGuideSource()
        let presenter = makePresenter(source)
        let rowB = JobRow(jobId: "job-2", name: "Warrior", status: .succeeded, poseId: "pose-2")

        presenter.open(row)
        await Task.yield()
        let first = presenter.loadTask
        presenter.close()
        presenter.open(rowB)
        await Task.yield()

        // A's guide arrives while B's detail is open and still loading.
        source.release("pose-1")
        await first?.value

        XCTAssertEqual(presenter.route?.poseId, "pose-2")
        XCTAssertEqual(presenter.route?.state, .loading, "A's late guide must not fill B's detail")

        source.release("pose-2")
        await presenter.loadTask?.value
        guard case .loaded(let pose)? = presenter.route?.state else { return XCTFail("B's guide never landed") }
        XCTAssertEqual(pose.id, "pose-2")
    }

    func testSignOutClosesTheOpenDetail() async {
        let boundary = SessionBoundary(tokenStorage: MemoryTokenStorage())
        let source = GatedGuideSource()
        let presenter = JobDetailPresenter(baseURL: "https://api.test", boundary: boundary) {
            try await source.load($0)
        }
        presenter.open(row)
        await Task.yield()
        XCTAssertNotNil(presenter.route)

        await boundary.signOut()
        for _ in 0..<500 where presenter.route != nil { try? await Task.sleep(nanoseconds: 2_000_000) }

        XCTAssertNil(presenter.route, "a previous Account's pose must not stay open after sign-out")
    }

    func testRowThumbnailDecodesDownToItsDrawnSize() throws {
        // The skeleton asset the server serves is 2688×3584.
        let source = UIGraphicsImageRenderer(size: CGSize(width: 2688, height: 3584), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }()).pngData { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2688, height: 3584))
        }

        // The processor the row's image request actually carries, not just the helper it is built from.
        let requested = JobRowView.thumbnail(url: URL(string: "https://api.test/img/thumb.png")!)
        let processed = requested.options.processor.process(
            item: .data(source), options: KingfisherParsedOptionsInfo([.scaleFactor(3)])
        )

        let image = try XCTUnwrap(processed)
        let longEdge = max(image.size.width, image.size.height) * image.scale
        XCTAssertLessThanOrEqual(longEdge, 168, "a 56 pt row thumbnail at 3x needs at most 168 px, not the 3584 px source")
    }
}
