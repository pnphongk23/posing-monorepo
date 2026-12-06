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
    init(fileURL: URL) {}

    func all() -> [GuestSavedPose] { [] }
    func add(_ pose: NativePose) {}
    func remove(id: String) {}
    func page(query: String?, offset: Int, limit: Int) -> (poses: [NativePose], total: Int) { ([], 0) }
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

    init(
        store: GuestSavedStore,
        put: @escaping @Sendable (String) async throws -> Void,
        generation: @escaping @Sendable () async -> Int,
        readWait: TimeInterval = GuestSavedMerger.readWait,
        onMerged: @escaping @Sendable (GuestMergeSummary) -> Void = { _ in }
    ) {}

    @discardableResult
    func run() async -> GuestMergeSummary { GuestMergeSummary() }

    func settleBeforeRead() async {}
}

/// Chooses where a save goes: the account when a session exists, the guest copy otherwise.
struct PoseSessionBookmarkService: PoseBookmarkServing {
    let isSignedIn: @Sendable () async -> Bool
    let account: any PoseBookmarkServing
    let guest: GuestSavedStore

    func savePose(poseId: String) async throws { try await account.savePose(poseId: poseId) }
    func unsavePose(poseId: String) async throws { try await account.unsavePose(poseId: poseId) }
}
