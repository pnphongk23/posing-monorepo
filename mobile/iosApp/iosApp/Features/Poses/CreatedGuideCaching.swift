import Foundation

/// What the private pose detail needs from the catalogue to keep a created pose for offline.
protocol CreatedGuideCaching: Sendable {
    func beginAccountScopedOperation() -> UInt64
    func cacheCreatedGuide(_ guide: GuidePose, epoch: UInt64) async -> Bool
    func cachedCreatedGuide(id: String) async -> GuidePose?
}

extension PoseCatalogCacheStore: CreatedGuideCaching {
    func cacheCreatedGuides(_ guides: [GuidePose], replacingAll: Bool, epoch: UInt64) async -> Bool {
        false
    }

    func cacheCreatedGuide(_ guide: GuidePose, epoch: UInt64) async -> Bool {
        false
    }

    func cachedCreatedGuide(id: String) async -> GuidePose? {
        nil
    }

    func cachedCreatedGuides() async -> [GuidePose] {
        []
    }
}
