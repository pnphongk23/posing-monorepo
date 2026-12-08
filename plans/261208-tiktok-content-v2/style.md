# Style cố định cho kênh (đề xuất)

Demo: `research/style-demo.png` (1 slide, ảnh Pexels), làm bằng `research/style_demo.py` (PIL). Không sửa `render_slides.py`.

## Thông số
| Mục | Giá trị |
|---|---|
| Khổ | **1080×1920** (9:16). Các mẫu viral đã xem đều full-screen dọc; chữ nằm trong vùng an toàn y 220–1400 nên không bị UI TikTok che. 1080×1350 (Alex, Canva) chừa dải trống trên/dưới, không hợp ảnh người đứng toàn thân. |
| Font | **Avenir Next Heavy** (có sẵn macOS: `/System/Library/Fonts/Avenir Next.ttc`, index 8). Nếu render trên máy không phải macOS: Montserrat ExtraBold (SIL OFL, free license). |
| Cỡ | **92 px**, dòng cách 1.12, rộng tối đa 900 px (lề 90 px mỗi bên). Đoạn ≤ 12 từ ngắt thành 2–4 dòng. |
| Màu chữ | Trắng `#FFFFFF` |
| Viền | `#0C0C0C`, **9 px** quanh chữ |
| Bóng | Bóng mờ phía sau chữ (blur 10 px, alpha ~150) để đọc được cả trên ảnh sáng |
| Vùng chữ | **Vùng trống theo từng slide** (trời, tường, sàn), không phải một y cố định. Chữ không được che mặt và không che bộ phận mà mẹo nói tới (tay, chân, vai…). Mỗi slide khai `text_top` (200–1450; mặc định 330) và `avoid` (bbox mặt + bộ phận chính, ước bằng tay trên khung 1080×1920) trong `slides.json`; `marketing/tiktok/v2/check_unique.py` báo lỗi nếu khối chữ giao `avoid`. Trong cùng một bài, giữ cùng cỡ/kiểu chữ; chỉ vị trí đổi theo ảnh. |
| Nền chữ | **Không** dải tối, **không** phủ tối cả ảnh. Viền + bóng là đủ. |
| Chữ khác trên ảnh | Không credit, không logo, không watermark. Credit Pexels/Unsplash để trong `CREDITS.md` hoặc caption. |

## Rút từ mẫu viral (`research/viral-list.md`)
- Chữ trắng có viền đen, đặt trên ảnh thật, không dải nền: cả `duc.newyen`, `christof.lv`, `styledby_taiwo` đều thế.
- Tên dáng ngắn trong ngoặc kép ("Shoulder Rest", "Hood Hold", "Pointing"): 1–3 từ, ta giữ nhưng viết thành hook ngắn kèm mẹo (xem `hooks.md`).
- Slide 1 chữ to nhất, là tiêu đề cả bộ; các slide sau đổi chữ nhưng giữ đúng vị trí và cỡ.
- Cỡ chữ của mẫu thường nhỏ hơn 92 px (khoảng 60–70 px trên canvas 1080). Ta chọn to hơn vì lỗi 5 của bộ cũ là "chữ nhỏ".

## Quy tắc đi kèm
- Một slide = một ý. Chữ trên slide không lặp lại ảnh kế bên.
- Slide cuối vẫn là ảnh thật có chữ hook, không slide đen, không "Follow for more".
- App chỉ xuất hiện ở tối đa 1 slide (ảnh màn hình thật) hoặc trong caption.
- Chỉnh màu nhẹ cho cả bộ cùng tông (độ ấm, tương phản) trước khi chèn chữ.

## Chạy lại demo
```
cd plans/261208-tiktok-content-v2/research
python3 -I style_demo.py <photo.jpg> "Your text here" style-demo.png
```
