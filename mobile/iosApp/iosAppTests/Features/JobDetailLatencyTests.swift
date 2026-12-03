import Kingfisher
import XCTest
@testable import iosApp

/// A guide request the test releases by hand, so "the network is slow" is a state, not a sleep.
@MainActor
private final class GatedGuideSource {
    private(set) var calls = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var failure: Error?

    func load(_ poseId: String) async throws -> GuidePose {
        calls += 1
        if let failure { throw failure }
        await withCheckedContinuation { waiters.append($0) }
        return GuidePose(
            poseId: poseId, ownerAccountId: nil, name: "Tree", description: "Step 1\nStep 2", tags: ["balance"],
            difficulty: nil, bodyParts: [], status: "local", originalUrl: nil,
            skeletonUrl: "/poses/\(poseId)/skeleton.png", thumbnailUrl: "/poses/\(poseId)/thumbnail.png", currentJobId: nil,
            createdAt: "2026-12-04T00:00:00Z", updatedAt: "2026-12-04T00:00:00Z"
        )
    }

    func release() {
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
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

    func testCloseDuringLoadDropsTheLateGuide() async {
        let source = GatedGuideSource()
        let presenter = makePresenter(source)

        presenter.open(row)
        await Task.yield()
        presenter.close()
        source.release()
        await presenter.loadTask?.value

        XCTAssertNil(presenter.route, "a guide that lands after Back must not reopen the detail")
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

    func testRowThumbnailIsDownsampledToItsDrawnSize() {
        let expected = AppImage.downsample(squarePoints: 56)
        XCTAssertEqual(JobRowView.thumbnailProcessor.identifier, expected.identifier)
        XCTAssertNotEqual(JobRowView.thumbnailProcessor.identifier, DefaultImageProcessor.default.identifier)
    }
}
