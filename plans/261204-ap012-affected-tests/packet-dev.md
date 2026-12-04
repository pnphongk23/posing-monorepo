# AP-012 packet · Chọn test theo diff (test-impact-map + affected-tests.sh)

Dev: claude/claude-sonnet-5-5 · Reviewer: claude/claude-opus-5-5 · TL: bb7b9bb0. Đọc `~/.claude/paseo-ops/dev.md`, `AGENTS.md`/`CLAUDE.md`, `ops/decisions.md` mục "QUY TRÌNH TDD BẮT BUỘC" (2026-12-04).
Nhánh `chore/ap012-affected-tests` từ main LOCAL sau build 32 (worktree riêng `~/Git/ai-pose-ap012`). Commit local; KHÔNG push. Trailer `Task AP-012`.

## Mục tiêu
`scripts/affected-tests.sh <base-ref>` đọc `git diff --name-only <base-ref>...HEAD` (+ thay đổi chưa commit nếu có cờ `--worktree`), tra `docs/qa/test-impact-map.yaml`, in ra:
- `IOS_VERIFY_ONLY_TESTING=<Class1,Class2,…>` (unit test class iOS) hoặc `FULL` khi chạm vùng chung;
- danh sách flow Maestro (`mobile/iosApp/maestro/flows/TC-*.yaml`) + smoke p0 luôn kèm khi chuẩn bị merge (`--pre-merge`);
- server: lệnh `npx vitest related <files>` cho file dưới `web/services/pose-extract-server/`.
Output máy đọc được (mặc định dòng `key=value`; `--json` tuỳ chọn) để `ios-verify.sh`/`maestro/run.sh` dùng lại.

## Quy tắc map
- Vùng chung → FULL unit + toàn bộ flow p0: `mobile/iosApp/iosApp/Core/**`, `Features/DesignSystem/**` (hoặc nơi DesignSystem thật sự nằm — kiểm bằng srcwalk), `AppFeatureRoot.swift`, `*.pbxproj`, `project.yml`, `Info.plist`, remote config (`AppConfig*`, file defaults RC), `scripts/ios-verify.sh`.
- `Features/<X>/**` → class test trong `iosAppTests/**` thuộc X (map tay trong yaml, có glob) + TC/flow của màn X (từ `docs/qa/test-cases/*.md` cột `automated:`).
- File test thay đổi → chính class đó.
- File không khớp quy tắc nào → mặc định FULL (an toàn) và in cảnh báo `unmapped: <path>` để bổ sung map.
- Chỉ docs/plans/ops/marketing → không chạy gì (`NONE`).

## TDD (bắt buộc, theo decisions 2026-12-04)
1. Danh sách test TRƯỚC code — viết vào `plans/261204-ap012-affected-tests/test-plan.md`:
   - Script test (bash/bats hoặc python unittest, chọn cái repo đã có; không thêm dependency nặng) dùng repo git tạm (fixture) với diff dựng sẵn:
     a. chỉ `Features/Jobs/JobsScreen.swift` → class Jobs* + flow TC-EXT-* liên quan, không FULL;
     b. `Core/...` hoặc `project.pbxproj` → FULL;
     c. file test `iosAppTests/Features/JobDetailLatencyTests.swift` → đúng class đó;
     d. file không có trong map → FULL + `unmapped:`;
     e. chỉ `docs/`/`plans/` → NONE;
     f. server `src/routes/x.ts` → lệnh vitest related đúng đường dẫn;
     g. `--pre-merge` luôn thêm smoke p0;
     h. base ref sai → exit ≠ 0, thông báo rõ;
     i. tên file có khoảng trắng / file bị xoá / file rename.
   - Kiểm tính đúng của map thật: mọi class trong yaml tồn tại trong `iosAppTests`, mọi flow tồn tại trong `maestro/flows` (test "map không trỏ vào thứ không có").
2. RED: commit `test: …` riêng + log chạy fail đúng lý do (script chưa có) → gửi TL log red. **TL xem log red rồi mới cho viết code.**
3. GREEN: viết map + script tối thiểu cho test xanh; chỉ chạy test của script.
4. Refactor + chạy thử trên lịch sử thật: `affected-tests.sh 3b84b03b` trên main sau build 32, và trên 2–3 commit nhỏ cũ (vd AP-011 range) — ghi output vào report, TL so với thực tế.
5. Gắn vào quy trình: `ios-verify.sh` nhận `IOS_VERIFY_AFFECTED_BASE=<ref>` (nếu đặt) → tự tính ONLY_TESTING (FULL thì chạy hết); `maestro/run.sh` nhận danh sách flow. Không đổi hành vi mặc định khi không đặt biến.
6. Cập nhật `docs/qa/README` hoặc nơi hướng dẫn chạy test hiện có (1 đoạn ngắn) + `check-traceability.sh` không vỡ.

## Write-set
`scripts/affected-tests.sh`, `scripts/tests/**` (hoặc thư mục test script repo đã có), `docs/qa/test-impact-map.yaml`, `scripts/ios-verify.sh` (chỉ thêm biến tuỳ chọn), `mobile/iosApp/maestro/run.sh` (chỉ thêm tham số tuỳ chọn), docs QA hướng dẫn, `plans/261204-ap012-affected-tests/**`. KHÔNG sửa code app/test app.

## Nghiệm thu
- Log red (commit test trước) + log green; test chạy được không cần sim.
- Output thật trên 3 range lịch sử, đúng với kỳ vọng TL.
- `ios-verify.sh` không đặt biến mới → hành vi y như cũ (chứng minh bằng chạy `--dry-run`/in lệnh nếu có, hoặc đọc diff).
- Không cần sim cho việc này; nếu cần chạy ios-verify thật để chứng minh tích hợp → 1 lần, lease đúng quy tắc.

## Handback
Report `plans/261204-ap012-affected-tests/dev-report.md`. Khi XONG THẬT (hoặc BLOCKED) — kể cả ở lượt do heartbeat đánh thức — gửi handback cho TL bằng send_agent_prompt tới bb7b9bb0-5172-40dc-93bf-9ae07fca9c41, notifyOnFinish:false; không dựa vào notifyOnFinish. ≤10 dòng + Status.
