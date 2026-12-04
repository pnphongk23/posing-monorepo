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

## Review follow-ups (m1–m4, after the measurement)
- m1 `6d474461`: the resume wait is clamped to one poll interval; `testBackwardsClockDoesNotStretchTheResumeWait` (clock moved back one hour).
- m4 `6d474461`: `JobsService` takes an injectable `sleep`; `testPollingContinuesAfterTheFreshnessWait` checks that after a 4 s wait the loop refreshes again and goes back to the 5 s interval, with no real waiting.
- m2 `9402c2c5`: `testLateGuideOfAClosedDetailDoesNotLandInTheNextOne` (open A, close, open B, A's guide arrives late, B stays `.loading` with `pose-2`).
- m3 `9402c2c5`, `04a7ebe1`: `testRowThumbnailDecodesDownToItsDrawnSize` runs the processor carried by `JobRowView.thumbnail(url:)` on a 2688×3584 PNG at scale 3 and asserts the long edge ≤ 168 px.
- Mutation checks (focused run, slot 2): removing the `!Task.isCancelled, route?.poseId == poseId` guard fails the m2 test; removing the clamp fails the m1 test (`mutation.log`); removing `.setProcessor` fails the m3 test (`m3-mutation.log`, `m3-mutation-test.log`). All three restored; focused green afterwards.
- Full suite on HEAD: executed 1181, failures 0 (`full-m.log`).

## Measured: tap → detail and Back (ms)
Method: temporary `os_log` marks (monotonic clock) on two throwaway branches, never merged: `ap011-measure-before` = `3b84b03b` + marks, `ap011-measure-after` = `8415d6e4` + marks. Marks: tap on "View pose", detail first appearing, Back tap, Jobs `onAppear`, and the decoded size of each row thumbnail. Maestro flow drives tap → detail → Back → list, 6 iterations per scenario (3 for the dwell scenario), on sim CF871F97 (Debug, iPhone sim, localhost stub with `-AIPoseAPIBaseURL`). Stub delays `getGuide` and `/img/*` by 0 / 1.5 / 3 s. Raw logs: `/tmp/ap011-evidence/measure/*.oslog.txt`, `*.stub.log`; parser `/tmp/ap011-run/parse.py`.

"Detail visible" is the first frame of a pose detail screen: for **before** that is the loaded detail (after `getGuide`); for **after** it is the loading shell (`detail.shell`), and the loaded detail follows when the guide lands.

| Stub delay | Build | Tap → detail visible, median / max | Tap → guide loaded, median / max | Back → Jobs onAppear, median / max | Requests in the 2 s after Back | Row thumbnail decoded |
|---|---|---|---|---|---|---|
| 0 s | before | 24 / 61 | 24 / 61 | 19 / 20 | 0 | 2688×3584 |
| 0 s | after | 17 / 28 | 66 / 122 | 19 / 21 | 0 | 126×168 |
| 1.5 s | before | 1537 / 1563 | 1537 / 1563 | 19 / 20 | 0 | 2688×3584 |
| 1.5 s | after | 15 / 24 | 1561 / 1599 | 18 / 20 | 0 | 126×168 |
| 3 s | before | 3038 / 3067 | 3038 / 3067 | 20 / 21 | 0 | 2688×3584 |
| 3 s | after | 15 / 25 | 3060 / 3104 | 19 / 21 | 0 | 126×168 |
| 0 s, ~10 s on detail | before | 25 / 58 | 25 / 58 | 21 / 21 | 0 | 2688×3584 |
| 0 s, ~10 s on detail | after | 26 / 31 | 75 / 118 | 20 / 23 | 0 | 126×168 |

Reading:
- **Hypothesis 1 confirmed.** Before, the detail appears only after the guide request: tap → detail tracks the network delay 1:1 (1.5 s → 1.54 s, 3 s → 3.04 s). After, the detail shell appears in 15–26 ms whatever the delay (target < 300 ms met); the guide fills in when it arrives.
- **Hypothesis 3 confirmed.** Before, every row thumbnail decodes at 2688×3584 (about 38 MB of bitmap each, 5 rows). After, 126×168 px.
- **Hypothesis 2 not reproduced in this setup.** Back → Jobs `onAppear` is about 20 ms both before and after, and no request lands in the 2 s after Back in any run. I could not measure Back as slow on the simulator, so the Back gain is not shown by these numbers: the poll restart only matters when the last refresh is more than one poll interval old, and the fresh-data change is covered by unit tests (`testResumingPollingWithFreshDataDoesNotRefreshAgain`), not by this table. Back on the owner's device may also be slow because of the full-size thumbnail decode (memory and main-thread pressure on 5G + real hardware), which the sim with a fast host does not show. `onAppear` also fires before the first interactive frame, so the table understates any render cost.
- **Dwell > 5 s (review m5).** With ~10 s on the detail, Back is 21 ms before and 20 ms after: the table does not show a difference from the downsample. The downsample cannot be credited with a faster Back from these numbers. Its measured effect is the decoded size (38 MB → ~85 KB per row thumbnail, 126×168 px).
- Limits: localhost stub, simulator, Debug build, `onAppear` mark rather than a rendered frame. These numbers show the network-wait removal and the decode size; they do not show device frame times.

Follow-up outside this change: `AddPoseScreen.swift:963` has the same await-before-push pattern.
