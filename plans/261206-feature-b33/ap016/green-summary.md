# AP-016 GREEN on 310c058b (sim 7CC9393C, slot 1)
- APSavedListTests: 39 executed, 0 failures (the 4 former reds pass, guards stay green).
- Affected selection fell back to FULL: 1389 executed, 0 failures.
- Maestro, sequential: TC-SAV-031 PASS, TC-SAV-033 PASS, TC-SAV-034 PASS (screens in shots/).
- The pushed detail opens through NavigationLink(tag:selection:) in the real stack; Back keeps Saved (031); leaving Saved after the detour returns the catalogue (033); unsaving in the detail then Back leaves the Saved empty state (034).
- Before (RED) screens: shots/before-TC-SAV-031.png (assert `poses.card.*` not visible failed: the catalogue was showing after Back) and shots/before-TC-SAV-034.png (the Saved empty state was missing). Taken by Maestro at the failing step of the RED runs (~/.maestro/tests/2026-12-06_204545 and _204752). TC-SAV-033 had no failed step in the RED run, so it has no before screen.

## Round 2 (sim 7CC9393C, slot 1)
- RED c092a9b9: APSavedListTests 42/7 failures (the approved 3 new + 2 converted); TC-SAV-033 on a build with an empty `restoreCatalogueFilter` is red at `poses.filter.community is visible`; TC-SAV-042 on app 310c058b plus the seam stays green (kept as a guard; MAJOR-1 is proved by the unit test). Logs `red-r2b-*`, `red-r3-unit*`.
- GREEN fbf042fa: APSavedListTests 42/0; TC-SAV-031/033/034/042 PASS (`green-r2-*`; the first 042 attempt failed at sign-in and passed on rerun, log kept).
- Pre-merge on the merge of main 65af760e (2f2bf016): full unit 1421/0; every TC-SAV-* and TC-OFF-* flow rc=0 (`premerge-*`; TC-SAV-013 is manual-ax and excluded by run.sh).
- Re-review round 2 (R2-MAJOR-1, R2-MINOR-2): tests 9fc6ba57 are red only for the attach case (APSavedListTests:1177/1182, `community` instead of `saved`); the token-order and released-object cases pass before the fix (protective). Tip de40e3c8: APSavedListTests 45/0, full unit 1424/0, TC-SAV-031/033/034/042 PASS (`red-r4-*`, `green-r4-*`).
- Owner's real-device checklist: start a swipe-back from the Saved detail, release halfway, wait 2 s, then Back; Saved must still show its list.
