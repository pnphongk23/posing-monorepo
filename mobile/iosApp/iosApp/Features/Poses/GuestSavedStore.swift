import Foundation

extension Notification.Name {
    /// Posted after a guest-to-account merge moved at least one pose onto the account, so a Saved or All
    /// list that was read before the merge finished can read again.
    static let guestSavedMerged = Notification.Name("guestSavedMerged")
}

/// One pose a guest saved on this device: enough to draw the row and open the detail offline.
struct GuestSavedPose: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var category: String
    var imageURL: String?
    var guideURL: String?
    var instructions: [String]
    var savedAt: Date

    init(pose: NativePose, savedAt: Date) {
        id = pose.id
        name = pose.name
        category = pose.category
        imageURL = pose.imageURL?.absoluteString
        guideURL = pose.guideURL?.absoluteString
        instructions = pose.instructions
        self.savedAt = savedAt
    }

    var nativePose: NativePose {
        NativePose(
            id: id,
            name: name,
            category: category,
            imageURL: imageURL.flatMap(URL.init(string:)),
            instructions: instructions,
            isSaved: true,
            guideURL: guideURL.flatMap(URL.init(string:))
        )
    }
}

/// The guest's saved poses, kept in a file so they survive a relaunch. Newest first.
actor GuestSavedStore {
    private let fileURL: URL
    private var poses: [GuestSavedPose]

    init(fileURL: URL) {
        self.fileURL = fileURL
        poses = Self.load(fileURL)
    }

    func all() -> [GuestSavedPose] { poses }

    /// Throws when the list could not be written; the list is then left as it was, so a save that would be
    /// lost at the next launch is never shown as saved.
    func add(_ pose: NativePose) throws {
        let before = poses
        poses.removeAll { $0.id == pose.id }
        poses.insert(GuestSavedPose(pose: pose, savedAt: Date()), at: 0)
        do { try persist() } catch {
            poses = before
            throw error
        }
    }

    func remove(id: String) {
        guard poses.contains(where: { $0.id == id }) else { return }
        poses.removeAll { $0.id == id }
        try? persist()
    }

    /// Removes `id` only if the stored copy is still the one that was read (`savedAt`): a pose saved again
    /// after a snapshot is a new decision of the guest and stays.
    func remove(id: String, savedAt: Date) {
        guard poses.contains(where: { $0.id == id && $0.savedAt == savedAt }) else { return }
        remove(id: id)
    }

    func page(query: String?, offset: Int, limit: Int) -> (poses: [NativePose], total: Int) {
        let needle = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let matching = needle.isEmpty ? poses : poses.filter { $0.name.localizedCaseInsensitiveContains(needle) }
        let start = min(max(offset, 0), matching.count)
        let end = min(start + max(limit, 0), matching.count)
        return (matching[start..<end].map(\.nativePose), matching.count)
    }

    private static func load(_ url: URL) -> [GuestSavedPose] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([GuestSavedPose].self, from: data)) ?? []
    }

    private func persist() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(poses)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
    }
}

struct GuestMergeSummary: Equatable, Sendable {
    /// Poses the server confirmed with a 2xx.
    var merged = 0
    /// Poses dropped because the server answered `NOT_FOUND` (no longer published).
    var dropped = 0
    /// Poses still in the guest copy after the run.
    var remaining = 0
}

/// Moves the guest's saved poses onto the account that signed in. Only ever `PUT`s.
actor GuestSavedMerger {
    /// The longest a Saved read waits for a merge before it shows the account list as it is.
    static let readWait: TimeInterval = 3

    private let store: GuestSavedStore
    private let put: @Sendable (String) async throws -> Void
    private let generation: @Sendable () async -> Int
    private let readWait: TimeInterval
    private let onMerged: @Sendable (GuestMergeSummary) -> Void
    private var inFlight: (generation: Int, task: Task<GuestMergeSummary, Never>)?

    init(
        store: GuestSavedStore,
        put: @escaping @Sendable (String) async throws -> Void,
        generation: @escaping @Sendable () async -> Int,
        readWait: TimeInterval = GuestSavedMerger.readWait,
        onMerged: @escaping @Sendable (GuestMergeSummary) -> Void = { _ in }
    ) {
        self.store = store
        self.put = put
        self.generation = generation
        self.readWait = readWait
        self.onMerged = onMerged
    }

    /// Whether the saved route itself said this pose no longer exists. The server's catch-all for an unknown
    /// route carries the same `NOT_FOUND` code ("Route not found"), and so does nothing else worth losing a
    /// pose over, so the route's own message is matched too: any other 404 keeps the pose.
    static func isPoseGone(_ error: Error) -> Bool {
        guard let api = error as? PoseAPIError else { return false }
        return api.code == "NOT_FOUND" && api.message == "Pose not found"
    }

    /// One merge at a time: a caller that arrives while one is out waits for that same run.
    @discardableResult
    func run() async -> GuestMergeSummary {
        await start().value
    }

    /// Lets a Saved or All read go ahead once the merge is done, or after `readWait`, whichever is first.
    func settleBeforeRead() async {
        if inFlight == nil, await store.all().isEmpty { return }
        let seconds = readWait
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(continuation)
            Task {
                // Starting the run can itself wait on an earlier session's run, so it sits inside the race.
                let task = await self.start()
                _ = await task.value
                once.resume()
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                once.resume()
            }
        }
    }

    /// The run for the session that exists now. A run still out for an earlier session stops at its next
    /// pose, so a caller of the new session waits for it to end and then starts its own.
    private func start() async -> Task<GuestMergeSummary, Never> {
        let session = await generation()
        while let running = inFlight {
            if running.generation == session { return running.task }
            _ = await running.task.value
        }
        let task = Task { [self] in
            let summary = await perform(session: session)
            finish(summary)
            return summary
        }
        inFlight = (session, task)
        return task
    }

    private func finish(_ summary: GuestMergeSummary) {
        inFlight = nil
        if summary.merged > 0 { onMerged(summary) }
    }

    private func perform(session: Int) async -> GuestMergeSummary {
        var summary = GuestMergeSummary()
        // Oldest save first, so a stop part-way leaves the newest ones for the next run.
        for pose in await store.all().reversed() {
            guard await generation() == session else { break }
            do {
                try await put(pose.id)
                await store.remove(id: pose.id, savedAt: pose.savedAt)
                summary.merged += 1
            } catch {
                guard Self.isPoseGone(error) else { break }
                await store.remove(id: pose.id, savedAt: pose.savedAt)
                summary.dropped += 1
            }
        }
        summary.remaining = await store.all().count
        return summary
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }

    func resume() {
        let pending = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume()
    }
}

/// Chooses where a save goes: the account when a session exists, the guest copy otherwise.
struct PoseSessionBookmarkService: PoseBookmarkServing {
    let isSignedIn: @Sendable () async -> Bool
    let account: any PoseBookmarkServing
    let guest: GuestSavedStore

    func savePose(pose: NativePose) async throws {
        if await isSignedIn() {
            try await account.savePose(pose: pose)
            // The account now decides about this pose; an older guest copy must not be merged over it.
            await guest.remove(id: pose.id)
        } else {
            try await guest.add(pose)
        }
    }

    func savePose(poseId: String) async throws {
        // A guest copy keeps the pose itself, so an id alone can only go to an account.
        try await account.savePose(poseId: poseId)
    }

    func unsavePose(poseId: String) async throws {
        if await isSignedIn() {
            try await account.unsavePose(poseId: poseId)
            await guest.remove(id: poseId)
        } else {
            await guest.remove(id: poseId)
        }
    }
}

/// The app's one guest store and merger. Two stores on the same file would each hold a stale copy of it,
/// so every service built by `PoseServiceBootstrap` (the tabs and the camera picker) shares these.
enum GuestSavedShared {
    static let store = GuestSavedStore(fileURL: fileURL)

    static let merger: GuestSavedMerger = {
        // The same caching service an account save uses, so a merged pose also lands in the offline
        // catalog's saved state, not only on the server.
        let account = PoseCachingBookmarkService(
            base: PoseAPIBookmarkService(api: ServiceLocator.makePoseAPIService()),
            cache: PoseCatalogCacheStore.makeDefault()
        )
        return GuestSavedMerger(
            store: store,
            put: { try await account.savePose(poseId: $0) },
            generation: { await ServiceLocator.sessionBoundary.currentGeneration },
            onMerged: { _ in NotificationCenter.default.post(name: .guestSavedMerged, object: nil) }
        )
    }()

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("guest-saved.json")
    }
}
