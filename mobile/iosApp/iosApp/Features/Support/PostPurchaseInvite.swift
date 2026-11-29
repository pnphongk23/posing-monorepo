import Foundation

/// The one-time invitation to create an account, offered right after a guest's first purchase.
///
/// A purchase never needs an account (App Review 5.1.1(v)), so this is the only moment the app says what an
/// account adds: Premium on the customer's other devices. It is offered once per install, can be closed, and
/// stands in front of nothing.
///
/// The paywall cover is closed by the root as soon as Premium arrives, which can be before the paywall model
/// sees its own purchase result. So the offer is *armed* before the store is touched: while it is armed or
/// shown, `holdsPaywallOpen` keeps the cover up, and the paywall closes it itself once the invite is answered.
@MainActor
final class PostPurchaseInvite: ObservableObject {
    static let shared = PostPurchaseInvite()

    static let title = "Premium is active"
    static let message = "Create an account to use Premium on your other devices."
    static let createTitle = "Create account or sign in"
    static let notNowTitle = "Not now"

    static let shownDefaultsKey = "postPurchaseInviteShown"

    /// True while the invite is on screen.
    @Published private(set) var isOffered = false
    /// True from the start of an eligible purchase until its result is known.
    @Published private(set) var isArmed = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private(set) var hasBeenOffered: Bool {
        get { defaults.bool(forKey: Self.shownDefaultsKey) }
        set { defaults.set(newValue, forKey: Self.shownDefaultsKey) }
    }

    /// The cover must stay up from the moment a purchase that may end in the invite starts, until the
    /// invite is answered.
    var holdsPaywallOpen: Bool { isArmed || isOffered }

    /// A purchase is about to start. Only a guest on a build with accounts, who was never invited, can be
    /// offered one. Restore never calls this.
    func purchaseWillStart(isGuest: Bool, accountsAvailable: Bool) {
        isArmed = isGuest && accountsAvailable && !hasBeenOffered
    }

    /// The purchase ended. A confirmed entitlement turns the armed offer into the shown invite, and the
    /// shown flag is written now so no later purchase or restore can offer it again.
    func purchaseDidFinish(entitled: Bool) {
        let offer = isArmed && entitled
        isArmed = false
        if offer {
            hasBeenOffered = true
            isOffered = true
        }
    }

    /// The customer answered ("Not now", or finished signing in).
    func resolve() {
        isOffered = false
    }
}
