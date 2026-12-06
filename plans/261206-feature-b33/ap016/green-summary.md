# AP-016 GREEN on 310c058b (sim 7CC9393C, slot 1)
- APSavedListTests: 39 executed, 0 failures (the 4 former reds pass, guards stay green).
- Affected selection fell back to FULL: 1389 executed, 0 failures.
- Maestro, sequential: TC-SAV-031 PASS, TC-SAV-033 PASS, TC-SAV-034 PASS (screens in shots/).
- The pushed detail opens through NavigationLink(tag:selection:) in the real stack; Back keeps Saved (031); leaving Saved after the detour returns the catalogue (033); unsaving in the detail then Back leaves the Saved empty state (034).
- Before (RED) screens: shots/before-TC-SAV-031.png (assert `poses.card.*` not visible failed: the catalogue was showing after Back) and shots/before-TC-SAV-034.png (the Saved empty state was missing). Taken by Maestro at the failing step of the RED runs (~/.maestro/tests/2026-12-06_204545 and _204752). TC-SAV-033 had no failed step in the RED run, so it has no before screen.
