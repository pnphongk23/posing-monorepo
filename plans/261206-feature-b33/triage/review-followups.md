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
