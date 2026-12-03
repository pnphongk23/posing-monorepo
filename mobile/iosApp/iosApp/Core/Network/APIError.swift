import Foundation

struct PoseAPIError: Error, Sendable {
    let code: String
    let message: String
    /// Set on `429 CREATE_QUOTA_EXCEEDED`.
    var quota: CreateQuota?
}

/// The server's answers about paid Create, as they arrive in an error body.
enum CreateErrorCodes {
    static let premiumRequired = "PREMIUM_REQUIRED"
    static let quotaExceeded = "CREATE_QUOTA_EXCEEDED"
    /// `503`: the server could not verify the subscription. Not "not premium": retry, never the paywall.
    static let entitlementUnavailable = "ENTITLEMENT_UNAVAILABLE"
}

/// The monthly Create allowance behind `429 CREATE_QUOTA_EXCEEDED {limit, used, resetsAt}`.
///
/// Read tolerantly, because this contract is still moving: each field may be absent, a number may
/// arrive as a string, and the fields may sit inside `error` or beside it. A missing field degrades
/// the message, it never fails the decode of the error itself.
struct CreateQuota: Sendable, Equatable {
    var limit: Int?
    var used: Int?
    /// ISO-8601 instant at which the allowance renews.
    var resetsAt: String?

    init(limit: Int? = nil, used: Int? = nil, resetsAt: String? = nil) {
        self.limit = limit
        self.used = used
        self.resetsAt = resetsAt
    }

    /// `nil` when the container holds none of the fields.
    init?(from decoder: Decoder) {
        guard let container = try? decoder.container(keyedBy: Key.self) else { return nil }
        func int(_ key: Key) -> Int? {
            if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
            if let text = try? container.decodeIfPresent(String.self, forKey: key) { return Int(text) }
            return nil
        }
        self.init(
            limit: int(.limit),
            used: int(.used),
            resetsAt: (try? container.decodeIfPresent(String.self, forKey: .resetsAt)) ?? nil
        )
        if limit == nil, used == nil, resetsAt == nil { return nil }
    }

    private enum Key: String, CodingKey { case limit, used, resetsAt }

    var resetDate: Date? {
        guard let resetsAt else { return nil }
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: resetsAt) ?? ISO8601DateFormatter().date(from: resetsAt)
    }
}

/// What the user reads when the monthly allowance is spent.
enum CreateQuotaCopy {
    static func limitReached(_ quota: CreateQuota?, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let spent: String
        if let limit = quota?.limit {
            spent = "You've used all \(limit) new poses for this month."
        } else {
            spent = "You've reached this month's limit for new poses."
        }
        guard let date = quota?.resetDate else { return spent }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return "\(spent) More arrive on \(formatter.string(from: date))."
    }
}

enum UnauthorizedCodes {
    static let all: Set<String> = ["UNAUTHORIZED", "401", "AUTH_FAILED"]

    static func contains(_ code: String?) -> Bool {
        guard let code else { return false }
        return all.contains(code)
    }
}

extension PoseAPIError {
    var isUnauthorized: Bool { UnauthorizedCodes.contains(code) }
}

enum APIClientError: Error, Sendable {
    case invalidURL
    case cancelled
    case httpStatus(Int)
    case decodingFailed
}


/// A deletion that needs one more Apple step before it can proceed. This is not a user-facing
/// failure: the Account model runs the Apple sheet and retries exactly once.
enum AccountDeletionError: Error, Equatable, Sendable {
    case appleReauthRequired
    case appleIdentityMismatch

    init?(apiError: PoseAPIError) {
        switch apiError.code {
        case "APPLE_REAUTH_REQUIRED": self = .appleReauthRequired
        case "APPLE_IDENTITY_MISMATCH": self = .appleIdentityMismatch
        default: return nil
        }
    }
}
