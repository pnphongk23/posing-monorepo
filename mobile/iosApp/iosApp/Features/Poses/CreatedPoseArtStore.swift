import CryptoKit
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Downsampled copies of a user's created poses, kept outside Caches so iOS does not purge them.
///
/// One folder per Account (named by a hash, never the Account id) holding one folder per pose. The
/// store is bounded by bytes and pose count; the pose viewed longest ago goes first, and the pose just
/// written is never the one evicted. The copy is re-creatable from the server, so it is excluded from
/// backup.
final class CreatedPoseArtStore: @unchecked Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case hero, overlay
    }

    static let defaultMaxBytes = 50_000_000
    static let defaultMaxPoses = 30
    private static let containerName = "created-art"

    let maxBytes: Int
    let maxPoses: Int

    private let root: URL
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private let fileManager = FileManager.default
    private var generationCount = 0

    init(
        rootDirectory: URL,
        maxBytes: Int = CreatedPoseArtStore.defaultMaxBytes,
        maxPoses: Int = CreatedPoseArtStore.defaultMaxPoses,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.root = rootDirectory
        self.maxBytes = maxBytes
        self.maxPoses = maxPoses
        self.now = now
    }

    /// Application Support, which iOS keeps under storage pressure (unlike Caches).
    static var defaultBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static func rootDirectory(accountId: String, base: URL) -> URL {
        base.appendingPathComponent(containerName, isDirectory: true)
            .appendingPathComponent(digest(accountId), isDirectory: true)
    }

    /// A session change drops every Account's copy, not only the current one.
    static func removeAllAccounts(base: URL) {
        try? FileManager.default.removeItem(at: base.appendingPathComponent(containerName, isDirectory: true))
    }

    var totalBytes: Int {
        lock.withLock { poseFolders().reduce(0) { $0 + size(of: $1) } }
    }

    /// Bumped by every `removeAll`. A copy that began before a wipe carries the older number and is dropped
    /// when it lands, so a session change is never undone by a write that was already in flight.
    var generation: Int {
        lock.withLock { generationCount }
    }

    var poseCount: Int {
        lock.withLock { poseFolders().count }
    }

    /// `generation` is the store's generation when the caller began; a write from before a `removeAll` is
    /// skipped. `nil` writes unconditionally.
    func write(_ data: Data, kind: Kind, poseId: String, generation: Int? = nil) throws {
        try lock.withLock {
            if let generation, generation != generationCount { return }
            let folder = folder(for: poseId)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            excludeFromBackup()
            try data.write(to: file(kind, in: folder), options: .atomic)
            touch(folder)
            evict(keeping: folder)
        }
    }

    func read(kind: Kind, poseId: String) -> Data? {
        lock.withLock {
            let folder = folder(for: poseId)
            guard let data = try? Data(contentsOf: file(kind, in: folder)) else { return nil }
            touch(folder)
            return data
        }
    }

    func contains(kind: Kind, poseId: String) -> Bool {
        lock.withLock { fileManager.fileExists(atPath: file(kind, in: folder(for: poseId)).path) }
    }

    func removeAll() {
        lock.withLock {
            generationCount += 1
            try? fileManager.removeItem(at: root)
        }
    }

    /// A JPEG whose long edge is at most `maxLongEdge` pixels, never larger than the source; `nil` for
    /// bytes that are not an image.
    static func downsampledJPEG(from data: Data, maxLongEdge: CGFloat, quality: CGFloat = 0.8) -> Data? {
        downsampled(data, maxLongEdge: maxLongEdge, type: .jpeg, quality: quality)
    }

    /// The same for line art, which is drawn from its transparency and so cannot become a JPEG.
    static func downsampledPNG(from data: Data, maxLongEdge: CGFloat) -> Data? {
        downsampled(data, maxLongEdge: maxLongEdge, type: .png, quality: 1)
    }

    private static func downsampled(_ data: Data, maxLongEdge: CGFloat, type: UTType, quality: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), maxLongEdge)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let encoding: [CFString: Any] = type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: quality] : [:]
        CGImageDestinationAddImage(destination, image, encoding as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    // MARK: - Layout

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func folder(for poseId: String) -> URL {
        root.appendingPathComponent(Self.digest(poseId), isDirectory: true)
    }

    private func file(_ kind: Kind, in folder: URL) -> URL {
        folder.appendingPathComponent("\(kind.rawValue).img")
    }

    private func poseFolders() -> [URL] {
        let urls = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    private func size(of folder: URL) -> Int {
        let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    /// The folder's modification date doubles as "last viewed", driven by the injected clock.
    private func touch(_ folder: URL) {
        try? fileManager.setAttributes([.modificationDate: now()], ofItemAtPath: folder.path)
    }

    private func lastViewed(_ folder: URL) -> Date {
        (try? fileManager.attributesOfItem(atPath: folder.path)[.modificationDate] as? Date) ?? .distantPast
    }

    private func excludeFromBackup() {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var container = root
        try? container.setResourceValues(values)
        var parent = root.deletingLastPathComponent()
        try? parent.setResourceValues(values)
    }

    private func evict(keeping keep: URL) {
        var folders = poseFolders()
        var total = folders.reduce(0) { $0 + size(of: $1) }
        let oldestFirst = folders.filter { $0 != keep }.sorted { lastViewed($0) < lastViewed($1) }
        var candidates = oldestFirst[...]
        while total > maxBytes || folders.count > maxPoses, let victim = candidates.first {
            candidates = candidates.dropFirst()
            total -= size(of: victim)
            try? fileManager.removeItem(at: victim)
            folders.removeAll { $0 == victim }
        }
    }
}
