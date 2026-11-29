# Inbox: ghi chú tay cho playbook

Carousel TikTok chỉ lấy được caption, số liệu và ảnh bìa, không lấy được từng slide. Khi một bài đáng học, chủ (hoặc marketing) xem tay rồi dán ghi chú vào đây,
để playbook tuần có thêm nội dung thật thay vì chỉ số liệu.

## Cách dùng
1. Tạo file `marketing/research/inbox/<YYYY-MM-DD>-<slug>.md` (tuần nào dùng tuần đó; agent đọc mọi file trong thư mục này).
2. Dòng đầu là link bài gốc. Playbook cần link này để dẫn nguồn.
3. Ghi thứ mình thấy, ngắn: hook ở slide 1, bố cục các slide, CTA ở slide cuối, vì sao đáng học.
4. Ảnh chụp màn hình (nếu có) để cạnh file, cùng tên: `<ngày>-<slug>-1.png`, `-2.png`.

## Link video của X (cho `x_media.py`)
Muốn lấy transcript một video mà không cần đăng nhập X: dán link (YouTube, TikTok `/video/`, bài X) vào `marketing/research/inbox/x-<YYYY-WW>.md`, mỗi link một dòng.
`x_media.py` đọc file này cùng `x.jsonl` của tuần. Tối đa 15 video/tuần, video dài hơn 20 phút chỉ lấy metadata.

## Mẫu
```
https://www.tiktok.com/@handle/photo/0000000000000000000

- Slide 1: hook "..." (chữ lớn, nền trơn)
- Slide 2-8: mỗi slide một pose, có số thứ tự
- Slide 9: CTA mềm, nhắc tên app
- Vì sao đáng học: ...
```

Thư mục này nằm trong git: không dán thông tin cá nhân hay thứ không muốn lưu lại.
