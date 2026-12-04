import XCTest
@testable import iosApp

/// The Create home tells five situations apart; each has its own screen, so a failed load never
/// looks like "you have no poses" and a slow first load never looks like either.
final class CreateHomeStateTests: XCTestCase {
    private func job(_ id: String, _ status: JobRowStatus, poseId: String? = nil) -> JobRow {
        JobRow(jobId: id, name: id, status: status, poseId: poseId)
    }

    func testFirstLoadIsLoadingNotEmpty() {
        XCTAssertEqual(CreateHomeState.resolve(loadState: .idle, hasRows: false), .loading)
        XCTAssertEqual(CreateHomeState.resolve(loadState: .loading, hasRows: false), .loading)
    }

    func testSignedOutIsItsOwnStateNeverTheSkeleton() {
        for load in [JobsLoadState.idle, .loading, .loaded] {
            XCTAssertEqual(
                CreateHomeState.resolve(loadState: load, hasRows: false, isSessionResolved: true, isSignedIn: false),
                .signedOut
            )
        }
    }

    func testSignedInIdleStillLoadsAndAnUnreadSessionNeverClaimsSignedOut() {
        XCTAssertEqual(
            CreateHomeState.resolve(loadState: .idle, hasRows: false, isSessionResolved: true, isSignedIn: true),
            .loading
        )
        XCTAssertEqual(
            CreateHomeState.resolve(loadState: .idle, hasRows: false, isSessionResolved: false, isSignedIn: false),
            .loading
        )
    }

    func testFailedLoadIsNotEmpty() {
        XCTAssertEqual(
            CreateHomeState.resolve(loadState: .failed("offline"), hasRows: false),
            .failed("offline")
        )
    }

    func testLoadedWithNothingIsTheFirstRunEmptyState() {
        XCTAssertEqual(CreateHomeState.resolve(loadState: .loaded, hasRows: false), .empty)
    }

    /// Rows already on screen keep showing while a poll is loading or failing: a flaky connection must
    /// not blank a list the user is looking at.
    func testRowsSurviveALoadingOrFailedPoll() {
        XCTAssertEqual(CreateHomeState.resolve(loadState: .loading, hasRows: true), .content)
        XCTAssertEqual(CreateHomeState.resolve(loadState: .failed("x"), hasRows: true), .content)
        XCTAssertEqual(CreateHomeState.resolve(loadState: .loaded, hasRows: true), .content)
    }

    func testProcessingStripHoldsRunningAndFailedJobsButNotFinishedOnes() {
        let strip = CreateHomeState.processingRows(
            inProgress: [job("queued", .queued), job("running", .processing)],
            finished: [job("done", .succeeded, poseId: "p1"), job("broken", .failed)]
        )
        XCTAssertEqual(strip.map(\.jobId), ["queued", "running", "broken"])
        XCTAssertEqual(strip.last?.action, .retry, "a failed job keeps its Retry in the strip")
    }

    func testYourPosesHoldsOnlyFinishedJobsThatProducedAPose() {
        let poses = CreateHomeState.poseRows(finished: [
            job("done", .succeeded, poseId: "p1"),
            job("done-no-pose", .succeeded),
            job("broken", .failed),
        ])
        XCTAssertEqual(poses.map(\.jobId), ["done"])
    }

    func testHeroAdvertisesPremiumBeforeTheTap() {
        XCTAssertEqual(CreateHomeCopy.premiumTag, "Premium")
        XCTAssertEqual(CreateHomeCopy.heroTitle, "Turn any photo into a pose")
    }
}
