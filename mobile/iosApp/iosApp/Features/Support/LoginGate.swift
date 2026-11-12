import SwiftUI

/// The one place that decides whether the app opens on the sign-in screen.
///
/// The app needs an account: Premium and saved poses belong to it. The remote `account_enabled`
/// switch stays a real rollback, though — with it off there are no account surfaces to sign in with,
/// so a gate would lock everyone out. Keep the decision here so it can change in one place.
enum LoginGateRule {
    /// What the remote `account_enabled` switch is known to say.
    ///
    /// `unknown` is a fresh install that has neither a cached config nor a fetched one yet. It must
    /// not read as "off": the first paint would show the whole app and then swap the gate in.
    enum AccountSwitch: Equatable, Sendable {
        case unknown
        case enabled
        case disabled
    }

    static func needsSignIn(accountSwitch: AccountSwitch, hasSession: Bool) -> Bool {
        guard accountSwitch != .disabled else { return false }
        return !hasSession
    }
}

extension LoginGateRule.AccountSwitch {
    init(_ config: AppConfig) {
        guard config.isAccountFeatureKnown else {
            self = .unknown
            return
        }
        self = config.isAccountFeatureEnabled ? .enabled : .disabled
    }
}

/// Whether a session is stored, as the gate sees it.
///
/// The first answer is read synchronously from the credential store while the model is created, so a
/// launch with a stored session (offline too) opens on the app without ever drawing the gate. Later
/// answers follow the boundary: sign-out, a refresh token that failed for good (the boundary clears
/// the session) and sign-in all arrive as events, and each one re-reads storage.
@MainActor
final class LoginGateModel: ObservableObject {
    @Published private(set) var hasSession: Bool

    private let boundary: SessionBoundary
    private let accountSwitch: () -> LoginGateRule.AccountSwitch
    private var task: Task<Void, Never>?

    init(
        boundary: SessionBoundary = ServiceLocator.sessionBoundary,
        accountSwitch: @escaping () -> LoginGateRule.AccountSwitch = { LoginGateRule.AccountSwitch(AppConfig.shared) }
    ) {
        self.boundary = boundary
        self.accountSwitch = accountSwitch
        self.hasSession = boundary.hasStoredSessionNow()
    }

    deinit {
        task?.cancel()
    }

    /// Read at the moment of asking: the switch can arrive after launch.
    var needsSignIn: Bool {
        LoginGateRule.needsSignIn(accountSwitch: accountSwitch(), hasSession: hasSession)
    }

    func start() {
        guard task == nil else { return }
        task = boundary.observeSessions(
            onStart: { [weak self] in await self?.refresh() },
            onEvent: { [weak self] _ in await self?.refresh() }
        )
    }

    private func refresh() async {
        hasSession = await boundary.hasStoredSession()
    }
}

/// Puts the sign-in screen in front of the app until there is a session.
///
/// The two sides are swapped rather than layered, so nothing the app had open (a paywall, a sheet,
/// a pushed screen) survives a sign-out, and the next account starts from the Poses tab.
struct LoginGatedRoot<Content: View>: View {
    @StateObject private var gate: LoginGateModel
    private let content: () -> Content

    init(
        gate: @autoclosure @escaping () -> LoginGateModel = LoginGateModel(),
        @ViewBuilder content: @escaping () -> Content
    ) {
        _gate = StateObject(wrappedValue: gate())
        self.content = content
    }

    var body: some View {
        root.task { gate.start() }
    }

    @ViewBuilder private var root: some View {
        if gate.needsSignIn {
            LoginGateScreen()
        } else {
            content()
        }
    }
}

enum LoginGateCopy {
    static let message = "Create an account or sign in to keep your Premium and poses with you."
    static let emailTitle = "Continue with email"
    static let root = "gate.root"
    static let apple = "signin.apple"
    static let google = "signin.google"
    static let email = PaywallAccessibilityID.signInEmail
    static let error = "gate.error"
}

/// The first screen of a signed-out app: Apple first (guideline 4.8), then Google, then email.
/// A successful sign-in needs no navigation here — it changes the session, and the gate follows it.
struct LoginGateScreen: View {
    @StateObject private var google = SignInPromptModel()
    @StateObject private var apple = AppleSignInModel()
    @StateObject private var emailAttempt = EmailSignInModel()
    @State private var showsEmailSignIn = false

    private let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "posing"

    private var isBusy: Bool { google.isAuthenticating || apple.isAuthenticating }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: AP.Space.space24) {
                    VStack(alignment: .leading, spacing: AP.Space.space12) {
                        Text(appName)
                            .font(AP.Font.title)
                            .foregroundStyle(AP.Color.primaryText)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("gate.title")
                        Text(LoginGateCopy.message)
                            .font(AP.Font.body)
                            .foregroundStyle(AP.Color.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("gate.message")
                    }
                    failureNotice
                    VStack(spacing: AP.Space.space12) {
                        ContinueWithAppleButton(isAuthenticating: apple.isAuthenticating) {
                            Task { _ = await apple.signIn() }
                        }
                        .disabled(google.isAuthenticating)
                        .accessibilityIdentifier(LoginGateCopy.apple)
                        ContinueWithGoogleButton(isAuthenticating: google.isAuthenticating) {
                            Task { _ = await google.continueWithGoogle() }
                        }
                        .disabled(apple.isAuthenticating)
                        .accessibilityIdentifier(LoginGateCopy.google)
                        Button { showsEmailSignIn = true } label: {
                            HStack(spacing: AP.Space.space12) {
                                Image(systemName: "envelope").font(AP.Font.body)
                                Text(LoginGateCopy.emailTitle)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .buttonStyle(APSecondaryButtonStyle())
                        .disabled(isBusy)
                        .accessibilityLabel(LoginGateCopy.emailTitle)
                        .accessibilityIdentifier(LoginGateCopy.email)
                    }
                }
                .padding(.horizontal, AP.Space.space16)
                .padding(.top, AP.Space.space32)
                .padding(.bottom, AP.Space.space16)
            }
            consentLine
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AP.Color.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(LoginGateCopy.root)
        // Success is the session changing, which swaps this screen out; the sheet closes itself.
        .emailSignInSheet(model: emailAttempt, isPresented: $showsEmailSignIn, intentLine: LoginGateCopy.message)
    }

    /// One card for whichever provider failed last; Apple's copy already says what to do next.
    @ViewBuilder private var failureNotice: some View {
        if let error = apple.error {
            SupportNoticeCard(notice: SupportNotice(title: "Couldn't sign in with Apple", message: error, action: nil))
                .accessibilityIdentifier(LoginGateCopy.error)
        } else if google.error != nil {
            SupportNoticeCard(
                notice: SupportNotice(
                    title: SignInPromptStateCopy.failureTitle,
                    message: SignInPromptStateCopy.failureMessage,
                    action: nil
                )
            )
            .accessibilityIdentifier(LoginGateCopy.error)
        }
    }

    private var consentLine: some View {
        Text(consentText)
            .font(AP.Font.caption)
            .foregroundStyle(AP.Color.secondaryText)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, AP.Space.space16)
            .padding(.vertical, AP.Space.space12)
            .accessibilityLabel("By continuing you agree to the Terms of Use and Privacy Policy.")
            .accessibilityIdentifier("gate.consent")
    }

    private var consentText: AttributedString {
        var text = AttributedString("By continuing you agree to the ")
        text.append(link("Terms of Use", SupportDestinations.termsOfServiceURL))
        text.append(AttributedString(" and "))
        text.append(link("Privacy Policy", SupportDestinations.privacyPolicyURL))
        text.append(AttributedString("."))
        return text
    }

    private func link(_ title: String, _ url: URL?) -> AttributedString {
        var part = AttributedString(title)
        part.foregroundColor = AP.Color.accentText
        part.underlineStyle = .single
        if let url { part.link = url }
        return part
    }
}
