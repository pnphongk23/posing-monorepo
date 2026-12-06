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
