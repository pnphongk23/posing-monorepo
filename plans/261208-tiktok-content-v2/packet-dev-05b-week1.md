# Packet Dev-05b · AP-005 v2 B3: 6 bài tuần 1 + ảnh ghép (contact sheet)

TL đã duyệt B1: `templates.json`, `hooks.md`, `style.md`, `viral-list.md`. Làm theo các file này.
Đọc lại `plan.md`, mục **6 lỗi bộ cũ**. Mỗi bài phải qua checklist ở cuối packet.

## 6 bài
| Bài | Khuôn | Chủ đề (mỗi bài nội dung riêng, không trùng chữ) | Người |
|---|---|---|---|
| v01 | pose-list-tips | dáng đứng cho ảnh toàn thân (trông cao hơn, tay không thừa) | 1 người |
| v02 | camera-shy-tricks | dáng cho người ngại camera / không lộ mặt | 1 người |
| v03 | before-after-fix | lỗi tạo dáng phổ biến → sửa (ảnh trước HỎNG THẬT: tay dính người, gù, nhìn thẳng cứng, góc máy thấp…) | 1 người |
| v04 | pose-list-tips | dáng ngồi (cafe, bậc thềm, ghế) | 1 người |
| v05 | duo-pose-ideas | dáng chụp với bạn thân | 2 người |
| v06 | pose-list-tips | dáng khi đi du lịch / dạo phố | 1 người |

## Ảnh
1. **Ưu tiên ảnh thật** từ Pexels/Unsplash thường (không Unsplash+):
   - Chọn ảnh trước, rồi viết mẹo **khớp với dáng thật trong ảnh**. Không viết mẹo mà ảnh không thể hiện.
   - Mỗi ảnh chỉ dùng cho **1 bài**. Không dùng lại ảnh của r01–r03, b02–b16 hay AP-002.
   - Không người nổi tiếng, không watermark, không logo đọc được.
   - Ghi `CREDITS.md` mỗi bài. Credit KHÔNG đặt trên ảnh.
   - Cắt 1080×1920, chỉnh màu nhẹ cho cả bộ cùng tông.
2. **v03 before/after:** ảnh "trước" phải hỏng rõ, nhìn thumbnail cũng thấy, và cùng người + cùng chỗ với ảnh "sau".
   - Pexels không có ảnh như vậy thì gen bằng `higgsfield` CLI. Dùng cách và credential của lane, như packet-dev-04. KHÔNG đọc/in secret.
   - Budget **≤8 lượt gen**, ghi lại từng lượt vào `v03/GEN.md`.
   - Bài có ảnh AI phải ghi `AI: yes` trong `post.json` (chủ sẽ quyết lại nhãn AIGC).
   - Auth Higgsfield lỗi thì DỪNG, báo TL. Không login.
3. **App:** chỉ nhắc trong caption, 1 câu nhẹ ở cuối, ví dụ "copy any pose you save with posing (link in bio)". Không slide app ở bài nào. Bio TikTok đã có tên app.

## Chữ
- Dùng hook trong `hooks.md`, chỉnh được nhưng phải **<12 từ**.
- **Mỗi slide một hook/mẹo khác nhau.** Không slide "step 2". Slide cuối là ảnh thật có chữ, không slide đen trống.
- Caption: 1–2 câu, giọng nói chuyện, có câu hỏi kéo comment, ≤4 hashtag (theo `templates.json`).
- Tiếng Anh.

## Code (Dev viết, TL không sửa)
- **Renderer mới** `marketing/tiktok/v2/render_v2.py`: đọc `slides.json` của từng bài, áp **đúng** style trong `style.md` (Avenir Next Heavy 92 px, trắng, viền 9 px, bóng, đỉnh chữ y=330, không dải tối). Tái dùng `research/style_demo.py` nếu hợp. KHÔNG sửa `render_slides.py`.
- **Test** `marketing/tiktok/v2/tests/test_render_v2.py`:
  - output 1080×1920;
  - chữ nằm trong vùng an toàn;
  - không pixel nào của dải tối;
  - chữ dài bị ngắt dòng, không tràn lề 90 px;
  - **viết test trước, chạy đỏ, rồi mới code**.
- **Kiểm trùng chữ:** script `marketing/tiktok/v2/check_unique.py` báo trùng chữ giữa các slide và giữa các bài, cùng hook ≥12 từ. Chạy phải ra 0 lỗi.

## Ra
- `marketing/tiktok/v2/v01…v06/`, mỗi bài gồm `slides.json`, `raw/`, `out/NN.png`, `caption.txt`, `CREDITS.md`, `post.json` (template id, AI yes/no).
- Ảnh ghép tổng `marketing/tiktok/v2/sheet-week1.jpg`: 6 hàng, mỗi hàng 1 bài, đủ slide, và thêm 1 bản thu nhỏ ≤1600 px rộng `sheet-week1-small.jpg`.

## Checklist mỗi bài (tự kiểm, ghi đạt/không trong handback)
1. Có giá trị để lưu: mỗi slide dạy 1 dáng/mẹo làm theo được. Không quảng cáo app.
2. Không trùng chữ với bài khác (`check_unique.py` 0 lỗi).
3. Slide nào cũng có hook.
4. (v03) Ảnh trước hỏng rõ, tương phản rõ với ảnh sau.
5. Chữ to, đậm, có viền. Không dải đen, không credit trên ảnh, không slide trống.
6. Bám khuôn viral (ghi `source_posts`).

## Cấm
- Đăng, login, đọc secret, đổi setting tài khoản.
- Sửa `render_slides.py`, r01–r03, b02–b16, code app/server.
- Commit, push.
- pkill -f / pgrep -f / killall.

## Được sửa
`marketing/tiktok/v2/**`, `plans/261208-tiktok-content-v2/**`.

## Giờ dừng
CEO dừng mọi agent lúc **05:00 VN**. Trước **04:40**, dù xong hay chưa, cập nhật `plans/261208-tiktok-content-v2/research/HANDOFF.md` mục B3: bài nào xong, đang dở ở đâu, bao nhiêu lượt gen, lệnh chạy lại.

## Handback ≤15 dòng cho TL f0ef6b7c-7d5e-4813-b530-d87a176576be
Gồm: test (đỏ → xanh, số test), `check_unique` = 0, đường dẫn sheet, checklist 6 mục × 6 bài, bài nào có AI, số lượt gen.
```
Status: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT
Summary: …
Concerns/Blockers: …
```
