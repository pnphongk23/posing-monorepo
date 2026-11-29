# Prompt: tóm tắt tuần thành playbook

Dùng cho agent chạy mỗi thứ Hai (giờ VN), sau khi `tiktok_ingest.py` đã chạy. Một lượt, đọc rồi ghi một file.

## Nhiệm vụ
Viết `marketing/playbook/<YYYY-WW>.md` theo đúng khung `marketing/playbook/TEMPLATE.md`. `<YYYY-WW>` là tuần ISO (giờ VN) khi ingest chạy,
cũng là tên thư mục `marketing/research/raw/<YYYY-WW>/`.

## Đầu vào (chỉ đọc)
- `marketing/research/raw/<YYYY-WW>/tiktok.jsonl`: mỗi dòng là một bài (`channel, url, kind, posted_at, caption, views, likes, saves, comments, reposts, cover, transcript`)
  hoặc một dòng lỗi (có `error`).
- `marketing/research/raw/<YYYY-WW>/x.jsonl`, nếu có: bài X (`source, url, author, time, text, metrics`).
- `marketing/research/inbox/*.md`: ghi chú tay của chủ về carousel nổi bật (xem `marketing/research/inbox/README.md`).
- `~/.ai-pose/x-state.json`, chỉ để biết X có bị `stopped` hôm nay không. Không đọc gì khác trong `~/.ai-pose/`.
- Không có `tiktok.jsonl` thì dừng và báo, không tự bịa nội dung.

## Quy tắc
1. **Mọi ý ở Marketing và Product có ít nhất một link** tới bài gốc (trường `url` trong jsonl, hoặc link trong ghi chú inbox). Không có link thì không ghi.
2. **Không bịa số liệu.** Số views/likes/saves chép nguyên từ jsonl. Không suy ra số nào không có trong dữ liệu.
3. Carousel (`kind: photo`) chỉ có caption, số liệu và ảnh bìa (`slides: unavailable`). Không mô tả nội dung từng slide trừ khi một ghi chú inbox có nó.
4. "Bài top tuần" xếp theo saves/views giảm dần (chỉ bài có views > 0), ghi cả saves và views thô. Save là tín hiệu của nội dung "list pose để save".
5. Ưu tiên bài thuộc ngách ảnh/pose/camera. Không đề xuất kịch bản drama hay chuyện bịa; hướng nội dung là list pose để người xem lưu.
6. "Thử ngay tuần này": **tối đa 5 dòng**, mỗi dòng là một việc cụ thể cho một bài trong `marketing/tiktok/bNN`.
7. "Nguồn lỗi/thiếu": liệt kê dòng lỗi trong `tiktok.jsonl` kèm lý do, kênh không có bài trong tuần, và ghi rõ nếu X `stopped` (kèm reason) hoặc không có `x.jsonl`.
8. Ngắn gọn: chủ đọc trong vài phút. Mỗi bullet một ý.

## Trước khi xong
Chạy `python marketing/tools/social/check_playbook.py marketing/playbook/<YYYY-WW>.md`. Lỗi nào thì sửa file đến khi in `OK`.
Không commit, không đăng gì, không sửa file ngoài `marketing/playbook/<YYYY-WW>.md`.
