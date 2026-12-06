import XCTest
@testable import iosApp

/// A throwaway catalogue database for the offline-poses tests.
final class OfflineTempDatabase {
    let root: URL
    let database: AppDatabase

    var repository: PoseRepository { PoseRepository(database: database) }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-poses-\(UUID().uuidString)", isDirectory: true)
        database = try AppDatabase(
            location: AppDatabaseLocation(url: root.appendingPathComponent("aipose.db"), kind: .freshInstall)
        )
    }

    func cleanUp() {
        try? database.pool.close()
        try? FileManager.default.removeItem(at: root)
    }
}

func makeCreatedGuide(_ id: String, name: String = "My pose", job: String? = nil) -> GuidePose {
    GuidePose(
        poseId: id, ownerAccountId: "account-a", name: name, description: "Step 1\nStep 2", tags: ["balance", "yoga"],
        difficulty: nil, bodyParts: [], status: "local", originalUrl: "/poses/\(id)/original.jpg",
        skeletonUrl: "/poses/\(id)/skeleton.png", thumbnailUrl: "/poses/\(id)/thumbnail.jpg",
        currentJobId: job ?? "job-\(id)", createdAt: "2026-12-04T00:00:00Z", updatedAt: "2026-12-04T00:00:00Z"
    )
}

final class PoseCatalogCreatedBucketTests: XCTestCase {
    private func makeStore(_ temp: OfflineTempDatabase) -> PoseCatalogCacheStore {
        PoseCatalogCacheStore(repository: temp.repository, scheduler: DetachedPoseRefreshScheduler())
    }

    func testAServerStatusTheCacheCannotStoreStillKeepsTheGuide() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        for (index, status) in ["private", "draft", "succeeded"].enumerated() {
            let base = makeCreatedGuide("s\(index)", name: "Pose \(index)")
            let guide = GuidePose(
                poseId: base.poseId, ownerAccountId: base.ownerAccountId, name: base.name, description: base.description,
                tags: base.tags, difficulty: base.difficulty, bodyParts: base.bodyParts, status: status,
                originalUrl: base.originalUrl, skeletonUrl: base.skeletonUrl, thumbnailUrl: base.thumbnailUrl,
                currentJobId: base.currentJobId, createdAt: base.createdAt, updatedAt: base.updatedAt
            )

            let wrote = await store.cacheCreatedGuide(guide, epoch: store.beginAccountScopedOperation())

            XCTAssertTrue(wrote, "a \(status) pose from the server is kept for offline")
            let restored = await store.cachedCreatedGuide(id: guide.poseId)
            XCTAssertEqual(restored?.name, "Pose \(index)")
        }
        let stored = try await temp.repository.all()
        XCTAssertTrue(stored.allSatisfy { $0.status == PoseCatalogMapping.unsavedStatus }, "a Created pose is never a saved one")
    }

    func testCreatedGuidesRoundTripThroughTheCreatedBucket() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        let guide = makeCreatedGuide("p1", name: "Tree")

        let wrote = await store.cacheCreatedGuides([guide, makeCreatedGuide("p2")], replacingAll: true, epoch: store.beginAccountScopedOperation())

        XCTAssertTrue(wrote)
        let restored = await store.cachedCreatedGuide(id: "p1")
        XCTAssertEqual(restored?.name, "Tree")
        XCTAssertEqual(restored?.tags, ["balance", "yoga"])
        XCTAssertEqual(restored?.description, "Step 1\nStep 2")
        XCTAssertEqual(restored?.skeletonUrl, "/poses/p1/skeleton.png")
        XCTAssertEqual(restored?.currentJobId, "job-p1")
        let all = await store.cachedCreatedGuides()
        XCTAssertEqual(Set(all.map(\.poseId)), ["p1", "p2"])
        let stored = try await temp.repository.all()
        XCTAssertTrue(stored.allSatisfy { $0.ownerAccountId == PoseCatalogBucket.created.rawValue })
    }

    /// A created pose is private: it must never be served by the community/saved reads or be pruned by
    /// their page merges, which only see `cached()`.
    func testCreatedRowsAreInvisibleToTheCommunityAndSavedCatalogue() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)

        _ = await store.cacheCreatedGuides([makeCreatedGuide("p1")], replacingAll: true, epoch: store.beginAccountScopedOperation())

        let catalogue = try await temp.repository.cached()
        XCTAssertTrue(catalogue.isEmpty)
    }

    func testReplacingAllDropsCreatedPosesTheServerNoLongerListsButKeepsOthersWhenMerging() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuides([makeCreatedGuide("p1"), makeCreatedGuide("p2")], replacingAll: true, epoch: store.beginAccountScopedOperation())

        _ = await store.cacheCreatedGuide(makeCreatedGuide("p3"), epoch: store.beginAccountScopedOperation())
        let afterSingle = await store.cachedCreatedGuides()
        XCTAssertEqual(Set(afterSingle.map(\.poseId)), ["p1", "p2", "p3"], "a detail write only adds or updates one row")

        _ = await store.cacheCreatedGuides([makeCreatedGuide("p2")], replacingAll: true, epoch: store.beginAccountScopedOperation())
        let afterList = await store.cachedCreatedGuides()
        XCTAssertEqual(afterList.map(\.poseId), ["p2"], "a full list answer is the truth: deleted poses leave the cache")
    }

    func testClearSavedStateRemovesCreatedRowsButNotLegacyLocalPoses() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        try await temp.repository.save(PoseRecord(
            poseId: "legacy", ownerAccountId: "local-device", name: "Legacy", description: nil, tags: "[]",
            difficulty: nil, bodyParts: "[]", status: "local", originalPath: "", skeletonPath: "", thumbnailPath: "",
            currentJobId: nil, createdAt: "", updatedAt: ""
        ))
        _ = await store.cacheCreatedGuides([makeCreatedGuide("p1")], replacingAll: true, epoch: store.beginAccountScopedOperation())

        await store.clearSavedState()

        let created = await store.cachedCreatedGuides()
        XCTAssertTrue(created.isEmpty, "the previous account's created poses are gone after a session change")
        let remaining = try await temp.repository.all().map(\.poseId)
        XCTAssertEqual(remaining, ["legacy"])
    }

    func testAWriteThatStartedBeforeASessionChangeCommitsNothing() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        let epoch = store.beginAccountScopedOperation()

        await store.clearSavedState()
        let wrote = await store.cacheCreatedGuides([makeCreatedGuide("p1")], replacingAll: true, epoch: epoch)

        XCTAssertFalse(wrote)
        let created = await store.cachedCreatedGuides()
        XCTAssertTrue(created.isEmpty)
    }

    /// The window that matters: the answer is back and the write is queued, then the account changes.
    func testASessionChangeLandingBetweenFetchAndCommitDoesNotRepopulateTheOldAccount() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        store.setBeforeAccountScopedWriteForTesting { await store.clearSavedState() }
        let epoch = store.beginAccountScopedOperation()

        let wrote = await store.cacheCreatedGuides([makeCreatedGuide("p1")], replacingAll: true, epoch: epoch)

        XCTAssertFalse(wrote)
        let created = await store.cachedCreatedGuides()
        XCTAssertTrue(created.isEmpty)
    }

    func testASingleDetailWriteIsAlsoGuardedByTheEpoch() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        let epoch = store.beginAccountScopedOperation()
        await store.clearSavedState()

        let wrote = await store.cacheCreatedGuide(makeCreatedGuide("p1"), epoch: epoch)

        XCTAssertFalse(wrote)
        let restored = await store.cachedCreatedGuide(id: "p1")
        XCTAssertNil(restored)
    }

    func testAnUnknownPoseHasNoCachedGuide() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let restored = await makeStore(temp).cachedCreatedGuide(id: "missing")
        XCTAssertNil(restored)
    }

    private func catalogueRecord(_ id: String) -> PoseRecord {
        PoseRecord(
            poseId: id, ownerAccountId: PoseCatalogBucket.community.rawValue, name: "Community", description: nil,
            tags: "[]", difficulty: nil, bodyParts: "[]", status: "published", originalPath: "", skeletonPath: "",
            thumbnailPath: "", currentJobId: nil, createdAt: "1700000000000", updatedAt: "1700000000000"
        )
    }

    func testTheCatalogueCountDoesNotIncludeKeptCreatedPoses() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuides([makeCreatedGuide("mine")], replacingAll: true, epoch: store.beginAccountScopedOperation())

        let onlyCreated = try await temp.repository.count()
        XCTAssertEqual(onlyCreated, 0, "0 means nothing to compare against; a private pose is not a catalogue pose")

        try await temp.repository.save(catalogueRecord("c1"))
        let withCommunity = try await temp.repository.count()
        XCTAssertEqual(withCommunity, 1)
    }

    func testAPoseLookupDoesNotAnswerWithAKeptCreatedPose() async throws {
        let temp = try OfflineTempDatabase()
        defer { temp.cleanUp() }
        let store = makeStore(temp)
        _ = await store.cacheCreatedGuides([makeCreatedGuide("mine")], replacingAll: true, epoch: store.beginAccountScopedOperation())
        try await temp.repository.save(catalogueRecord("c1"))

        let created = try await temp.repository.pose(id: "mine")
        let community = try await temp.repository.pose(id: "c1")
        XCTAssertNil(created)
        XCTAssertEqual(community?.poseId, "c1")
    }
}
