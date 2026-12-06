# Review `fix/maestro-guard-followups` (gốc aec5c509): 6ccd7d1c, 49eedc9f

**Verdict: APPROVED. 0 MAJOR, 4 MINOR.** Không có PASS giả nào đang xảy ra với 77 flow hiện tại. Các MINOR là lỗ tiềm ẩn: chỉ lộ ra khi có flow viết theo một mẫu mà hôm nay chưa flow nào dùng.

Cách kiểm (không chạy Maestro, không boot sim):
- `check-traceability.sh` trên nhánh: `traceability OK (77 flows)`.
- Tách khối Python của guard ra `/tmp`, chạy `python3 -I` trên 16 fixture flow/subflow tự viết.
- Dry-run `run.sh` với udid giả, `maestro`/`xcrun` là stub chỉ in đối số, và `SECRETS_FILE` trỏ tới file key rỗng hoặc key giả.

Nhánh không commit log red nào cho guard, nên các ca red bên dưới là tôi tự dựng lại.

## (1) Guard đệ quy: các ca Dev nêu
| Fixture | Kết quả |
|---|---|
| Subflow lồng 2 tầng (`flow → wrap2 (file:) → wrap1 → login có E2E_`), flow không có tag e2e | FAIL, đúng |
| Như trên nhưng có tag `e2e` | pass, đúng |
| Vòng include `loopa ↔ loopb` | không treo (`seen` chặn), pass vì không có E2E, đúng |
| Đường dẫn tương đối `../subflows/x.yaml`, `x.yaml`, dạng `file:` | đều resolve theo basename, đúng |
| `E2E_` chỉ nằm trong comment | bỏ qua, đúng |
| `E2E_` trong `runFlow: commands:` inline | FAIL, đúng |
| Launch inline chỉ có `clearState` / subflow không có `clearKeychain` | FAIL, đúng (đóng C1) |
| Comment nhắc `clean.yaml` đứng trước `runFlow` không sạch | FAIL, đúng (đóng C1) |

## (2) run.sh, nhánh chạy cả thư mục (dry-run, maestro là stub)
| Ca | Đối số maestro / kết quả |
|---|---|
| Full, không E2E, có key | `--exclude-tags=e2e,stale,manual-ax flows` |
| Full, `RUN_MANUAL_AX=1` | `--exclude-tags=e2e,stale flows` |
| Full, có E2E (giá trị giả) | `--exclude-tags=stale,manual-ax flows`; giá trị E2E chỉ truyền bằng `-e`, run.sh không echo |
| Full, key rỗng | exit 4 (còn 10 flow PAY không phải e2e/stale/manual-ax, nên chặn là đúng) |
| Chỉ PAY-017, key rỗng, không `RUN_MANUAL_AX` | không exit 4; pre-check bỏ qua flow bị skip, đúng |
| Chỉ PAY-017, key rỗng, `RUN_MANUAL_AX=1` | exit 4, đúng |
| Chế độ SHOTS: SAV-013, PAY-017, CAM-015, CAM-016 (đường dẫn repo-relative) | skip 2 flow manual-ax, chạy 2 flow kia; không skip nhầm |

Chỉ có SAV-013 và PAY-017 mô tả bước dựng `simctl ui` bằng tay (grep `simctl ui|content_size|appearance dark` trên flows/), và cả hai đều có tag. Không lọt flow manual-ax, không skip nhầm flow khác.

## (3) PASS giả còn sót: MINOR
1. **Guard clean-launch vẫn có kẽ (fixture).**
   - Pass dù không nên:
     - Có bước chạm app trước lần launch sạch đầu tiên: `- tapOn` rồi mới `runFlow: launch.yaml`; `- launchApp` trần (giữ state) rồi `tapOn`; hoặc subflow tap trước `launchApp` của chính nó.
     - `runFlow` đầu tiên có `when:` (launch sạch có điều kiện).
   - Fail dù không nên: subflow mở đầu bằng `runFlow: clean.yaml` (wrapper). Phần clean-launch không đệ quy, chỉ tìm `launchApp:` trực tiếp.
   - Sửa: xét **bước đầu tiên** (dòng `- ` đầu tiên, ngoại trừ `assertTrue` kiểm env). Bước đó phải là `launchApp:` sạch, hoặc `runFlow` không có `when` tới subflow mà bước đầu cũng sạch (đệ quy).
   - Hôm nay không flow nào dính (chỉ ACC-005:41 có `launchApp` trần, nhưng nằm giữa flow).
2. **Guard e2e còn 3 đường lọt (fixture).**
   - `- runFlow: ../subflows/login.yaml # sign in`: regex đòi `\.yaml\s*$`, nên comment cuối dòng làm guard bỏ qua subflow.
   - `onFlowStart:` / `onFlowComplete:` ở header: `steps()` cắt bỏ mọi thứ trước `---`.
   - `runFlow` tới một file trong `flows/`: `sub` chỉ nạp `subflows/`.
   - Sửa: bỏ ` #…` cuối dòng, quét thêm hook ở header, nạp cả `flows/*.yaml` vào bảng resolve.
   - Hôm nay không flow nào dùng 3 mẫu này (đã grep).
3. **`RUN_MANUAL_AX=1` chỉ là lời khai.**
   - Đặt biến mà chưa dựng sim thì SAV-013/PAY-017 vẫn PASS ở cỡ chữ thường. Đây là đúng loại PASS giả mà C3 muốn chặn.
   - Khi đặt biến và chạy full, mọi flow khác cũng chạy dưới dark/AX.
   - Sửa: run.sh đọc trạng thái thật bằng `xcrun simctl ui "$udid" appearance` và `content_size` (gọi không kèm giá trị thì in trạng thái hiện tại, theo `simctl help ui`); exit nếu không phải dark/accessibility-*. Khi `RUN_MANUAL_AX=1` thì chỉ chạy `--include-tags=manual-ax`.
4. **Danh sách file tường minh ở chế độ không-SHOTS** (đường `scripts/affected-tests.sh` → `run.sh <udid> $MAESTRO_FLOWS`).
   - Nếu chỉ có SAV-013 hoặc PAY-017 bị ảnh hưởng, maestro nhận một tập flow đã bị loại hết. Comment trong run.sh nói lời gọi như vậy bị tính là fail, tức đỏ chứ không xanh. Tôi chưa xác minh vì không chạy Maestro.
   - Hành vi này có sẵn từ trước với `e2e`/`stale`.
   - Sửa: lọc file theo tag ở cả nhánh không-SHOTS, in `skipping`, và exit 0 khi không còn file nào.

## Round 2: delta 99df247c..c244116c (2bb37755, c244116c)

**Verdict: APPROVED. 0 MAJOR, 4 MINOR.** Cả 4 MINOR của round 1 đã đóng. Không tìm thấy PASS giả trên 77 flow hiện tại.

Cách kiểm (không chạy Maestro, không chạm sim):
- `python3 -I` cho guard và selftest.
- 13 bản đột biến của guard, chạy với selftest.
- 16 fixture của round 1, chạy với guard mới.
- Dry-run `run.sh` với `xcrun`/`maestro` là stub (stub `simctl ui` trả giá trị đặt sẵn; stub maestro in đối số và trả exit code đặt sẵn).

### (1) PyYAML: có sẵn không, có tắt im lặng không
- Máy này: `python3` đầu PATH là Python.framework 3.12.10, có PyYAML 6.0.1 nằm trong site-packages hệ thống (không phải user site). Nạp được dưới `-I` (`sys.flags.isolated=1`, `no_user_site=1`).
- `/usr/bin/python3` (Python của CLT/Xcode) **không có** PyYAML. Chạy với `PATH=/usr/bin:/bin` thì guard in `check-flow-isolation: PyYAML is required (python3 -m pip install pyyaml)` và exit 1. `check-traceability.sh` exit 1, kéo theo `run.sh` dừng vì `set -e`. **Không tắt im lặng, không PASS giả.**
- Repo không có CI (không có `.github/workflows`). Chỉ máy dev và các seat agent chạy guard.
- `-I` khi chạy file còn bỏ thư mục của script khỏi `sys.path`, nên một `yaml.py` nằm cạnh script không chen vào được.

### (2) Selftest có thật sự red không
- Trên HEAD: `isolation guard selftest OK` (19/19).
- Selftest chạy với **guard cũ** (khối Python của round 1): 5 fixture WRONG (`clean-via-wrapper-subflow`, `tap-before-clean-launch`, `subflow-taps-before-its-launch`, `login-via-trailing-comment`, `login-in-onflowstart`). Đúng các kẽ round 1 đã nêu.
- Đột biến guard mới, selftest bắt được 10/13:

| Đột biến | Fixture đỏ |
|---|---|
| bỏ kiểm `when` | conditional-clean-launch |
| bỏ `clearKeychain` | launch-without-keychain |
| `referenced` không quét header | login-in-onflowstart |
| bỏ `seen` | include-loop-terminates |
| bỏ qua bước không phải launch | tap-before-clean-launch, subflow-taps-before-its-launch |
| `referenced` bỏ khoá `file:` | login-via-file-key |
| `uses_e2e` không đệ quy | 4 fixture login-* |
| không kiểm bước đầu của subflow đích | subflow-taps-before-its-launch, comment-names-clean-subflow |
| không cho `assertTrue` env đứng trước | env-assert-before-launch |

- **Sống sót:**
  - (a) `E2E_` viết trực tiếp trong hook header (không qua `runFlow`);
  - (b) bảng resolve chỉ có `subflows/`, bỏ mất `flows/` (flow gọi flow);
  - (c) so tag bằng chuỗi con (gần như tương đương, bỏ qua).
- 16 fixture của round 1 với guard mới: cả 12 ca phải fail đều FAIL (có F09 dạng `file:` đứng trước `when:`, F13 flow gọi flow, F14 onFlowStart); 4 ca phải pass đều pass, kể cả wrapper subflow từng fail sai ở round 1.

### (3) run.sh (dry-run)
| Ca | Kết quả |
|---|---|
| Full, mặc định | `--exclude-tags=e2e,stale,manual-ax flows`, exit 0 |
| Full, maestro trả rc=7 | exit 7, giữ nguyên exit code |
| `RUN_MANUAL_AX=1` + dark/AX3, có key | `--exclude-tags=e2e,stale --include-tags=manual-ax flows` |
| `RUN_MANUAL_AX=1` + dark/AX3, key rỗng | exit 4 (PAY-017 sẽ chạy nên cần key), đúng |
| `RUN_MANUAL_AX=1` + light / dark+large / sim không trả lời | exit 5, message ghi giá trị đọc được (`unknown` khi lỗi) |
| Có E2E (giá trị giả) | `--exclude-tags=stale,manual-ax`; giá trị chỉ truyền bằng `-e`, không bị echo |
| Danh sách chỉ có SAV-013 | `skipping … (manual-ax …)`, `no flow left to run`, exit 0. Không còn gọi maestro với tập rỗng (đóng MINOR-4) |
| Danh sách trộn: SAV-013, CAM-015 (repo-relative), 1 flow e2e, PAY-005 (stale); key rỗng | skip SAV-013/e2e/PAY-005, chỉ chạy CAM-015, không exit 4 |
| `flows` (thư mục) + PAY-017 | thư mục giao nguyên cho maestro (tag filter áp dụng), file PAY-017 bị skip |
| `RUN_MANUAL_AX=1` + danh sách flow thường | skip với lý do "not manual-ax…", exit 0 |
| SHOTS + AX ok / SHOTS mặc định | chỉ chạy manual-ax / chỉ chạy flow thường; bộ đếm e2e vẫn đúng |

Không flow hợp lệ nào bị skip nhầm. `skip_reason` là nguồn duy nhất cho cả 3 đường (thư mục, danh sách tường minh, SHOTS) và cho pre-check PAY.

### (4) Parse `simctl ui`
- `xcrun simctl help ui` ghi output là token trần: `light|dark|unsupported|unknown` và `extra-small…extra-extra-extra-large|accessibility-medium…accessibility-extra-extra-extra-large|unknown|unsupported`. Command substitution cắt newline cuối, nên `case "dark/accessibility-*"` khớp đúng định dạng.
- Mọi lệch chuẩn (lỗi, sim chưa boot, `unknown`, `unsupported`, định dạng mới có chữ thừa) đều rơi vào exit 5, tức fail-closed. Rủi ro còn lại chỉ ở MINOR R2-3. Phần đọc thật từ một sim đang boot chưa được chạy.

### MINOR
- **R2-1. Selftest chưa được nối vào đâu.** `check-traceability.sh` / `run.sh` không gọi nó, nên guard có thể hỏng lại mà không ai thấy. Nên gọi `./check-flow-isolation-selftest.sh` trong `check-traceability.sh` (nhanh, không cần sim).
- **R2-2. Selftest thiếu 2 fixture** để giết đột biến (a) và (b): `onFlowStart: - inputText: ${E2E_EMAIL}` (E2E trực tiếp trong hook), và flow chạy `runFlow: TC-…yaml` của một flow e2e.
- **R2-3. Kiểm AX nhận mọi `accessibility-*`.** PAY-017 cần AX5 (`accessibility-extra-extra-extra-large`), SAV-013 cần AX3 (`accessibility-extra-large`). Ở `accessibility-medium` (AX1), run.sh vẫn cho chạy cả hai, và PASS lúc đó không chứng minh AX5/AX3: đây là PASS giả một phần (dry-run E2 xác nhận). Sửa: khai cỡ yêu cầu trong header từng flow và so khớp, hoặc chạy 2 flow ở 2 lượt riêng.
- **R2-4. PyYAML là phụ thuộc mới chưa được ghi lại** ngoài message lỗi. Seat chỉ có `/usr/bin/python3` sẽ không chạy được flow nào (fail to, không PASS giả). Nên ghi vào phần Usage của run.sh / README của maestro.
