# AP-018 flows (sim 7CC9393C)

Pre-merge set on 7ed68158 (premerge-flows.log): 60 flows, 58 PASS, TC-SAV-013-ax3-dark skipped (manual-ax), TC-SAV-035 FAIL.
TC-PAY-025 ran in that set and used the StoreKit test purchase on the simulator (no real charge).
TC-SAV-035 on main cfa188c6 (baseline-main-cfa188c6-tc-sav-035.log): FAIL at "Remove from saved" after relaunch.

After the fix af6e9078 (flows-fix.log), all PASS:
TC-SAV-035, 001, 002, 003, 004, 010, 017, 018, 019, 023, 030, 031, 033, 034, 042
