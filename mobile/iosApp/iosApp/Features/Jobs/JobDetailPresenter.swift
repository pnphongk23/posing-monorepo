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
final class JobDetailPresenter: ObservableObject {
    @Published private(set) var route: JobDetailRoute?
    /// The in-flight guide request, exposed so a test can await it.
    private(set) var loadTask: Task<Void, Never>?

    private let loadGuide: @MainActor (String) async throws -> GuidePose
    private let baseURL: String

    init(
        baseURL: String = AppConfig.shared.SERVER_BASE_URL,
        loadGuide: @escaping @MainActor (String) async throws -> GuidePose
    ) {
        self.baseURL = baseURL
        self.loadGuide = loadGuide
    }

    func open(_ row: JobRow) {
        guard let poseId = row.poseId else { return }
        loadTask = Task {
            do {
                let guide = try await loadGuide(poseId)
                route = JobDetailRoute(
                    poseId: poseId,
                    name: row.name,
                    state: .loaded(GuidePoseMapper.map(guide, baseURL: baseURL))
                )
            } catch {}
        }
    }

    func retry() {}

    func close() {
        route = nil
    }
}
