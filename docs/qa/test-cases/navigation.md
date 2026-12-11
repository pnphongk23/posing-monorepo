# Navigation shell (AP-024)

The dock holds four pill tabs — Create, Library, Explore, Account — and the round Camera button beside it. Account is the Settings hub as a tab root: large title "Account", no Back, dock shown. The Explore "…" menu holds Jobs (with the pending count) and Saved; Settings is no longer in it.

| ID | Pri | Preconditions | Steps | Expected | Automation |
|---|---|---|---|---|---|
| TC-NAV-001 | P0 | accounts flag on, signed out (guest) | Launch, tap the Account tab in the dock | The Account hub opens as a tab root: title "Account", no Back control, the Account tab selected in the dock, and the signed-out card invites sign-in | automated: TC-NAV-001-account-tab-root.yaml |
| TC-NAV-002 | P0 | extraction on, accounts flag on, signed out | Open Explore, tap "…" | The menu lists Jobs and Saved and no Settings row; Saved opens the guest's Saved list and Back returns to Explore | automated: TC-NAV-002-explore-more-menu.yaml |
| TC-NAV-003 | P0 | accounts flag on, signed out, one saved pose | Account tab → Saved → open the pose → Use this pose → close the camera | The camera closes back to the same pose detail (not the Account root); Back from it returns to the Account tab | automated: TC-NAV-003-account-camera-returns-to-detail.yaml |
