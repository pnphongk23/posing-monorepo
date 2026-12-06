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
    /// The open detail names one Account's pose, so a session change closes it and drops a guide still
    /// on the wire.
    private let scope: SessionScope

    init(
        baseURL: String = AppConfig.shared.SERVER_BASE_URL,
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        cache: (any CreatedGuideCaching)? = nil,
        loadGuide: @escaping @MainActor (String) async throws -> GuidePose
    ) {
        self.baseURL = baseURL
        self.cache = cache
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
        loadTask = Task {
            let result: JobDetailRoute.State
            do {
                result = .loaded(GuidePoseMapper.map(try await loadGuide(poseId), baseURL: baseURL))
            } catch {
                result = .failed(error.localizedDescription)
            }
            // Back (or a different detail) may have happened while the request was out.
            guard !Task.isCancelled, route?.poseId == poseId else { return }
            route?.state = result
        }
    }
}
