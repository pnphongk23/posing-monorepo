# Review 2 nhánh triage build 33

Reviewer chỉ đọc code: không build, không chạy sim. Mọi id flow đều đối chiếu với `main` = d605a5a5.

## (A) `fix/camera-picker-geometry` @ d76fd36d: CameraFeatureTests.swift

**Verdict: APPROVED.**

- **Ngưỡng không bị nới.** `minimumInk: 20`, luminance `< 235`, `results.count >= 2`, `span >= 80`, `last > chips + 60` giữ nguyên. Commit chỉ thay đoạn chờ.
- **Poll có điều kiện.** `sheetIsFullyPainted` dùng chính các mốc mà test assert: mép trên sheet, ô search rộng ≥ 3/4, chips, và ≥ 2 dải kết quả dưới chips. Poll có giới hạn 5 s, mỗi vòng 50 ms, layout lại rồi chụp bằng `drawHierarchy(afterScreenUpdates: true)`.
  - Thoát sớm không gây pass giả. Lỗi gốc (ScrollView bị đề xuất sai chiều cao) cho ra panel rỗng hoặc chỉ một lát mỏng: hoặc predicate không thoả, nên poll hết 5 s rồi các assert fail; hoặc có ≥ 2 dải nhưng ngắn, nên assert `>= 80` / `+60` fail.
- **Timeout fail rõ.** Khi hết giờ, hàm trả bitmap cuối và các `XCTUnwrap` / `XCTAssert` có message cụ thể (in cả `bands`).
- Nit (không chặn):
  - Predicate yếu hơn bộ assert (thiếu điều kiện 80 / 60). Nếu dòng kết quả vẽ dần, poll có thể dừng khi mới có 2 dải ngắn, và test fail giả. Hướng lỗi chỉ là false-fail, không phải false-pass. Có thể gom phép đo vào một struct dùng chung cho cả predicate lẫn assert.
  - Message khi hết giờ chưa nói rõ "hết 5 s"; thêm vào sẽ dễ đọc log CI hơn.

## (B) `test/maestro-triage-b33` (`git log main..test/maestro-triage-b33`, 9 commit)

**Verdict: APPROVED, kèm 1 việc bảo mật cho owner (nằm ngoài nhánh) và 1 MINOR về độ phủ.**

### Flow có làm yếu khẳng định không
| Flow | Đánh giá |
|---|---|
| CAM-014 | Bắt buộc sửa: label "Hide/Show pose guide" không còn trên main. Mắt giờ mở sheet guide settings (`.disabled(guide == nil …)`). Khẳng định mới mạnh hơn ở trạng thái: `enabled: false` khi chưa chọn pose, `enabled: true` sau khi chọn, sheet `camera.guideAdjust` mở, có `showGuide`, `done` đóng sheet, guide vẫn hiện. **MINOR (độ phủ):** bản cũ chứng minh đầu-cuối rằng tắt guide thì `camera.poseGuide` biến mất; bản mới không còn bước đó. Unit test chỉ khoá phần wiring bằng chuỗi (`isGuideVisible: model.isPoseGuideVisible`). Đề xuất thêm vào CAM-014: tap `camera.guideAdjust.showGuide` → `assertNotVisible camera.poseGuide` → tap lại → visible. |
| EXT-001 | Không còn nút "Back" vì form giờ là sheet. Dùng `addPose.cancelButton`, rồi `dock.explore` để về lại `poses.more`. Không bỏ assert nào. |
| EXT-005 | Sau khi đã chọn ảnh, hint đúng là không còn (`submitHint` chỉ hiện khi chưa có ảnh). Đổi sang `assertNotVisible` là đúng hành vi. Assert hint hiện khi chưa có ảnh chuyển sang EXT-008, nên không mất độ phủ. |
| EXT-008 | Entry mới: Create → Choose photo → huỷ picker → form rỗng có hint. `assertVisible submitHint` + copy + tap submit mở lại picker vẫn giữ nguyên. Nit: `tapOn: "Cancel"` theo text; nếu cây accessibility còn lộ nút Cancel của form bên dưới picker thì có thể tap nhầm. Ổn định hơn nếu chờ `'Photo,.*'` trước rồi mới tap Cancel. |
| GAL-022 | Chuyển sang dùng subflow `ext-open-add-pose`. Subflow đã chờ "Change photo" bắt buộc, nên `assertVisible addPose.photoPicker` / `addPose.title` ngay sau đó là đủ. Id `addPose.photoPicker` vẫn còn khi đã có ảnh (`AddPoseScreen.swift:752`). |
| subflows | `ext-open-add-pose`: lần chờ đầu `optional: true` rồi retry `when notVisible`; lần chờ cuối trong retry là bắt buộc. Subflow vẫn fail nếu "Change photo" không bao giờ hiện. Bản cũ chờ bắt buộc ngay lần đầu nên khối retry là code chết; bản mới sửa được điều đó, không làm yếu đi. `ext-add-pose-form` gọi lại subflow này. |

**Id khớp main:** đã kiểm cả 15 id được dùng (`addPose.cancelButton`, `dock.explore`, `dock.create`, `create.choosePhoto`, `camera.guideAdjust{,.showGuide,.done}`, `camera.guideToggle`, `camera.poseGuide`, `addPose.{photoPicker,submitHint,submitButton,tagsField,title}`, `poses.more`). Mỗi id có đúng 1 định nghĩa trong `mobile/iosApp/iosApp` trên main.

### Ảnh / credential trong `git log -p main..test/maestro-triage-b33` (chỉ đếm, không in giá trị)
- Ảnh hoặc video được thêm: 0. `TC-ACC-005-confirm.png` bị xoá; `.gitignore` chặn `maestro/*.png` và `**/commands-*.json`.
- Dòng thêm có `E2E_PASSWORD=<giá trị>`: 0. Token dạng `eyJ` / `sk_` / `Bearer`: 0.
- Từ khoá "password": 41 dòng, toàn bộ là id `signin.password*`, placeholder `${E2E_PASSWORD}` hoặc thông báo "unset".
- Chuỗi giống email: 2, đều là `…@2x.png` trong build log.
- `Input text` có giá trị literal: 2, một là tag (EXT-001), một là tên pose (`addPose.nameField`, PAY-030). Không phải credential.

### Việc bảo mật cho owner (nằm ngoài nhánh, không chặn merge nhánh này)
File dump `BUG-SAVED-18-01-coordinate-tap-hierarchy.json` (có key `E2E_EMAIL` / `E2E_PASSWORD`) nằm trong lịch sử `main` từ 2cc1dbd5 (2026-11-01) và **đã lên `origin/main` của một repo GitHub PUBLIC**. Commit 8bd9ef62 chỉ xoá file ở tip; giá trị vẫn đọc được trong lịch sử.
- Việc rotate mật khẩu QA đang chạy là biện pháp đúng và bắt buộc. Coi mật khẩu cũ là đã lộ; nếu mật khẩu đó dùng chung ở nơi khác thì đổi luôn.
- Rewrite lịch sử (filter-repo + force-push) là thao tác phá huỷ. Owner quyết; không làm thì cũng không thu hồi được bản đã bị clone hoặc index.

## (C) `fix/maestro-flow-isolation` @ f803ef2f (`git log main..fix/maestro-flow-isolation`, 8 commit, main = b31bcd60)

**Verdict: APPROVED, kèm 3 MINOR (không chặn).** Các flow chưa chạy trên sim; kết luận "flow đúng" dưới đây chỉ dựa vào đọc code và đối chiếu id. Có chạy `check-traceability.sh` (chỉ đọc) trên nhánh: `traceability OK (77 flows)`.

### Flow viết lại: giữ ý TC, assert, id (main b31bcd60)
| Flow | Id → code main | Đánh giá |
|---|---|---|
| CAM-015 | `camera.tools.flash/grid/timer/ratio` là id của hàng, `CameraToolsPopover.swift:32` (`"camera.tools.\(rawValue)"`), gắn ở `:151-152` với `.accessibilityElement(children: .contain)`, nên id hàng vẫn lộ ra cho Maestro. Unit test đã khoá đúng 4 id ở `CameraFeatureTests.swift:2006-2007`; CAM-027 cũng dùng cùng id. Các id `assertNotVisible` (`tools.done`, `poseGuide`, `opacity`, `lineColor.black`) nằm trong `retiredIdentifiers` (`CameraToolsPopover.swift:67-77`). | Giữ ý TC: không có Done, 4 hàng, tap ra ngoài thì đóng. Thêm kiểm `timer`/`ratio` biến mất sau khi đóng. Các `assertNotVisible` cho id đã retire luôn pass (id không còn ở đâu, có unit test chặn), nên chỉ là chốt chặn hồi quy, không yếu đi. Thứ tự "bắt đầu từ Flash" vẫn chưa assert, như trước. |
| CAM-016 | `camera.zoom.lens.<preset>`, `CameraZoom.swift:41`. Id cũ `camera.zoom.1x/2x` có trong `retiredIdentifiers` (`:140`). Range mặc định `1...5` (`CameraLensProfile`), `available(range:)` cho ra 1x và 2x trên sim. | Chỉ đổi id, số assert giữ nguyên. Hạn chế cũ vẫn còn: sau relaunch chỉ thấy pill 2x hiện, chưa chứng minh pill 2x đang được chọn (đã ghi Requests #1). Nit: comment nói sim fallback "1...2x"; thực tế là 1...5, chỉ không có 0.5x. |
| CAM-032 | `camera.guideToggle` `CameraFeature.swift:1467`; `camera.guideAdjust` / `.flip` / `.done` `CameraGuideAdjust.swift:159-164`; label "Mirror guide" và value "Mirrored"/"Normal" `CameraGuideAdjust.swift:291-292`. | Đúng ý TC: chỉ guide bị lật, guide vẫn vẽ, shutter vẫn còn. Mạnh hơn bản cũ: có thêm bước mở lại sheet vẫn thấy "Mirrored", và đóng bằng `done` thay cho tap toạ độ `20%,45%`. Ý "survives a relaunch" của TC vẫn chưa có flow chứng minh (bản cũ cũng không). |
| CAM-014 showGuide | `camera.guideAdjust.showGuide` `CameraGuideAdjust.swift:194-203` (Toggle). Bước này đã vào main ở 395b8575; nhánh này không đổi CAM-014. | Đóng được MINOR CAM-014 của mục (B). Sheet có trait `.isModal` (`:189`), nhưng flow `assertVisible camera.poseGuide` ngay sau khi bật lại, lúc sheet vẫn mở. Nếu modal giấu guide khỏi cây accessibility thì bước đó fail, nên `assertNotVisible` trước nó không thể pass giả. |
| SAV-002/003 | Thêm tag `e2e`, vì flow có `assertTrue E2E_*`. | Đúng. Không có tag thì run.sh không lọc được, và flow đỏ ngay bước đầu khi thiếu credential. |

### Guard có false-pass không
- **Clean launch** (`check-traceability.sh`): trên 77 flow hiện tại, flow nào cũng bắt đầu bằng subflow sạch hoặc launch sạch. 7 subflow sạch đều có `clearState` + `clearKeychain` trong cùng `launchApp` đầu file. Không có flow nào có bước chạm app trước lần launch đầu. Còn 2 lỗ tiềm ẩn (hôm nay không flow nào dính):
  - Nhánh inline `launchApp` chỉ kiểm `clearState`, không kiểm `clearKeychain`. Keychain sống qua `clearState` trên iOS, mà đó chính là đường token đăng nhập rò sang flow sau.
  - `sub` lấy chuỗi `*.yaml` đầu tiên trong body, kể cả trong comment, chứ không phải đích của `runFlow` đầu tiên. Một comment nhắc `launch.yaml` đứng trước `runFlow` không sạch sẽ làm guard pass. (Đã kiểm: hiện không flow nào lệch.)
  - **MINOR-C1:** kiểm `clearKeychain` ở nhánh inline, và lấy đích từ dòng `runFlow` đã bỏ comment.
- **E2E_\* → tag `e2e`:** không đệ quy. Guard chỉ kiểm subflow có `E2E_` trực tiếp (`ext-sign-in`, `pay-sign-in`). `saved-launch-offline.yaml` gọi `pay-sign-in.yaml` nhưng tự nó không chứa `E2E_`, nên flow nào dùng nó mà thiếu tag sẽ lọt guard. Hiện chưa flow nào dùng subflow này, nên chưa có false-pass thật. **MINOR-C2:** tính bao đóng (subflow gọi subflow login cũng tính là login), hoặc thêm `assertTrue E2E_*` vào `saved-launch-offline.yaml`.
- **RevenueCat pre-check (exit 4):** guard kiểm file nguồn `Secrets.local.xcconfig` (được include ở `Config/Dev-Debug.xcconfig:18`), không kiểm app đang cài trên sim.
  - Pass giả có thể xảy ra khi app trên sim được build trước lúc thêm key, hoặc khi giá trị là placeholder kiểu `YOUR_KEY`.
  - Fail giả có thể xảy ra trong worktree mới (file gitignored không có ở đó) dù app trên sim đã có key. Lối thoát là đặt `SECRETS_FILE`.
  - Chấp nhận được, vì đây là cổng chặn sớm cho một lỗi cấu hình hay gặp; message không khẳng định nhiều hơn mức đó. `selects_pay_flow` khớp cách run.sh nhận đối số: chỉ là file/thư mục flow, mặc định là `flows`.
- **SAV-013 / PAY-017 "chạy thủ công":** commit chỉ thêm comment ở header. Hai flow vẫn tag `[…, p2]`, không bị `--exclude-tags` loại, nên vẫn chạy trong full suite ở appearance / cỡ chữ mặc định. Một dòng PASS ở đó **không chứng minh** layout AX của TC: đây là false-pass trong báo cáo. **MINOR-C3:** gắn tag (ví dụ `manual-ax`) và thêm tag đó vào `--exclude-tags` của run.sh, để kết quả suite không ghi PASS cho một ca chưa được dựng.

### run.sh có in giá trị key không
Không in. Kiểm key bằng `grep -q`, không ghi ra stdout. Message chỉ in tên biến và đường dẫn file. Không có `set -x`; file chạy `set -euo pipefail`. Phần E2E vẫn như cũ: chỉ truyền `-e` cho maestro, echo chỉ nói "is set / is not set".
