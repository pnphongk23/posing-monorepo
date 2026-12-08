# Alex (@alexcooldev): bài gốc khác bản tóm tắt ở đâu

Đã đọc toàn văn cả 3 bài ngày 2026-12-08 (tavily_extract; bài 04-16 và 06-02 phải dùng URL `x.com/alexcooldev/article/<id>`, URL `/status/` chỉ trả phần mở đầu).
Bản tóm tắt: `plans/261129-social-tooling/alex-slideshow-technique.md`.

| Bài | Ngày | Nội dung chính |
|---|---|---|
| `.../article/2044820024695947654` | 2026-04-16 | Opus 4.7. Tải slideshow (SnapTik) → Claude rút hook + từ khoá Pinterest → ảnh Pinterest → script Node canvas ra PNG 1080×1920 → Postiz Agent CLI → Draft. Chi phí ~0 USD. |
| `.../article/2047715075457507452` | 2026-04-24 | Codex GPT-5.5 + ChatGPT Images 2.0. Claude/Codex rút **schema JSON**, ảnh lai (1 AI + còn lại Pinterest), compositor Sharp + queue BullMQ, Postiz API, 30–50 slideshow/ngày trên nhiều tài khoản. |
| `.../article/2061841430684016678` | 2026-06-02 | Opus 4.8, không code. SnapTik → Claude lập kế hoạch từng slide → ChatGPT ảnh → Pinterest → Canva 1080×1350 → Postiz. Có phần nhãn AI và Draft cho tài khoản mới. |

## Điểm bản gốc khác (hoặc bản tóm tắt bỏ sót)

1. **Bản tóm tắt ghi bài 04-16 "chưa lấy được toàn văn"**: nay đã có. Bài này **không** có JSON schema; schema `slide_number/role/text_template/visual_style_notes/image_prompt_template` nằm ở bài 04-24 (bước 1).
2. **Khổ ảnh mâu thuẫn giữa các bài**: 04-16 và 04-24 dùng 1080×1920; 06-02 (Canva) dùng 1080×1350 ("the tall TikTok size"). Bản tóm tắt gộp thành "1080×1350 hoặc 1080×1920", đúng nhưng không nói đó là hai giai đoạn khác nhau. Bài mới nhất (06-02) chọn 1350.
3. **Giới hạn hook**: bài 06-02 "dưới 12 từ" (khớp tóm tắt). Bài 04-16 chặt hơn: "dưới 10 từ" khi xin 5 biến thể, "tối đa 8 từ" khi xin 7 biến thể, kèm 3 cảm xúc (curiosity / FOMO / empathy). Bản tóm tắt chỉ nêu 12.
4. **"Không dùng step 2" thực ra không tuyệt đối trong bài gốc**: bài 06-02 cho ví dụ tốt là `"step 2: the trick that feels harder but works 3x faster."`, tức **vẫn giữ nhãn "step N" nhưng gắn thêm vế gây tò mò**. Cái bị chê là nhãn trơn `"Step 2: use active recall."`. Packet này cấm hẳn nhãn "step N": chặt hơn Alex, không mâu thuẫn.
5. **Bài 04-16 chính nó vi phạm "không nhãn khô"**: slide mẫu là `01. Pay yourself first`, `02. Kill subscriptions`, và slide cuối "Save this post / Follow for more". Đây là kiểu bộ cũ của ta cần tránh.
6. **Lớp phủ tối**: code 04-16 phủ **cả ảnh** `rgba(0,0,0,0.52)` rồi chữ trắng có bóng, không có viền. Code 04-24 dùng **gradient** (0.7 ở đáy, tối dần lên) và chữ **viền 6px**, cỡ 72px mặc định. Bản tóm tắt chỉ nói "viền hoặc bóng, có thể thêm gradient". Lớp phủ 52% toàn ảnh chính là lỗi "dải/ảnh tối" của bộ cũ (plan.md, lỗi 5), nên **không** học theo bài 04-16.
7. **Nhịp đăng**: bản tóm tắt "3–5 bài/tài khoản/ngày, cách ≥2–3 giờ" đúng với bài 04-24. Bài này cũng nói 30–50 slideshow/ngày **trên nhiều tài khoản** và "50+ tài khoản", phần ta không áp dụng. Bài 06-02 chỉ nói "a few a day is a real account".
8. **Ảnh Pinterest**: 04-24 nói ảnh Pinterest hàng đầu **phần lớn là avatar influencer do AI tạo**. Tức "ảnh thật Pinterest" trong ngách người mẫu thường là AI sẵn rồi. 06-02 cẩn trọng hơn: "nghiêng về ảnh bạn được phép dùng (ảnh của mình hoặc stock miễn phí)". Ta chỉ dùng ảnh Pexels/Unsplash/tự chụp nên bám 06-02.
9. **Draft**: 04-16 nói Draft/Notify cho **mọi** tài khoản đăng thường xuyên, và ghi chú "tài khoản phải đã đăng một thời gian và khoẻ". 06-02 giới hạn Draft cho **tài khoản mới, vài tuần đầu** (đặc biệt khi dùng VPN). Bản tóm tắt theo 06-02. Với ta (không VPN, 1 tài khoản thật) Draft là tuỳ chọn.
10. **Hashtag**: "mất 2 tài khoản vì shadowban do nhồi hashtag" chỉ có ở 04-24. Ví dụ caption của Alex dùng 2–3 hashtag (`#studytok #studytips #examseason`, `#personalfinance #moneytips`), khớp với giới hạn ≤4 của ta.
11. **Cách tìm mẫu viral**: bài 06-02 định nghĩa viral là "nhiều like hơn mức thường của kênh, nhiều comment, bị lưu và đăng lại"; 04-24 "kéo 20–50 mẫu top 30 ngày qua". Không bài nào đưa ngưỡng số, **ngưỡng ≥5× trung vị là của packet này**.
12. **Mẫu 5–10 slide**: 06-02 gợi ý "5–10 ví dụ" để thấy khuôn chung, 04-24 nói khuôn 7 slide (1 hook AI + 5 nội dung + 1 CTA), 04-16 dùng 6 slide. Bản tóm tắt không nêu độ dài.
13. **Nhãn AI**: chỉ ở 06-02: TikTok có thể tự gắn nhãn, đừng giấu, nếu bị gắn nhầm thì dùng nút khiếu nại của TikTok. Khớp bản tóm tắt.
14. **Bài 06-02 dẫn tài khoản mẫu `@nickystudy12`** (Alex dùng để quảng bá app của mình). Chưa kiểm số liệu của kênh này.

## Hệ quả cho khuôn của ta
- Giữ: hook ở mọi slide, <12 từ, ảnh lai (ảnh thật + chỉnh màu), chữ to có viền, font/màu cố định, vài hashtag.
- Bỏ: nhãn "01./step N", slide CTA "Follow for more", lớp phủ tối cả ảnh, nhiều tài khoản.
- Khổ ảnh: xem `style.md`.
