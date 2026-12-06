import UIKit

/// Downsampled copies of a user's created poses, kept outside Caches so iOS does not purge them.
final class CreatedPoseArtStore: @unchecked Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case hero, overlay, thumbnail
    }

    let maxBytes: Int
    let maxPoses: Int

    init(
        rootDirectory: URL,
        maxBytes: Int = 0,
        maxPoses: Int = 0,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.maxBytes = maxBytes
        self.maxPoses = maxPoses
    }

    var totalBytes: Int { 0 }
    var poseCount: Int { 0 }

    static func rootDirectory(accountId: String, base: URL) -> URL { base }

    static func removeAllAccounts(base: URL) {}

    func write(_ data: Data, kind: Kind, poseId: String) throws {}

    func read(kind: Kind, poseId: String) -> Data? { nil }

    func removeAll() {}

    static func downsampledJPEG(from data: Data, maxLongEdge: CGFloat, quality: CGFloat = 0.8) -> Data? { nil }
}
