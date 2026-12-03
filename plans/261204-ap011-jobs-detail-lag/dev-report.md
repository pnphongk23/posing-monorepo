# AP-011 dev report — Jobs › Finished → Pose detail opens and returns slowly

Worktree `/Users/phamnhuphong/Git/ai-pose-ap011`, branch `fix/ap011-jobs-detail-lag`.
Status: code + tests committed and verified on sim slot 2 (CF871F97). **The ms table is NOT measured** (see Verification > Not done).

## Commits
- `a7d2750b` tests against the old open-after-fetch behaviour (`JobDetailLatencyTests`, `testResumingPollingWithFreshDataDoesNotRefreshAgain`).
- `c0452e6c` test fixture fix (the first build of `a7d2750b` did not compile: `GuidePose.thumbnailUrl` is non-optional).
- `8415d6e4` presenter adopts `SessionScope` (closes the open detail and drops a late guide on session change); added to the scoped list in `SessionScopedArchitectureTests`, + `testSignOutClosesTheOpenDetail`. Needed because the full suite failed `testEveryTypeThatMentionsAccountDataIsScopedOrExempt`.
- `f7f57180` fix: `JobDetailPresenter`, `JobPoseDetailLoader`, stale-only polling restart in `JobsService`, row thumbnail via `AppImage.downsample(squarePoints: 56)`.

## Causes (code reading, not yet measured)
1. `JobsScreen.handleRowAction(.viewPose)` awaited `getGuide` over the network before setting the pushed pose, so tap → detail ≥ 1 RTT; repeat taps were not blocked.
2. Back: `onDisappear` stops and `onAppear` restarts polling; the restart refreshed at once (`loadState = .loading`, both lists rewritten) even when data was a second old.
3. `JobRowView` thumbnail used `KFImage(url)` with no processor (full-size skeleton decoded and cached at full size).

## Why the new tests fail on `a7d2750b` (by reading, to be confirmed by a red run)
- opens-before-guide: legacy `route` stays nil until the gate opens.
- second tap: legacy has no guard, `getGuide` called twice.
- error + retry: legacy swallows the error, `route` nil, `retry()` is a no-op.
- close during load: legacy `close()` sets nil, then the late guide sets the route again.
- thumbnail: legacy `thumbnailProcessor` is `DefaultImageProcessor`.
- polling: legacy ignores the clock, second `startPolling` issues request 2.

## Diff review 3b84b03b..HEAD
- Write-set: only `Features/Jobs/**`, `JobsServiceTests`, new test file, `project.pbxproj` (+4 lines each for the two new files). No Camera/Create/Library/AppFeatureRoot/Poses file touched.
- No logging added; no URL/token printed.
- Unchanged: `PoseDetailScreen` (Poses/Saved path), `onTryPose` is passed through to it, swipe Hide, retry action, Processing polling (first start has no `lastRefreshAt`, so it refreshes immediately; later ticks every 5 s).
- Behaviour change to note: a `getGuide` failure now shows in the detail (error + Try again) instead of the Jobs snackbar. Opening Jobs less than 5 s after a refresh waits out the rest of that interval before the next poll.
- Follow-up (out of scope): `AddPoseScreen.swift:963` `loadGuide` awaits the guide before pushing, same pattern.

## Measurement plan (to run when a slot is released and TL says go)
Lease: write `~/.paseo/ops/leases.md` entry for the slot first; shut the sim down and return the lease after.

Builds: `before` = worktree at `3b84b03b` (`git worktree`-free: `git checkout 3b84b03b` in a scratch DerivedData), `after` = `f7f57180`. Same Dev scheme, Debug, same sim, same stub.

Stub (not committed, `/tmp/ap011-evidence/stub.py`): serves `GET /api/me/extract-jobs` (5 succeeded jobs, `thumbnailUrl` pointing at a 2688×3584 skeleton PNG), `GET /api/guides/{id}` and the image paths. Env `GUIDE_DELAY` / `IMAGE_DELAY` add 0 / 1.5 / 3 s. Launch with `-AIPoseAPIBaseURL http://127.0.0.1:<port>` (Debug only, `AppConfig.debugBaseURLOverride`) and the extract flag on. The app needs a stored session for the list call; reuse the AP-006 stub's session setup.

Instrumentation: temporary `os_signpost` (subsystem `ap011`) removed before the final commit, at: row tap (`handleRowAction`), detail first body (`JobPoseDetailLoader`/`PoseDetailScreen` onAppear), Back tap (`dismiss`), Jobs list `onAppear`, first interactive frame. Read with `xcrun simctl spawn <udid> log show --predicate 'subsystem == "ap011"'`. Cross-check with a screen recording (`simctl io recordVideo`) frame counts. Stub request log gives requests per Back (G4).

Scenarios, each ≥5 runs, cold app start each batch, list scrolled to the same position:
| # | Network | getGuide | images |
|---|---|---|---|
| A | normal | 0 s | 0 s |
| B | slow | 1.5 s | 1.5 s |
| C | slow | 3 s | 3 s |
Measure per run: (1) tap → detail visible; (2) Back tap → Jobs list interactive; (3) requests to the stub during Back; (4) decoded size of one row thumbnail (Kingfisher cache entry / Instruments allocations, one run).

Results (ms; median / max over ≥5 runs). Targets: tap → detail < ~300 ms, Back < ~300 ms.
| Scenario | Metric | before 3b84b03b | after f7f57180 |
|---|---|---|---|
| A | tap → detail | | |
| A | Back → interactive | | |
| B | tap → detail | | |
| B | Back → interactive | | |
| C | tap → detail | | |
| C | Back → interactive | | |
| any | requests during Back | | |
| any | row thumbnail decoded px | | |

Commands:
1. red: `git checkout a7d2750b -- mobile/iosApp && IOS_VERIFY_ONLY_TESTING=JobDetailLatencyTests,JobsServiceTests scripts/ios-verify.sh` (expect failures listed above), then restore HEAD.
2. green: same command at `f7f57180`.
3. full suite once: `scripts/ios-verify.sh`, 0 new warnings.
4. evidence images/video to `/tmp/ap011-evidence/`.


## Verification (slot 2, CF871F97, Dev scheme; logs in /tmp/ap011-evidence/)
- Red, `a7d2750b` + corrected test file, `IOS_VERIFY_ONLY_TESTING=JobDetailLatencyTests,JobsServiceTests`: executed 32, 12 assertion failures in 6 tests: `testViewPoseOpensDetailBeforeTheGuideArrives`, `testSecondTapWhileLoadingDoesNotOpenOrFetchAgain`, `testGuideFailureShowsErrorAndRetryRecovers`, `testCloseDuringLoadDropsTheLateGuide`, `testRowThumbnailIsDownsampledToItsDrawnSize` (JobDetailLatencyTests), `testResumingPollingWithFreshDataDoesNotRefreshAgain` (JobsServiceTests). `red.log`, `red-test.log`. This is the old behaviour behind the new API, not `main` itself (main has no presenter to test).
- Green, `c0452e6c`: same selection, 32 executed, 0 failures (`green.log`). With the session-scope commit + `SessionScopedArchitectureTests`: 35 executed, 0 failures (`green2.log`).
- Full suite on HEAD `8415d6e4`: executed 1179, failures 0 (`full.log`, `full-final-test.log`). Build log has 2 warnings, none in Jobs files.
- Incident, not caused by this change: one earlier full run on HEAD hung in `PoseSessionEpochTests.testBookmarkCompletionAcrossASwitchMarksNothingSaved` until the 1400 s cap (exit 142, 7 tests executed; `full2-hang-test.log`). The same test alone passes on `main` and on HEAD, and the whole class (5 tests) passes on `main` and on HEAD (`epoch-*.log`). A rerun of the full suite passed. Treat as an intermittent hang in a pre-existing test; worth a separate look.

## Not done: ms table (before/after)
Tap-driven timing needs UI automation. The project has no UI-test target, and Maestro is reserved for the QA lane (host rule R4), so a Feature worker cannot drive taps on the sim. No numbers are reported rather than invented ones. Model-level facts from the tests: before, the detail exists only after `getGuide` returns (delay = the stub's 1.5–3 s); after, it exists on the tap (route set synchronously, guide loads behind it).
To get the table: QA lane runs the scenarios in the plan above on builds of `3b84b03b` and `8415d6e4` with the stub; or approve adding an XCUITest target (scope change).
