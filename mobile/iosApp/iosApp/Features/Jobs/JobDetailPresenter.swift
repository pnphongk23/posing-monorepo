import Foundation
import SwiftUI

/// The pose detail a finished job opens. It exists from the tap, with the job's own name, and carries
/// the guide's load state so the destination can show it.
struct JobDetailRoute: Identifiable, Equatable {
    enum State: Equatable {
        case loading
        case loaded(NativePose)
        case failed(String)
    }

    var id: String { poseId }
    let poseId: String
    let name: String
    var state: State
}

@MainActor
final class JobDetailPresenter: ObservableObject, SessionScoped {
    @Published private(set) var route: JobDetailRoute?
    /// The in-flight guide request, exposed so a test can await it.
    private(set) var loadTask: Task<Void, Never>?

    private let loadGuide: @MainActor (String) async throws -> GuidePose
    private let baseURL: String
    private let cache: (any CreatedGuideCaching)?
    /// The device-copy generation now; taken before the guide request so a sign-out while it is on the wire
    /// drops the copy that request leads to.
    private let artGeneration: @MainActor () -> Int
    /// Called with every pose the detail shows, live or kept, and the generation taken before its request,
    /// so its art can be kept on the device.
    private let didLoad: (@MainActor (NativePose, Int) async -> Void)?
    /// The open detail names one Account's pose, so a session change closes it and drops a guide still
    /// on the wire.
    private let scope: SessionScope

    init(
        baseURL: String = AppConfig.shared.SERVER_BASE_URL,
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        cache: (any CreatedGuideCaching)? = nil,
        artGeneration: @escaping @MainActor () -> Int = { 0 },
        didLoad: (@MainActor (NativePose, Int) async -> Void)? = nil,
        loadGuide: @escaping @MainActor (String) async throws -> GuidePose
    ) {
        self.baseURL = baseURL
        self.cache = cache
        self.artGeneration = artGeneration
        self.didLoad = didLoad
        self.loadGuide = loadGuide
        self.scope = SessionScope.of(boundary)
        scope.adopt(self)
    }

    func resetForSessionChange(_ event: SessionEvent) {
        close()
    }

    /// Opens the detail at once with what the row already knows; the guide loads behind it. A second tap
    /// while a detail is open does nothing.
    func open(_ row: JobRow) {
        guard route == nil, let poseId = row.poseId else { return }
        route = JobDetailRoute(poseId: poseId, name: row.name, state: .loading)
        load(poseId)
    }

    func retry() {
        guard let route, case .failed = route.state else { return }
        self.route?.state = .loading
        load(route.poseId)
    }

    func close() {
        loadTask?.cancel()
        loadTask = nil
        route = nil
    }

    private func load(_ poseId: String) {
        let generation = artGeneration()
        loadTask = Task {
            let result = await resolve(poseId)
            // Back (or a different detail) may have happened while the request was out.
            guard !Task.isCancelled, route?.poseId == poseId else { return }
            // Before the state lands, so the art a purged cache lost is back in it by the first draw.
            if case .loaded(let pose) = result { await didLoad?(pose, generation) }
            guard !Task.isCancelled, route?.poseId == poseId else { return }
            route?.state = result
        }
    }

    /// The live guide when the server answers (and it is kept for offline); the kept guide when the
    /// device cannot reach the server; the server's own refusal otherwise.
    private func resolve(_ poseId: String) async -> JobDetailRoute.State {
        do {
            let pose = try await CreatedGuideLoader.load(poseId: poseId, baseURL: baseURL, cache: cache, fetch: loadGuide)
            return .loaded(pose)
        } catch let error as URLError where OfflineFailure.isConnectivity(error) {
            // A pose only the list has seen carries no photo or skeleton path, so it is not kept yet.
            if let kept = await cache?.cachedCreatedGuide(id: poseId), !kept.skeletonUrl.isEmpty {
                return .loaded(GuidePoseMapper.map(kept, baseURL: baseURL))
            }
            return .failed(JobDetailCopy.unavailableOffline)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

enum JobDetailCopy {
    /// A private pose never opened online has nothing on this device to show.
    static let unavailableOffline = OfflineCopy.availableWhenOnline
    static let offlineTitle = "You're offline"
    static let genericTitle = "Couldn't load this pose"

    /// Only the offline message is a connectivity failure; every other message is the failure's own.
    static func failureTitle(for message: String) -> String {
        message == unavailableOffline ? offlineTitle : genericTitle
    }
}

extension JobDetailPresenter {
    /// App wiring: the guide is kept in the catalogue, and its art on the device, for offline.
    static func keepingOffline(loadGuide: @escaping @MainActor (String) async throws -> GuidePose) -> JobDetailPresenter {
        JobDetailPresenter(
            cache: PoseCatalogCacheStore.shared,
            artGeneration: { CreatedPoseOffline.store.generation },
            didLoad: { await CreatedPoseOffline.keep($0, generation: $1) },
            loadGuide: loadGuide
        )
    }
}
