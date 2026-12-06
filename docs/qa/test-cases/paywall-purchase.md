# Paywall and purchase (FEAT-011) — **paywall C**, build 1.1 (20)

Business behaviour of the paid surface: what the user is offered, what the app may claim about it, and what
happens while the App Store is talking. Premium unlocks **capture with the full pose camera** and nothing
else — no free first capture, no quota, no offline library — and a purchase is account-bound, so a signed-out
user is asked to sign in before buying.

Source of truth: **`docs/design-reference/paywall-c/README.md`** (layout, copy, states, ids), cross-checked
against the committed `PaywallScreen.swift` / `PaywallModel.swift` at `1256c4f` with `git grep`. Every id
below was verified present in that source. Two things are worth stating up front because they were carried
from the earlier CRO handoff and are **not** what shipped:

- **There is no A/B arm.** The shipped paywall replaces the old body for *everyone*: no `paywall_variant`, no
  control layout, no stickiness to test. `paywall_enabled` is still the only switch, default **off**. So no
  case, flow or analytics expectation exists for a variant split.
- **A cancelled purchase is not silent.** The README's state table and `PaywallModel.statusMessage`
  (`PaywallModel.swift:473`) both put **"Purchase cancelled. No access was granted."** on the status line.
  What a cancel does *not* get is an error card and a retry. (`TC-PAY-013` below is written that way; the
  current committed flow still asserts total silence and must be flipped when it is re-pointed.)

**Two kinds of assertion:** *Sim* = provable on a Debug-Dev simulator with the Test Store key (structure,
order, wiring, states); *Device* = needs TestFlight or a physical iPhone SE (a Release build on a simulator
resolves no StoreKit products; SE geometry, real status bar and VoiceOver are hardware).

## Layout order (top → bottom) — **build 21 compact**

| # | Block | On screen | Notes |
|---|---|---|---|
| 1 | Hero photo, full bleed under the status bar, top scrim + bottom fade, no motion | first frame | Height is the 0.28 share of the container, capped so everything below still fits one screen: `min(0.28 × container, container − 527)`, clamped 118–312 pt — 261 pt on a 932 pt container, ~150 on a 6.1", **~120 on an SE** |
| 2 | Close X, 44 pt, top-trailing | **first frame, never delayed** | the only way out of the cover |
| 3 | Headline "Pick a pose." + "Match it. Shoot." (two fragments) | first frame | no one-word orphan at 375 pt |
| 4 | Numbered steps 1–3, **one line each** at caption size · 1 "Pick a pose — Browse and save poses for free." · 2 "Match the outline — The guide shows on your live camera." · 3 "Shoot — Premium unlocks the shutter with the full pose camera." | **first frame at the default size**, scrolls at AX | steps 1–2 free, step 3 paid (`paywall.benefit` sits on it) |
| 5 | Plan cards: Yearly (preselected) + Monthly | **both on the first screen** | Yearly: "Save N%" + "{perMonth} per month, billed {price} yearly"; Monthly: **"Billed {price} monthly"** — each card states its own amount and period (3.1.2) |
| 6 | Offer error card (load/purchase failure only) | scrolls | title + message + one action |
| 7 | Renewal sentence "Renews automatically until you cancel in Apple ID settings." | **first frame at the default size** (pinned at AX) | the one auto-renew sentence on the surface |
| 8 | Legal row: Restore purchases · Terms of Use · Privacy Policy | **pinned in the dock** below AX; at AX1–AX5 it moves into the scroll (accepted) | never truncated, never painted over |
| 9 | Status / outcome line (`paywall.status`) | scrolls | cancelled / failed / entitled copy |
| 10 | Pinned purchase region: **account line → CTA (48 pt) → legal row** | **always** | **build 21 removed the selected-plan summary line**: the amount and period live on the cards, and `paywall.disclosure.selection` now carries only blocker copy (offline / not-loaded) |

Copy verbatim: CTA `Unlock the pose camera` (signed in) / `Sign in to subscribe` (signed out) / `Try again`
(failed purchase) / `Plans unavailable` (offering unreadable); account line **"Signed in. Premium follows your
account."** (signed in) / **"Sign in first so Premium follows you."** (signed out); no price above the CTA.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-PAY-030 | P0 | `paywall_enabled` on, free user, signed in, extraction on | 1. Create → Choose photo. 2. Pick a photo, type a name. 3. Tap **Create pose** (Premium tag). 4. Close the paywall | The paywall covers the Add pose form from the Create pose tap (not from the shutter); closing it returns to the same form with the photo and name intact | automated: TC-PAY-030-create-pose-paywall.yaml (e2e: needs the E2E account; free, not entitled) |
| TC-PAY-001 | P0 | `paywall_enabled` on, signed out | 1. Clean launch (opens on Poses). 2. More → Settings → Premium | The paywall opens as a full-screen cover over the camera and the press captures nothing. Structure in order: **X in the first frame at 44 pt**, `paywall.steps` with the paid step 3 asserted by its code-owned copy ("3. Shoot. Premium unlocks the shutter with the full pose camera."), both plan cards, the auto-renew sentence, the CTA "Unlock the pose camera", the optional link `paywall.account.signin` reading **"Already Premium? Sign in"**, and the legal row with **Restore**. The primary action is purchase; there is no "Sign in to subscribe", no "Sign in first…" and no "Sign in to purchase" anywhere | automated: TC-PAY-001-capture-gated.yaml (e2e) |
| TC-PAY-002 | P0 | `paywall_enabled` **off** (the default) | 1. Launch with the switch off. 2. Camera → shutter (paywall on, unentitled: still no paywall). 3. Settings → Library | The switch is the only lever and a real rollback: no paywall from the shutter, **no Premium row** in Settings, no route into the surface. No partially rendered C | automated: TC-PAY-002-capture-ungated.yaml (automatable on sim; add the Settings-absence check) |
| TC-PAY-003 | P1 | `paywall_enabled` on, signed out | 1. More → Settings → Premium. 2. Read the cards and the area under the CTA. 3. Tap "Already Premium? Sign in" | The CTA is **"Unlock the pose camera"** with **Restore purchases** beside the legal links, and `paywall.account.signin` ("Already Premium? Sign in") sits under the CTA, only while signed out. Tapping it opens the sign-in sheet (Apple, Google, email). **Never tap the CTA on a prod-config build** | automated: TC-PAY-003-paywall-signin-prompt.yaml (e2e; file name kept for traceability) |
| TC-PAY-004 | P1 | signed out (anonymous customer), Dev Test Store key | 1. Open the paywall (Settings → Premium). 2. Select monthly. 3. Tap "Unlock the pose camera". 4. "Test valid purchase" | Access is granted ("Premium access confirmed."), the cover then closes itself and the shutter stops opening it. Yearly is preselected, and because build 21 removed the summary line the default is proven **on the card** (its exposed `selected` / `not selected` state) — the purchase outcome is the real proof. Choosing monthly must flip that state (`paywall.plan.monthly` → `selected`, annual back to `not selected`) and reach the purchase | automated: TC-PAY-004-purchase-annual-entitles.yaml (Test Store on Dev; real products device-only) |
| TC-PAY-005 | P1 | account A signed in, Premium Active | 1. Settings > Account > Sign out. 2. Settings > Premium. 3. Create > Choose photo | Sign out keeps the app open. Premium does not follow the session: the RevenueCat customer is a new anonymous one, so the Premium row no longer reads Active. The guest is asked to sign in right at Choose photo (CreateHomeScreen.swift:355), before the Create pose form: no paywall, no form, nothing uploaded. Access does not outlive the account (carry-over is TC-PAY-006) | automated: TC-PAY-005-signout-guest-asks-sign-in.yaml (e2e) |
| TC-PAY-006 | P1 | A entitled, B never purchased, extraction on | 1. Sign in as A (buy only if its Premium row is not Active), sign out. 2. Sign in as B. 3. Create → Choose photo → pick a photo → name → **Create pose** | B meets the Create pose paywall with the full offer and store prices; no sign-in options and no "Premium access confirmed.": A's purchase is not carried over | automated: TC-PAY-006-second-account-no-carryover.yaml (e2e: needs accounts A and B) |
| TC-PAY-007 | P1 | paywall open, offering cannot be read | 1. Open the paywall with the offering failing. 2. Try again from the card | "Offer failed / unavailable": an **offer error card** with title, message and one action — `paywall.offer.retry` — while the CTA is **disabled and reads "Plans unavailable"**. Retrying loads the real offering in place; no invented price, never a purchase that cannot complete. (Offline is its own row of the state table: offline banner `paywall.offline` on the cards + helper "Connect to the internet to subscribe.", CTA disabled) | automatable (sim) once a failure seam exists; blocked today — see *Gaps* |
| TC-PAY-008 | P1 | paywall open | 1. Tap the X | Closes back to the camera, no purchase state changed. The X is in the first frame at 44 pt (never below the fold) and is the only exit — the cover has no swipe-away alternative | automated: TC-PAY-008-close-paywall.yaml (automatable on sim) |
| TC-PAY-009 | P1 | accounts on, signed out | 1. More → Settings → Premium. 2. Tap "Already Premium? Sign in". 3. Read the sheet | The sign-in sheet lists the options in App Review 4.8 order: Apple (`signin.apple`, system button) first, then Google (`signin.google`), then email (`signin.emailEntry`) | automated: TC-PAY-009-signin-apple-first.yaml |
| TC-PAY-010 | P1 | paywall open, offering still loading (signed in) | 1. Open the paywall and watch the card area | **Skeleton cards keep the offer's geometry**, the helper line reads "Subscribe turns on when plans load." and the CTA keeps its label but is **disabled** — never a bare spinner, never a hidden or silently dead button | unit + automatable (sim) — `PaywallModel` `.loadingPlans` |
| TC-PAY-011 | P1 | purchase or restore in flight | 1. Start a purchase, watch the purchase region | The CTA **keeps its label with a spinner** and is disabled, so a second purchase cannot start from the same sheet | unit + automatable (sim) |
| TC-PAY-012 | P1 | Dev Test Store key, account B (never entitled) | 1. Open the paywall from Settings → Premium. 2. Tap the CTA. 3. "Test failed purchase". 4. Tap **Try again** | The failure is the settled outcome: `paywall.notice` + `paywall.retry` are on screen, `paywall.status` reads "The purchase didn't go through", the CTA itself says "Try again", and nothing is granted. Tapping **Try again** leaves the paywall **intact and usable** — plan cards, CTA and X still there, no crash and no stuck spinner — which the flow screenshots, and closing it then lands back on the **Settings hub** (that is where the case opens the paywall), not on the camera. **"Nothing was granted" is proven from the hub**: `settings.premium.status` still reads "Not subscribed" after the failed purchase and its retry, and no paywall CTA is left behind. **The second store prompt is deliberately NOT asserted in the flow:** the RevenueCat Test Store does not re-show it in the same session (Feature, build-21 evidence), while the app really does send the second purchase — pinned by the `PaywallModel` unit test. On a real store the retry re-presenting the App Store sheet is a TestFlight item (`docs/qa/camera-device-checklist.md`, paywall section) | automated: TC-PAY-012-purchase-failed.yaml (Test Store on Dev; device-only for a real store failure and the retry's second sheet) |
| TC-PAY-013 | P1 | Dev Test Store key, account B | 1. Subscribe. 2. Cancel the store dialog | A cancel is **reported but not punished**: the status line shows **"Purchase cancelled. No access was granted."**, while there is **no offer error card and no retry** (a retry would scold the user for their own decision). No access granted; CTA back to "Unlock the pose camera"; offer intact | automated: TC-PAY-013-purchase-cancelled.yaml (automatable on sim; flow must flip from "no status at all" to "status line, no card/retry") |
| TC-PAY-014 | P1 | paywall open, signed in, real or Test Store | 1. Tap **Restore purchases** (`paywall.restore`). 2. Repeat with a store that cannot answer | Restore is in the legal row (pinned in the dock below AX sizes, in the scroll at AX1–AX5) and always reachable; it responds — a successful restore confirms access, a restore that fails produces the error card with `paywall.retry` — and it never grants access without the store's answer | wiring automatable (sim); a real restore is **device-only** (TestFlight) |
| TC-PAY-015 | P1 | paywall open in any state | 1. Tap **Terms of Use** (`paywall.terms`). 2. Return, tap **Privacy Policy** (`paywall.privacy`) | Both sit in the legal row with Restore, never truncated or painted over, and open the real documents in the browser (asserted on the documents' own text); the paywall is unchanged on return | automated: TC-PAY-015-legal-links.yaml (automatable on sim) |
| TC-PAY-016 | P1 | — | — | **Retired.** Superseded by TC-PAY-025 (sign in from the paywall link applies the account's Premium) | retired |
| TC-PAY-017 | P2 | **iPhone SE 375×667**, `.large`/`.xxxLarge`, **AX1–AX5**; dark mode; signed out | 1. Open the paywall (Settings → Premium) on an SE. 2. At `.large` read the purchase region. 3. At AX5 scroll the content. 4. Repeat in dark mode | At `.large`/`.xxxLarge` on an SE the **X, CTA, both cards and the legal row are all inside the frame** (build 21's whole point). At AX1–AX5 the **CTA stays pinned and tappable**, the close stays visible, and the steps, the cards, the auto-renew sentence and the legal row all move into the scroll — every one of them reachable by scrolling, nothing truncated. Signed-in AX parity is also pinned by `PaywallScreenLayoutTests`. Status-bar glyphs stay ≥4.5:1 over the hero both schemes; dark mode paints from the tokens and prices/badge/renewal stay legible | automated: TC-PAY-017-ax3-dark.yaml (sim-OK for reachability; device-only on a real SE at AX5) |
| TC-PAY-018 | P0 | real products (TestFlight) or Test Store (sim) | 1. Open the paywall with the offering resolved. 2. Read the yearly card, then select monthly and read the helper line | **Yearly first and preselected** (catalog order, not a constant), showing `{perMonth} per month, billed {price} yearly` (`paywall.plan.yearly.permonth`) and a **"Save N%" badge computed from the two real prices** (`paywall.plan.yearly.savings`) — with $5.99/$39.99 that is 44 %, and any other offering must produce a different number. Monthly shows "Billed monthly" and its price. Selecting a card flips its exposed `selected` value (and the `isSelected` trait); there is no summary line to move any more, and the card states its own billed amount and period (Monthly now reads "Billed {price} monthly"). **No price or percentage is typed into the code** — when the store values cannot be parsed the card degrades to "Billed yearly/monthly" and shows **no badge** | **device-only:** the values (TestFlight); **sim-OK:** order, preselection, selected-state flips, per-month + badge present and consistent (Test Store prices differ — expected) |
| TC-PAY-019 | P0 | paywall open with an offering | 1. Read the surface from the cards to the legal row. 2. Open Terms and Privacy | **App Store 3.1.2, all five on one surface:** price and **billing period on each card** (Yearly: "{perMonth} per month, billed {price} yearly"; Monthly: "Billed {price} monthly"), the renewal sentence **always visible** (`paywall.disclosure.autoRenew` — "Renews automatically until you cancel in Apple ID settings."), the cancel instruction inside it, and Terms of Use + Privacy Policy present and opening. Build 21 removed the summary line above the CTA, so the money/period disclosure lives entirely on the cards. Missing any one blocks shipping | automatable (sim) for presence/copy/order; **device-only** for the values matching the App Store listing |
| TC-PAY-020 | P0 | paywall open, any state | 1. Read the steps and every claim | **Shutter-only claim:** steps 1–2 are free ("Browse and save poses for free.", "The guide shows on your live camera.") and **only step 3 is paid** — "Premium unlocks the shutter with the full pose camera" (`paywall.benefit`). No free first capture, no quota, no "full pose library", no offline poses, no trial claim, no scarcity/ratings/timers, and no close-to-discount | automatable (sim) + unit: copy constants |
| TC-PAY-021 | P1 | paywall open, signed in and signed out | 1. Read the area under the CTA in both states | Signed in: **"Signed in. Premium follows your account."** on `paywall.account.status`, no sign-in link. Signed out: no status line, and the optional link `paywall.account.signin` ("Already Premium? Sign in"). Blocker copy (offline / offering not loaded) takes the selection slot via `paywall.disclosure.selection`. It never prints an email address | automatable (sim) |
| TC-PAY-022 | P0 | accounts on, clean install | 1. Launch | The app opens straight on Poses (`poses.open-search`): no sign-in screen, no `gate.root`. Registration is optional (App Review 5.1.1(v)) | automated: TC-PAY-022-clean-launch-opens-poses.yaml |
| TC-PAY-023 | P0 | signed in (E2E account) | 1. Settings > Account > Sign out. 2. More → Settings → Premium. 3. Buy | Sign out stays in the app (Poses reachable). The shutter opens the paywall, which offers purchase, Restore and the optional sign-in link; a Test Store purchase as a guest ungates the camera | automated: TC-PAY-023-signout-stays-in-app.yaml (e2e) |
| TC-PAY-024 | P0 | clean install, no session, Dev Test Store key | 1. More → Settings → Premium. 2. Buy ("Test valid purchase"). 3. Read the card, tap "Not now". 4. Settings > Premium → Restore | After a guest's successful purchase the card `postpurchase.invite` reads "Create an account to use Premium on your other devices." with "Create account or sign in" and "Not now"; "Not now" returns to the camera, usable. Shown **once per install** (UserDefaults flag): never after Restore, never again, never when signed in. | automated: TC-PAY-024-guest-purchase-invite-once.yaml (Test Store on Dev) |
| TC-PAY-025 | P0 | clean install, account A holds Premium | 1. Settings → Premium (the Create pose offer). 2. Tap "Already Premium? Sign in". 3. Sign in as A | The sheet signs in, the account is linked to the RevenueCat customer, and Premium applies at once: the paywall closes by itself and Settings → Premium reads Active | automated: TC-PAY-025-already-premium-sign-in.yaml (e2e; the flow makes sure account A holds Premium first) |
| TC-PAY-026 | P0 | clean install, no session, Dev Test Store key | 1. More → Settings → Premium. 2. Buy ("Test valid purchase"). 3. "Not now" on the invitation. 4. Close the camera, open Settings | Premium shows at once, with no relaunch and no Restore: the paywall closes on its own after the purchase, and the Settings Premium row (`settings.premium.row`) carries the **Active** badge (`settings.premium.status`). A customer read that began before the purchase finished must not overwrite the result (unit: `RevenueCatAdapterTests` and `PurchaseEntitlementFlowTests`) | automated: TC-PAY-026-guest-purchase-settings-active.yaml (Test Store on Dev) |
| TC-PAY-027 | P0 | clean install, Dev Test Store key, account B exists on RevenueCat and holds no Premium | 1. Camera → shutter → buy as a guest. 2. Settings → Account → sign in as B. 3. Settings → Premium. 4. Camera → shutter | Premium applies to B without tapping Restore: the adapter syncs the device's receipt after `logIn` only when the guest already held Premium on this device and B comes back not entitled, so the Premium row reads **Active** and the shutter is not gated. A sync that fails keeps the sign-in (the account stays linked, nothing is entitled). A guest who never bought, or an account that signed out and another signs in on the same device, triggers no sync, so the Apple ID's subscription never moves to a different account without a Restore (`RevenueCatAdapterTests.testLinkDoesNotSyncForAGuestWhoNeverBought`, `testSignOutThenAnotherAccountSignInDoesNotSync`). **Device-only (TestFlight, real Apple ID):** the Test Store keeps its purchases on the RevenueCat customer that bought, so a receipt sync cannot move them (tried on the simulator: signing in as B left Premium "Not subscribed"). On the simulator the guarantee rests on `RevenueCatAdapterTests.testLinkAfterGuestPurchaseSyncsWhenTheAccountComesBackNotEntitled` and `PurchaseEntitlementFlowTests.testSigningInAfterAGuestPurchaseShowsPremiumWithoutRestore` | device-only |

## Sim-OK vs TestFlight/device-only

- **Prices, per-month breakdown, saving percentage, period and localized currency** come from real StoreKit
  products. A Release build on a simulator resolves none (that is `docs/qa/prod-smoke` S-05b's
  BLOCKED-BY-ENV); a Debug-Dev Test Store build returns synthetic prices — so *structure* (order,
  preselection, badge present, helper follows selection, internal consistency of the two prices) is asserted
  on the simulator and *values* on TestFlight per TC-PAY-018/019.
- **SE geometry, real status bar/notch, VoiceOver order and dark-mode legibility** need the hardware. The
  simulator reproduces content size and appearance, which proves reachability only; the frame-level math is
  already covered by `PaywallScreenLayoutTests`.
- **Restoring a real purchase** needs TestFlight; Test Store proves the wiring.

## Gaps that keep a case from being green (not app bugs)

- `TC-PAY-007` (offer unavailable) has no seam that forces the offering to fail on a Test Store build, so it
  is written and parked; an offline/unavailable fixture (or a TestFlight airplane-mode run) would make it
  automatable.
- All ids used above are present in committed source. Nothing on this screen is waiting on a new id.

## Flows and subflows to re-point on the C build

**Re-pointed ahead of dev20** (ids verified in committed source at `1256c4f`; verification on the build is
still pending, so treat them as staged, not proven): `TC-PAY-001`, `002`, `003`, `004`, `008`, `009`, `012`,
`013`, `015`, `017`, `subflows/pay-buy-monthly.yaml` and `docs/qa/prod-smoke/flows/S-05b-paywall-signed-in.yaml`.
`pay-launch.yaml` / `pay-sign-in.yaml` needed no change (the Debug switches and the Settings → Account →
email route still hold). The table below is kept as the record of what moved:

| File | What moves under paywall C |
|---|---|
| `flows/TC-PAY-001-capture-gated.yaml` | cover presentation, hero/steps (`paywall.steps`, `paywall.benefit` on step 3), X in the first frame |
| `flows/TC-PAY-002-capture-ungated.yaml` | add the Settings-Premium-absence check (kill switch) |
| `flows/TC-PAY-003-paywall-signin-prompt.yaml` | CTA copy, Restore, "Already Premium? Sign in" link |
| `flows/TC-PAY-004-purchase-annual-entitles.yaml` | CTA "Unlock the pose camera"; yearly preselected → monthly pick flips the card states (no summary line on build 21) |
| `flows/TC-PAY-005-signout-guest-asks-sign-in.yaml` | sign out stays in the app, guest asked to sign in at Choose photo |
| `flows/TC-PAY-008-close-paywall.yaml` | X id/label (`paywall.close` survives) |
| `flows/TC-PAY-009-signin-apple-first.yaml` | order asserted on the sheet opened from the paywall link |
| `flows/TC-PAY-012-purchase-failed.yaml` | error card + `paywall.retry` + status line + CTA reading "Try again" |
| `flows/TC-PAY-013-purchase-cancelled.yaml` | **must flip**: status line "Purchase cancelled. No access was granted." present, no card and no retry (today the flow asserts no status at all) |
| `flows/TC-PAY-015-legal-links.yaml` | `paywall.terms` / `paywall.privacy` in the legal row |
| `flows/TC-PAY-017-ax3-dark.yaml` | SE `.large` frame check + AX5 legal-row-in-scroll |
| `subflows/pay-buy-monthly.yaml` | CTA copy + the yearly-by-default selection step |
| `subflows/pay-launch.yaml`, `subflows/pay-sign-in.yaml` | shared (owner 26ab1fba) — only if launch args or the sign-in route change |
| `docs/qa/prod-smoke/flows/S-05b-paywall-signed-in.yaml` | prod-config stays CTA-untouched; prices stay BLOCKED-BY-ENV there |

## Notes (how these run)

- Purchases stay **Test Store only on Dev builds**; on the **Prod-config build a purchase is never started** —
  flows stop at "offer visible" and never tap `paywall.cta`.
- Credentials come only from the gitignored `mobile/iosApp/maestro/e2e.local.env` via `-e`; those flows carry
  the `e2e` tag. `subflows/pay-sign-in.yaml` scrolls `signin.emailEntry` into view before tapping it, because
  at accessibility text sizes the Account card fills the screen. Account **B** is the unentitled one (TC-PAY-012/013) — account A becomes entitled as soon as
  TC-PAY-005/023/025 buy (Test Store subscriptions expire, so those flows buy only when gated).
- `paywall.status` carries the outcome (cancelled / failed / entitled) and is absent when nothing happened,
  which is how "no error" is asserted — **except** that a cancel does write its status line.

## dev21 note: the retry's second Test Store dialog does not appear (not an app-state bug)

TC-PAY-012's step 3 (`tapOn: paywall.retry` → the Test Store dialog with "Test failed purchase" again) fails in
every automated run — and it already failed on the dev20-era builds (`~/.maestro/tests/2026-11-01_232633`,
`2026-11-01_233030`, `2026-11-02_003508`), so it is not a build-21 regression and not what `6fd2e8f` touched
(that commit changed the monthly card's copy and removed the price summary line; the retry path is
unchanged since `c81c3a5`).

What the app does after the tap, which is all it can be asked to do:

- `paywall.retry` on a failed purchase is the **purchase** retry (`SupportNotice.Action.retryPurchase` →
  `PaywallModel.purchase()`), not the offering reload;
- a settled failure leaves no operation in flight and no disabled action, and the second attempt calls the
  store again with the same package (`PaywallModelTests.testRetryingAFailedPurchaseAsksTheStoreAgain`);
- the copy the device showed after the retry — "The App Store didn't finish it. If you were charged, tap
  Restore purchases." — is the `.other` failure wording, i.e. the store answered with an error rather than
  presenting its dialog (`PaywallModelTests.testStoreFailureCopyMatchesWhatTheDeviceReported`).

So the missing dialog is the Test Store's own presentation after a simulated failure. QA's pass-14 probe on a
device should settle it (try a real store sandbox account, or close and reopen the paywall before retrying).
Until then TC-PAY-012's step 3 must not be reported as an app defect.
- Reduce Motion: the hero has no motion in this build, so there is nothing to freeze.

## Accepted design deviations (GL)

- **The sign-in sheet is full height (`.large`)**, where the board draws a medium sheet: a medium detent keeps
  a sheet's content out of the accessibility tree on iOS 16+/26 (that was `BUG-PAY-18-01`), so accessibility
  wins. The visual pass must not file it.
- **At AX1–AX5 the legal row leaves the dock and moves into the scroll** (README §8). At `.large`/`.xxxLarge`
  it is pinned. Both are intended; the case asserts reachability, not a fixed position.

## Ids (verified in committed source, `1256c4f`)

`paywall.close` · `paywall.cta` · `paywall.steps` · `paywall.benefit` (step 3) · `paywall.plan.annual` (the
yearly card — deliberately **not** `plan.yearly`, so existing flows keep working; its selection is exposed as
the card's `selected` value + `isSelected` trait) · `paywall.plan.monthly` · `paywall.plan.yearly.permonth` ·
`paywall.plan.yearly.savings` · `paywall.disclosure.selection` · `paywall.disclosure.autoRenew` ·
`paywall.account.status` (**not** `account.email` — the app has no email to print) · `paywall.restore` ·
`paywall.terms` · `paywall.privacy` · `paywall.offer.retry` · `paywall.retry` · `paywall.status` ·
`paywall.notice` · `paywall.offline` · `paywall.signin.sheet` / `.apple` / `.close` / `paywall.signin` /
`signin.emailEntry`.

**Two differences to flag:**

1. Feature's grep listed `paywall.disclosure.auto`; the README and the committed source both say
   **`paywall.disclosure.autoRenew`**, which is what this doc uses.
2. **`paywall.benefit` is declared but not exposed at runtime on the gated-capture paywall** — the dev21
   hierarchy shows all three step rows carrying `paywall.steps` and no `paywall.benefit` node, so the paid step
   is asserted by its copy in TC-PAY-001. If Feature wants the id addressable, the per-step identifier has to
   survive the block's own identifier; that is a request, not something QA can work around.
