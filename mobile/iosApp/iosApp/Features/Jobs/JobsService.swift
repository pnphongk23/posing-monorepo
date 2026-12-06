import Foundation
import SwiftUI

enum JobsError: LocalizedError, Sendable, Equatable {
    case signInRequired
    case offline
    case invalidImage
    case imageTooLarge
    case invalidMetadata
    case extractPoseDisabled
    case notFound
    /// `402 PREMIUM_REQUIRED`: the server holds no entitlement for this Account.
    case premiumRequired
    /// `429 CREATE_QUOTA_EXCEEDED`: this month's allowance is spent.
    case quotaExceeded(CreateQuota?)
    /// `503 ENTITLEMENT_UNAVAILABLE`: the subscription could not be verified; trying again may work.
    case entitlementUnavailable
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .signInRequired:
            return "Sign-in required to manage jobs."
        case .offline:
            return "You're offline. Check your connection."
        case .invalidImage:
            return "Only JPEG and PNG images are supported. Choose another photo."
        case .imageTooLarge:
            return "Photo exceeds the 10 MB limit. Choose another photo."
        case .invalidMetadata:
            return "Please check the pose name and tags."
        case .extractPoseDisabled:
            return "Pose extraction is currently disabled."
        case .notFound:
            return "Job not found."
        case .premiumRequired:
            return "Premium is needed to create poses."
        case .quotaExceeded(let quota):
            return CreateQuotaCopy.limitReached(quota)
        case .entitlementUnavailable:
            return "Can't verify your subscription right now. Try again."
        case .serverError(let message):
            return message
        }
    }

    /// The paid-Create answers shared by upload and retry; `nil` for any other error.
    init?(createAnswer error: PoseAPIError) {
        switch error.code {
        // Only the server's own codes: a bare 402/429 can come from a proxy and means nothing about Premium or quota.
        case CreateErrorCodes.premiumRequired: self = .premiumRequired
        case CreateErrorCodes.quotaExceeded: self = .quotaExceeded(error.quota)
        case "429": self = .serverError("Too many requests. Try again in a moment.")
        case CreateErrorCodes.entitlementUnavailable: self = .entitlementUnavailable
        default: return nil
        }
    }
}

enum JobRowStatus: String, Sendable, Equatable {
    case queued
    case processing
    case failed
    case succeeded
}

/// The words the boards fix for the Jobs surface. One place owns them so a row, its accessibility
/// summary and a test cannot drift into three slightly different status lines.
///
/// Boards (`09-board03/06`): a finished row reads `Done · added to Poses`, a failed row reads
/// `Failed · <server message>` and a queued row the poll cannot move reads
/// `Queued · waiting for connection`. There is no percentage and no progress figure anywhere: the
/// server reports a job's stage, not a number, so the row never invents one.
enum JobsCopy {
    static let queued = "Queued"
    static let processing = "Processing"
    static let failed = "Failed"
    static let done = "Done"
    /// The second half of a succeeded row's status line.
    static let doneDetail = "added to Poses"
    /// The second half of a queued row's status line while the list cannot reach the server.
    static let waitingForConnection = "waiting for connection"
    static let offlineBanner = "You're offline. Progress resumes when you reconnect."
    /// The finished tab's empty state while offline with no created pose kept on this device.
    static let finishedEmptyOfflineMessage = "Poses you create will be kept here once they load online."
    static let finishedEmptyOffline = "You're offline. " + finishedEmptyOfflineMessage

    /// The banner on Created: poses kept on this device are shown, so it says that instead of promising progress.
    static func offlineBanner(showingKeptPoses: Bool) -> String {
        showingKeptPoses ? offlineBannerKeptPoses : offlineBanner
    }

    static let offlineBannerKeptPoses = "You're offline. Showing poses saved on this device."

    /// Board separator between the stage and its detail.
    static let statusSeparator = " · "

    static func statusLine(label: String, detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return label }
        return label + statusSeparator + detail
    }

    /// The server owns the failure phrase (`photo too dark`), so it is passed through — trimmed and
    /// collapsed to one line, and dropped entirely when the server sent nothing usable.
    static func failureDetail(_ message: String?) -> String? {
        guard let message else { return nil }
        let collapsed = message
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }
}

enum JobRowAction: String, Sendable, Equatable {
    case none
    case retry = "Retry"
    case viewPose = "View pose"
}

struct JobRow: Identifiable, Sendable, Equatable {
    var id: String { jobId }
    let jobId: String
    let name: String
    let status: JobRowStatus
    let statusLabel: String
    /// The second half of the status line: `added to Poses` for a succeeded job, the server's reason
    /// for a failed one, `nil` while a job is only queued or processing.
    let statusDetail: String?
    let action: JobRowAction
    let thumbnailUrl: String?
    let poseId: String?
    let errorMessage: String?
    let createdAt: String

    init(
        jobId: String,
        name: String,
        status: JobRowStatus,
        thumbnailUrl: String? = nil,
        poseId: String? = nil,
        errorMessage: String? = nil,
        createdAt: String = ""
    ) {
        self.jobId = jobId
        self.name = name
        self.status = status
        self.thumbnailUrl = thumbnailUrl
        self.poseId = poseId
        self.errorMessage = errorMessage
        self.createdAt = createdAt

        switch status {
        case .queued:
            self.statusLabel = JobsCopy.queued
            self.statusDetail = nil
            self.action = .none
        case .processing:
            self.statusLabel = JobsCopy.processing
            self.statusDetail = nil
            self.action = .none
        case .failed:
            self.statusLabel = JobsCopy.failed
            self.statusDetail = JobsCopy.failureDetail(errorMessage)
            self.action = .retry
        case .succeeded:
            self.statusLabel = JobsCopy.done
            self.statusDetail = JobsCopy.doneDetail
            self.action = .viewPose
        }
    }

    /// The row's status line, e.g. `Done · added to Poses` or plain `Processing`.
    var statusText: String {
        JobsCopy.statusLine(label: statusLabel, detail: statusDetail)
    }

    init(item: ExtractionJobListItem) {
        let parsedStatus: JobRowStatus = {
            switch item.status.lowercased() {
            case "queued": return .queued
            case "processing": return .processing
            case "succeeded": return .succeeded
            case "failed": return .failed
            default: return .processing
            }
        }()
        let fallbackName: String = {
            if let name = item.poseDraft?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            return "Untitled Pose"
        }()
        self.init(
            jobId: item.jobId,
            name: fallbackName,
            status: parsedStatus,
            thumbnailUrl: item.thumbnailUrl,
            poseId: item.poseId,
            errorMessage: item.errorMessage,
            createdAt: item.createdAt
        )
    }
}

enum JobWatchEvent: Sendable, Equatable {
    case status(PoseExtractionJobData)
    case offline
    case online
    case gone
}

enum JobsLoadState: Sendable, Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

@MainActor
protocol JobsServing: ObservableObject, AnyObject, Sendable {
    var inProgress: [JobRow] { get }
    var finished: [JobRow] { get }
    var activeCount: Int { get }
    var isOffline: Bool { get }
    var loadState: JobsLoadState { get }

    func refresh() async
    func startPolling()
    func stopPolling()
    func watchJob(id: String) -> AsyncStream<JobWatchEvent>
    func submit(image: Data, fileName: String, draft: PoseDraft) async throws -> String
    func retry(id: String) async throws
    func hide(id: String) async throws
    func getGuide(id: String) async throws -> GuidePose
}

@MainActor
final class JobsService: ObservableObject, JobsServing, SessionScoped {
    nonisolated static let maxImageSizeMB = 10

    @Published private(set) var inProgress: [JobRow] = []
    @Published private(set) var finished: [JobRow] = []
    @Published private(set) var activeCount: Int = 0
    @Published private(set) var isOffline: Bool = false
    @Published private(set) var loadState: JobsLoadState = .idle {
        didSet { if loadState != .loading { lastSettledLoadState = loadState } }
    }
    /// The last state a refresh (or a reset) left behind that was not `.loading`: what a cancelled
    /// refresh falls back to when nothing else is running.
    private var lastSettledLoadState: JobsLoadState = .idle

    private let api: PoseAPIService
    private let boundary: SessionBoundary
    /// Where finished poses are kept so Created still lists them offline.
    private let cache: PoseCatalogCacheStore?
    /// One fan-out per boundary: this service is one of its adopted models, so a session change clears
    /// the rows and a request that crossed it can no longer write.
    private let scope: SessionScope
    private var pollingTask: Task<Void, Never>?
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (UInt64) async -> Void
    private var lastRefreshAt: Date?
    private var refreshesInFlight = 0

    init(
        api: PoseAPIService = ServiceLocator.makePoseAPIService(),
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        cache: PoseCatalogCacheStore? = .shared,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }
    ) {
        self.api = api
        self.boundary = boundary
        self.cache = cache
        self.now = now
        self.sleep = sleep
        self.scope = SessionScope.of(boundary)
        scope.adopt(self)
    }

    deinit {
        pollingTask?.cancel()
    }

    /// The jobs belong to the Account on the server, so a session change drops every row: nothing may
    /// answer for the previous Account. A sign-in re-reads through the normal path.
    func resetForSessionChange(_ event: SessionEvent) {
        switch event {
        case .signedOut, .signInRequired:
            cancelPolling()
            inProgress = []
            finished = []
            activeCount = 0
            isOffline = false
            loadState = .idle
            lastRefreshAt = nil
            if let cache { Task { await cache.clearSavedState() } }
        case .signedIn:
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        // The catalogue write comes after the refresh has settled its state and its in-flight count: a
        // write that waits on the database must not leave `.loading` on screen behind it.
        if let pending = await performRefresh(), let cache {
            await keepFinishedPoses(pending.items, in: cache, epoch: pending.epoch)
        }
    }

    private struct PendingKeep {
        let items: [ExtractionJobListItem]
        let epoch: UInt64
    }

    private func performRefresh() async -> PendingKeep? {
        // The extraction kill switch owns the whole surface: while it is off this service is a
        // no-op that never puts a request on the wire, and it cannot paint rows the flag says the
        // build may not show. Without this guard a flag-off install still called
        // `listMyExtractJobs` on every `.signedIn` and on every poll tick.
        guard AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled) else {
            activeCount = 0
            inProgress = []
            finished = []
            isOffline = false
            loadState = .idle
            return nil
        }
        // A refresh that was on the wire during a session change must not write the previous
        // Account's rows over the cleared state (the hand-written observer had no such check).
        let ticket = await scope.beginRequest()
        let cacheEpoch = cache?.beginAccountScopedOperation()
        guard await boundary.hasStoredSession() else {
            guard await scope.isValid(ticket) else { return nil }
            activeCount = 0
            inProgress = []
            finished = []
            loadState = .idle
            return nil
        }
        guard await scope.isValid(ticket) else { return nil }

        refreshesInFlight += 1
        defer { refreshesInFlight -= 1 }
        loadState = .loading
        var pending: PendingKeep?
        do {
            let response = try await listJobsRetryingTransientFailure(ticket: ticket)
            guard await scope.isValid(ticket) else { return nil }
            lastRefreshAt = now()
            isOffline = false
            let allRows = response.data.map(JobRow.init(item:))
            var nextInProgress: [JobRow] = []
            var nextFinished: [JobRow] = []
            for row in allRows {
                switch row.status {
                case .queued, .processing:
                    nextInProgress.append(row)
                case .succeeded, .failed:
                    nextFinished.append(row)
                }
            }
            inProgress = nextInProgress
            finished = nextFinished
            activeCount = inProgress.count
            loadState = .loaded
            if cache != nil, let cacheEpoch { pending = PendingKeep(items: response.data, epoch: cacheEpoch) }
        } catch let error as PoseAPIError {
            guard await scope.isValid(ticket) else { return nil }
            if error.isUnauthorized {
                activeCount = 0
                inProgress = []
                finished = []
                loadState = .idle
            } else {
                loadState = .failed(error.message)
            }
        } catch let error as URLError {
            guard await scope.isValid(ticket) else { return nil }
            // A refresh that SwiftUI or the poll loop cancelled never reached the network, so it says
            // nothing about connectivity: leave the banner, the rows and the load state as they were.
            if error.code == .cancelled || Task.isCancelled {
                restoreLoadState()
                return nil
            }
            isOffline = true
            // Preserve the rows on screen; a cold start has none, so what an earlier online run kept
            // on the device stands in for them.
            if finished.isEmpty { await restoreKeptPoses(ticket: ticket) }
            loadState = .loaded
        } catch is CancellationError {
            guard await scope.isValid(ticket) else { return nil }
            restoreLoadState()
        } catch {
            guard await scope.isValid(ticket) else { return nil }
            loadState = .failed(error.localizedDescription)
        }
        return pending
    }

    /// Keeps the succeeded jobs' poses so Created still lists them offline. A pose whose detail was
    /// opened before keeps the richer fields that open stored; the list only knows the name and thumbnail.
    private func keepFinishedPoses(_ items: [ExtractionJobListItem], in cache: PoseCatalogCacheStore, epoch: UInt64) async {
        let known = Dictionary(
            (await cache.cachedCreatedGuides()).map { ($0.poseId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let guides: [GuidePose] = items.compactMap { item in
            guard item.status.lowercased() == "succeeded", let poseId = item.poseId else { return nil }
            let row = JobRow(item: item)
            let before = known[poseId]
            return GuidePose(
                poseId: poseId, ownerAccountId: nil, name: row.name,
                description: before?.description ?? item.poseDraft?.description,
                tags: before?.tags ?? item.poseDraft?.tags ?? [],
                difficulty: before?.difficulty, bodyParts: before?.bodyParts,
                status: "", originalUrl: before?.originalUrl,
                skeletonUrl: before?.skeletonUrl ?? "",
                thumbnailUrl: item.thumbnailUrl ?? before?.thumbnailUrl ?? "",
                currentJobId: item.jobId, createdAt: item.createdAt, updatedAt: item.updatedAt
            )
        }
        _ = await cache.cacheCreatedGuides(guides, replacingAll: true, epoch: epoch)
    }

    private func restoreKeptPoses(ticket: SessionTicket) async {
        guard let cache else { return }
        let kept = await cache.cachedCreatedGuides()
        guard await scope.isValid(ticket), finished.isEmpty else { return }
        finished = kept.map {
            JobRow(
                jobId: $0.currentJobId ?? $0.poseId, name: $0.name, status: .succeeded,
                thumbnailUrl: $0.thumbnailUrl.isEmpty ? nil : $0.thumbnailUrl,
                poseId: $0.poseId, createdAt: $0.createdAt ?? ""
            )
        }
    }

    /// A cancelled refresh leaves `.loading` only when it was the last one running and its spinner is
    /// still on screen: a newer refresh that already wrote `.loaded` or `.failed` owns the state, and a
    /// refresh still on the wire keeps the list loading.
    private func restoreLoadState() {
        guard refreshesInFlight == 1, loadState == .loading else { return }
        loadState = lastSettledLoadState
    }

    /// A request fired as the app comes back often rides a keep-alive connection iOS has already
    /// dropped (`-1005`) or times out while the radio wakes (`-1001`). Those heal on the next request,
    /// so the list is asked once more before the failure counts as offline. A failure that is certain
    /// to be a missing network (`notConnectedToInternet`, `dataNotAllowed`, host unreachable…) is not retried.
    private func listJobsRetryingTransientFailure(ticket: SessionTicket) async throws -> ExtractionJobListResponse {
        do {
            return try await api.listMyExtractJobs(limit: 50)
        } catch let error as URLError where Self.isTransient(error) && !Task.isCancelled {
            guard await scope.isValid(ticket) else { throw error }
            return try await api.listMyExtractJobs(limit: 50)
        }
    }

    private static func isTransient(_ error: URLError) -> Bool {
        error.code == .networkConnectionLost || error.code == .timedOut
    }

    /// Create and Library › Created both poll; SwiftUI does not order one's `onDisappear` before the
    /// other's `onAppear`, so each screen holds a reference and the loop ends with the last one.
    private var pollingClients = 0

    func startPolling() {
        pollingClients += 1
        // Flag off means no poll loop at all — not a loop whose body is skipped — so a kill-switched
        // build issues zero list requests while the Jobs surface is on screen. A flag that turns on
        // later starts polling from the next `startPolling()` (the Jobs screen on appear).
        guard AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled) else { return }
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            // Restarting after a detail was popped must not repeat a refresh that just landed.
            if let wait = self?.secondsUntilStale(), wait > 0, let sleep = self?.sleep {
                await sleep(UInt64(wait * 1_000_000_000))
            }
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                await self.sleep(Self.pollIntervalNanoseconds)
            }
        }
    }

    private static let pollIntervalNanoseconds: UInt64 = 5_000_000_000

    /// How long the last successful refresh stays fresh; `nil` when there is none.
    private func secondsUntilStale() -> TimeInterval? {
        guard let lastRefreshAt else { return nil }
        let interval = TimeInterval(Self.pollIntervalNanoseconds) / 1_000_000_000
        // A wall clock that moved backwards must not stretch the wait beyond one poll interval.
        return min(interval - now().timeIntervalSince(lastRefreshAt), interval)
    }

    func stopPolling() {
        pollingClients = max(0, pollingClients - 1)
        if pollingClients == 0 { cancelPolling() }
    }

    private func cancelPolling() {
        pollingClients = 0
        pollingTask?.cancel()
        pollingTask = nil
    }

    nonisolated func watchJob(id: String) -> AsyncStream<JobWatchEvent> {
        AsyncStream { continuation in
            let task = Task {
                var wasOffline = false
                while !Task.isCancelled {
                    let hasSession = await self.boundary.hasStoredSession()
                    guard hasSession else {
                        continuation.finish()
                        return
                    }

                    do {
                        let response = try await self.api.getPoseExtractionJob(jobId: id)
                        if wasOffline {
                            wasOffline = false
                            continuation.yield(.online)
                        }
                        let jobData = response.data
                        continuation.yield(.status(jobData))
                        let statusLower = jobData.status.lowercased()
                        if statusLower == "succeeded" || statusLower == "failed" {
                            continuation.finish()
                            return
                        }
                    } catch let error as PoseAPIError {
                        // NIT #1: Treat 404 / NOT_FOUND / JOB_NOT_FOUND as terminal .gone
                        if error.code == "404" || error.code == "NOT_FOUND" || error.code == "JOB_NOT_FOUND" {
                            continuation.yield(.gone)
                            continuation.finish()
                            return
                        }
                        if error.isUnauthorized {
                            continuation.finish()
                            return
                        }
                    } catch is URLError {
                        wasOffline = true
                        continuation.yield(.offline)
                    } catch {
                        // Other non-fatal errors: keep polling
                    }

                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func submit(image: Data, fileName: String, draft: PoseDraft) async throws -> String {
        guard await boundary.hasStoredSession() else {
            throw JobsError.signInRequired
        }

        do {
            let response = try await api.startPoseExtraction(imageBytes: image, fileName: fileName, draft: draft)
            Task { await self.refresh() }
            return response.data.jobId
        } catch is URLError {
            throw JobsError.offline
        } catch let apiError as PoseAPIError {
            if apiError.isUnauthorized {
                throw JobsError.signInRequired
            }
            switch apiError.code {
            case "INVALID_IMAGE":
                throw JobsError.invalidImage
            case "IMAGE_TOO_LARGE", "413":
                throw JobsError.imageTooLarge
            case "INVALID_METADATA":
                throw JobsError.invalidMetadata
            default:
                throw JobsError(createAnswer: apiError) ?? JobsError.serverError(apiError.message)
            }
        } catch {
            throw JobsError.serverError(error.localizedDescription)
        }
    }

    func retry(id: String) async throws {
        guard AppConfig.canExtractPose(isEnabled: AppConfig.shared.isExtractPoseEnabled) else {
            throw JobsError.extractPoseDisabled
        }
        guard await boundary.hasStoredSession() else {
            throw JobsError.signInRequired
        }
        guard !isOffline else {
            throw JobsError.offline
        }

        do {
            _ = try await api.retryExtractJob(id: id)
        } catch let apiError as PoseAPIError {
            // No quota applies to a retry, but the same 402 / 503 answers do.
            throw JobsError(createAnswer: apiError) ?? apiError
        }
        await refresh()
    }

    func hide(id: String) async throws {
        guard await boundary.hasStoredSession() else {
            throw JobsError.signInRequired
        }
        guard !isOffline else {
            throw JobsError.offline
        }

        try await api.hideExtractJob(id: id)
        finished.removeAll { $0.jobId == id }
    }

    func getGuide(id: String) async throws -> GuidePose {
        try await api.getGuide(id: id)
    }
}
