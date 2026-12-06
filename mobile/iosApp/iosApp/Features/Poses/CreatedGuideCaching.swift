import Foundation

/// What the private pose detail needs from the catalogue to keep a created pose for offline.
protocol CreatedGuideCaching: Sendable {
    func beginAccountScopedOperation() -> UInt64
    func cacheCreatedGuide(_ guide: GuidePose, epoch: UInt64) async -> Bool
    func cachedCreatedGuide(id: String) async -> GuidePose?
}

extension PoseCatalogCacheStore: CreatedGuideCaching {}

/// The one way a finished job's guide is fetched for display: the epoch is taken before the request, the
/// guide is kept in the catalogue, and the pose's art is kept on the device. Every path that opens a
/// created pose goes through it, so a pose opened from the result screen is as usable offline as one
/// opened from the jobs list.
enum CreatedGuideLoader {
    /// The mapped pose for a freshly fetched guide; throws what `fetch` throws.
    @MainActor
    static func load(
        poseId: String,
        baseURL: String,
        cache: (any CreatedGuideCaching)?,
        fetch: @MainActor (String) async throws -> GuidePose
    ) async throws -> NativePose {
        let epoch = cache?.beginAccountScopedOperation()
        let guide = try await fetch(poseId)
        if let cache, let epoch { _ = await cache.cacheCreatedGuide(guide, epoch: epoch) }
        return GuidePoseMapper.map(guide, baseURL: baseURL)
    }

    /// App wiring: the catalogue and device copy the app keeps.
    @MainActor
    static func loadAndKeep(
        poseId: String,
        fetch: @MainActor (String) async throws -> GuidePose
    ) async throws -> NativePose {
        let pose = try await load(
            poseId: poseId,
            baseURL: AppConfig.shared.SERVER_BASE_URL,
            cache: PoseCatalogCacheStore.shared,
            fetch: fetch
        )
        await CreatedPoseOffline.keep(pose)
        return pose
    }
}
