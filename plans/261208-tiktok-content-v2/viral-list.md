# Slideshow pose viral thật (đăng 2026-06 → 2026-12)

Số liệu lấy ngày 2026-12-08, không đăng nhập: trang bài TikTok (`itemStruct.statsV2`, `collectCount` = lưu) và `yt-dlp -J`. Hệ số = số liệu bài ÷ **trung vị của tối đa 12 bài gần nhất khác của kênh** (lấy từ `yt-dlp --flat-playlist`, bỏ chính bài đó). Dựng bằng `research/build_viral_list.py` từ cache `/tmp/apr` (không commit).

**Lưu ý cách nhận biết slideshow.** TikTok trả bài ảnh cho người xem không đăng nhập dưới dạng video mp4 (không có cờ `imagePost`). Tôi nhận ra slideshow bằng các khung hình ảnh tĩnh cắt cứng (mỗi ảnh ~1–2 giây, nhạc nền, thời lượng 11–21 giây) khi tách bằng ffmpeg; slide tách nằm ở `research/ref/<id>/` (nội bộ, không commit, không đăng lại). Không đọc được số slide chính xác từ API; số slide dưới đây là số ảnh khác nhau đếm được từ khung hình.

**Giới hạn trung vị.** Trang kênh chỉ liệt kê tối đa 14 bài gần nhất, nên trung vị là của các bài trước ngày lấy số liệu chứ không phải quanh ngày đăng bài. Với kênh đăng mỗi ngày (duc.newyen, christof.lv) đó là bài của 1–3 tuần gần đây.

## Tóm tắt

| # | Bài | Loại | Đăng | Views | Likes | Saves | Cmt | Share | Trung vị likes/saves (n bài) | Hệ số likes | Hệ số saves |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | [duc.newyen/7665782383077018913](https://www.tiktok.com/@duc.newyen/video/7665782383077018913) | duo | 2026-07-24 | 1.5M | 160,100 | 51,341 | 160 | 16.2K | 26.9K / 5,384.5 (12) | 6.0× | 9.5× |
| 2 | [duc.newyen/7707217868747722016](https://www.tiktok.com/@duc.newyen/video/7707217868747722016) | duo/solo (không lộ mặt) | 2026-11-12 | 1.0M | 138,900 | 46,542 | 271 | 17.1K | 26.9K / 5,384.5 (12) | 5.2× | 8.6× |
| 3 | [christof.lv/7710931086712245536](https://www.tiktok.com/@christof.lv/video/7710931086712245536) | duo | 2026-11-22 | 341.7K | 56,300 | 17,274 | 196 | 9,553 | 1,011.0 / 305.5 (12) | 55.7× | 56.5× |
| 4 | [christof.lv/7713586561337658657](https://www.tiktok.com/@christof.lv/video/7713586561337658657) | duo (chủ đề anime) | 2026-11-29 | 446.4K | 80,600 | 17,056 | 174 | 8,752 | 1,011.0 / 305.5 (12) | 79.7× | 55.8× |
| 5 | [hamadabentoten/7704362413264506120](https://www.tiktok.com/@hamadabentoten/video/7704362413264506120) | duo (dáng biểu diễn) | 2026-11-05 | 1.9M | 157,200 | 39,435 | 12 | 40.7K | 27.5 / 0.5 (8) | >1000× (trung vị gần 0) | >1000× (trung vị gần 0) |
| 6 | [styledby_taiwo/7676184711462522120](https://www.tiktok.com/@styledby_taiwo/video/7676184711462522120) | một người (nam, hoodie) | 2026-08-21 | 65.7K | 6,071 | 1,525 | 38 | 428 | 365.5 / 27.0 (12) | 16.6× | 56.5× |
| 7 | [nalilychav/7679470423905455390](https://www.tiktok.com/@nalilychav/video/7679470423905455390) | một người (nữ) | 2026-08-29 | 3.5M | 294,500 | 132,110 | 209 | 18.3K | 655.5 / 284.0 (12) | 449× | 465× |
| 8 | [nalilychav/7676872818121887007](https://www.tiktok.com/@nalilychav/video/7676872818121887007) | một người (nữ) | 2026-08-22 | 677.5K | 70,100 | 32,978 | 68 | 4,472 | 655.5 / 284.0 (12) | 107× | 116× |

## 1. @duc.newyen: https://www.tiktok.com/@duc.newyen/video/7665782383077018913

- Kênh: @duc.newyen · Loại: duo · Đăng 2026-07-24 · Thời lượng 18 giây
- Số liệu: 1,500,000 views · 160,100 likes · **51,341 saves** · 160 comments · 16,200 shares
- Trung vị kênh (12 bài, 2026-11-26..2026-12-07): 198,900 views · 26,850 likes · 5,384 saves → **hệ số 6.0× likes, 9.5× saves, 7.5× views**
- Slide (nguyên văn, theo khung hình): "Aesthetic Poses For Two People" · "Shoulder Rest" · "Photo Session" · "Triangle Pose" · "Big Stepper" · "Sit & Stand" · "Side By Side"
- Trình bày: Mỗi dáng là một cặp: ảnh tham chiếu chuyên nghiệp (tối/đen trắng, không chữ) rồi ảnh tự làm lại cùng dáng trong phòng chung. Chữ trắng viền đen mảnh, font tròn kiểu TikTok, ~60 px, nằm 1/5 trên của ảnh (slide bìa nằm giữa). Tên dáng trong ngoặc kép, 2–3 từ. Ảnh thật, không AI. Mỗi slide giữ ~1 giây.
- Caption + hashtag (nguyên văn): `Tag your friend @Nina Chu #posesforpictures #poseideas #bestposes #duoposes #aestheticposes`
- Nhạc: original sound (ℳ𝒶𝓃𝓊 🪽)
- Vì sao lưu: Dáng có tên dễ nhớ, người xem lưu để dùng làm danh sách khi đi chụp với bạn. Có ảnh mẫu + ảnh làm lại nên thấy ngay là làm được. Caption kêu gọi tag bạn.

## 2. @duc.newyen: https://www.tiktok.com/@duc.newyen/video/7707217868747722016

- Kênh: @duc.newyen · Loại: duo/solo (không lộ mặt) · Đăng 2026-11-12 · Thời lượng 17 giây
- Số liệu: 1,000,000 views · 138,900 likes · **46,542 saves** · 271 comments · 17,100 shares
- Trung vị kênh (12 bài, 2026-11-26..2026-12-07): 198,900 views · 26,850 likes · 5,384 saves → **hệ số 5.2× likes, 8.6× saves, 5.0× views**
- Slide (nguyên văn, theo khung hình): "We don't know how to pose camera shy" · "Praying Duo" · "Hands Over Face" · "Shoe Mirror" · "Faceless Photo" · "Heart Selfie" · "Holding Phone" · "Head Snap" · "Follow me" (slide cuối)
- Trình bày: Cùng khuôn với bài trên nhưng đề tài 'ngại ống kính': ảnh POV từ trên xuống, chân, điện thoại che mặt. Chữ trắng viền đen, tên dáng trong ngoặc kép, ~60–70 px, nằm trên hoặc giữa. Ảnh thật.
- Caption + hashtag (nguyên văn): `Tag your friend 📸 @Nina Chu #posesforpictures #poseideas #bestposes #camerashy #duoposes`
- Nhạc: son original (Trendformusic)
- Vì sao lưu: Giải đúng nỗi sợ 'không biết đặt mặt ở đâu', dáng nào cũng làm được ngay không cần đẹp. Chủ đề ngại ống kính có sẵn nhu cầu lưu lại.

## 3. @christof.lv: https://www.tiktok.com/@christof.lv/video/7710931086712245536

- Kênh: @christof.lv · Loại: duo · Đăng 2026-11-22 · Thời lượng 13 giây
- Số liệu: 341,700 views · 56,300 likes · **17,274 saves** · 196 comments · 9,553 shares
- Trung vị kênh (12 bài, 2026-12-06..2026-12-08): 9,846 views · 1,011 likes · 306 saves → **hệ số 55.7× likes, 56.5× saves, 34.7× views**
- Slide (nguyên văn, theo khung hình): "DUO POSES FOR BESTIES PART 3" · "SIDES" · "LEAN & POINT" · "POINTING" · "LOOK AT HER"
- Trình bày: Ảnh đường phố, tên dáng chữ hoa trong ngoặc kép, font bo tròn rất dày, trắng viền đen, ~50–60 px, giữa ảnh (bìa giữa to hơn). Xen ảnh tham chiếu đen trắng. Ảnh thật, tự chụp. Là 'Part 3' của một series.
- Caption + hashtag (nguyên văn): `Call ur Bestie to do these: Duo Poses📸 For Besties🫂 Part 3 #besties #posesforpictures #poses #photogenic #streetwear`
- Nhạc: original sound (ChristofDanielLove)
- Vì sao lưu: Series đánh số (Part 3) tạo thói quen theo dõi và lưu cả chuỗi. Dáng vui, dễ làm với bạn, caption rủ gọi bạn thân.

## 4. @christof.lv: https://www.tiktok.com/@christof.lv/video/7713586561337658657

- Kênh: @christof.lv · Loại: duo (chủ đề anime) · Đăng 2026-11-29 · Thời lượng 12 giây
- Số liệu: 446,400 views · 80,600 likes · **17,056 saves** · 174 comments · 8,752 shares
- Trung vị kênh (12 bài, 2026-12-06..2026-12-08): 9,846 views · 1,011 likes · 306 saves → **hệ số 79.7× likes, 55.8× saves, 45.3× views**
- Slide (nguyên văn, theo khung hình): "DUO POSES INSPIRED BY ANIMES NARUTO EDITION" · "TRUE SIBLINGS" · "CROUCH AND REST" · "RIVALS" · "PRESENTING"
- Trình bày: Mỗi dáng: khung anime gốc (manga/anime) rồi ảnh người thật làm lại trên nền tường gạch. Chữ giống bài trên. Ảnh anime là chất liệu của người khác nên khuôn của ta KHÔNG dùng; chỉ lấy ý 'chủ đề + tham chiếu → làm lại'.
- Caption + hashtag (nguyên văn): `Which anime is next?? Duo Poses🫂 Inspired by Animes: Naruto edition 📸⭐️ #naruto #anime #posesforpictures #poses #besties`
- Nhạc: original sound (ChristofDanielLove)
- Vì sao lưu: Chủ đề cộng đồng (anime) có sẵn fan chia sẻ; caption hỏi 'Which anime is next?' kéo comment.

## 5. @hamadabentoten: https://www.tiktok.com/@hamadabentoten/video/7704362413264506120

- Kênh: @hamadabentoten · Loại: duo (dáng biểu diễn) · Đăng 2026-11-05 · Thời lượng 21 giây
- Số liệu: 1,900,000 views · 157,200 likes · **39,435 saves** · 12 comments · 40,700 shares
- Trung vị kênh (8 bài, 2026-08-17..2026-11-19): 1,154 views · 28 likes · 0 saves → **hệ số >1000× (trung vị gần 0) likes, >1000× (trung vị gần 0) saves, >1000× (trung vị gần 0) views**
- Slide (nguyên văn, theo khung hình): "Crazy duo pics part 1:" · "POSE 1:" · "Pose 2:" · "Pose 3:" · "Pose 4:"
- Trình bày: Ảnh dáng 'ảo' (đá, nâng, nằm) chụp trong văn phòng xen ảnh tham chiếu nền trắng. Chữ nhỏ ở góc trên trái, trắng, viền nhẹ, đánh số 'Pose N:'. Ảnh thật.
- Caption + hashtag (nguyên văn): `Hitting them poses with @Aamir  Baddie fr #duoposes`
- Nhạc: got 2 be real (sapphire)
- Vì sao lưu: Nội dung gây bất ngờ để chia sẻ (40.7K lượt chia sẻ, nhiều hơn lượt lưu nhiều bài khác). Kênh chỉ có 8 bài với tương tác rất thấp trước đó nên hệ số bị thổi phồng; dùng như tín hiệu 'dáng lạ được chia sẻ', không phải khuôn đều đặn.

## 6. @styledby_taiwo: https://www.tiktok.com/@styledby_taiwo/video/7676184711462522120

- Kênh: @styledby_taiwo · Loại: một người (nam, hoodie) · Đăng 2026-08-21 · Thời lượng 18 giây
- Số liệu: 65,700 views · 6,071 likes · **1,525 saves** · 38 comments · 428 shares
- Trung vị kênh (12 bài, 2026-11-12..2026-12-05): 6,977 views · 366 likes · 27 saves → **hệ số 16.6× likes, 56.5× saves, 9.4× views**
- Slide (nguyên văn, theo khung hình): "Best Hoodie Poses For Pictures" · "Walk Away + Hood Grab" · "Hands in Pockets + Side Look" · "Hand in Pocket + Forehead Touch" · "Hood Hold" · "Hood Pull + Face Cover" · "Follow @styledby_taiwo For more." (slide cuối)
- Trình bày: Mỗi dáng: ảnh tham chiếu đen trắng/studio rồi ảnh tự làm lại trước cửa gỗ. Chữ trắng nhỏ (~40 px), viền mảnh, giữa ngực; bìa chữ to hơn. Ảnh thật. Có slide CTA 'Follow' ở cuối.
- Caption + hashtag (nguyên văn): `Save for your next photoshoot and follow for more.`
- Nhạc: original sound (Taiwo)
- Vì sao lưu: Danh sách dáng cho một đồ cụ thể (hoodie), tên dáng kiểu '+' ghép hai động tác (Walk Away + Hood Grab) nên làm theo được ngay. Caption nói thẳng 'Save for your next photoshoot'.

## 7. @nalilychav: https://www.tiktok.com/@nalilychav/video/7679470423905455390

- Kênh: @nalilychav · Loại: một người (nữ) · Đăng 2026-08-29 · Thời lượng 15 giây
- Số liệu: 3,500,000 views · 294,500 likes · **132,110 saves** · 209 comments · 18,300 shares
- Trung vị kênh (12 bài, 2026-11-07..2026-12-05): 19,300 views · 656 likes · 284 saves → **hệ số 449× likes, 465× saves, 181× views**
- Slide (nguyên văn, theo khung hình): "best poses for your next pictures" · "Hands on hip + Walking" · "Side + Hand over head" · (+ ít nhất 1 dáng nữa, chữ bị cắt trong ảnh tách)
- Trình bày: Mỗi dáng: ảnh tham chiếu đường phố/cửa gỗ rồi ảnh tự làm lại trong phòng cùng một bộ đồ (nền xám, tranh trắng đen). Chữ trắng rất nhỏ (~36–40 px), không viền đậm, nằm giữa, tên dáng ghép bằng '+'. Ảnh thật. Nhạc trending.
- Caption + hashtag (nguyên văn): `save this for your next photos so you never forget these poses 💘 #poseideas #pinterestaesthetic #posesforpictures`
- Nhạc: Genie In A Bottle (reavesaudios)
- Vì sao lưu: Dáng một người, toàn thân, mỗi dáng gọn 2 chữ nên dễ nhớ và dễ chụp lại; người xem lưu để làm theo trước gương. 132K lượt lưu, 45% lượt thích.

## 8. @nalilychav: https://www.tiktok.com/@nalilychav/video/7676872818121887007

- Kênh: @nalilychav · Loại: một người (nữ) · Đăng 2026-08-22 · Thời lượng 14 giây
- Số liệu: 677,500 views · 70,100 likes · **32,978 saves** · 68 comments · 4,472 shares
- Trung vị kênh (12 bài, 2026-11-07..2026-12-05): 19,300 views · 656 likes · 284 saves → **hệ số 107× likes, 116× saves, 35.1× views**
- Slide (nguyên văn, theo khung hình): "best post ideas for your next pictures" · "Crossed arms + Tree leg" · "Side + Fixing shoes" · "Leg out + Cup on the head" · "Walking + Looking back"
- Trình bày: Như bài trên (cùng kênh, cùng khuôn tham chiếu → làm lại): ảnh mẫu của người khác xen ảnh tự làm; chữ trắng nhỏ giữa ảnh. Ảnh thật.
- Caption + hashtag (nguyên văn): `save this for your next photos 💘 #poseideas #pinterestaesthetic #posesforpictures`
- Nhạc: I'll Do It (Sped Up Remix) (Heidi Montag)
- Vì sao lưu: Cùng lý do như bài 7679470423905455390; có dáng vui (Cup on the head) để dễ nhớ.

## Tham khảo cấu trúc trước/sau (KHÔNG phải slideshow viral)

- https://www.tiktok.com/@lookgoodinphotos/video/7704113228091100430 · đăng 2026-11-04 · 104,900 views · 2,875 likes · 760 saves
- Trung vị kênh (12 bài): 600 likes · 100 saves → hệ số 4.8× likes, 7.6× saves (likes dưới ngưỡng 5×).
- Chữ: "STOP TAKING PHOTOS LIKE THIS" (❌ ảnh dáng cứng ôm nhau) → "TRY THIS..." → "SHIFT WEIGHT" → "CROSS LEG" → "GATHER HANDS" → "TOUCH ARM" → ✅ ảnh sau → "GET MY COUPLES POSING GUIDE details in profile" (CTA bán hướng dẫn). Một cặp, một địa điểm, cùng ánh sáng; chỉ đổi dáng. Ký hiệu ❌ / ✅ làm rõ trước/sau.
- Đây là **video người thật nói chuyện**, không phải slideshow, và không đạt ≥5× về likes, nên **chưa có bài trước/sau slideshow viral nào trong 6 tháng**. Khuôn `before-after-fix` trong `templates.json` dựa vào cấu trúc này, ghi là suy luận.

## Bài đã loại (để khỏi tìm lại)

- @yessy_boy 7675681709370658069 (10.5M views): video nhảy, không phải slideshow.
- @sumicophotography 7672632003635793170: video quay liền một người, không phải slideshow.
- @aadavedenoja 7685877250792656150: ghi màn hình quảng cáo app (đúng kiểu cần tránh).
- @fashionandhairstyle.7 7653356589574868245: một ảnh bảng pose, không phải bộ slide.
- @omgadrian 7659065253740809486 (1.2M views, 170.9K likes, 60.4K saves, 2026-07-05): video nói chuyện 74 giây.
- @anastasiagerrans 7632058859045031182 (2.1M views): đăng 2026-04-24 (ngoài 6 tháng), video 116 giây.
- @lookgoodinphotos 7602456283752533278 (2026-02-03): ngoài 6 tháng.
- @mildredsauce 7659887003382680863 (3.8M views, 676.8K likes, 30.4K saves, 2026-07-08): video quay liền một người, không phải slideshow.
- @lookgoodinphotos 7702233330309221662 (231K views, 4,111 likes, 1,111 saves, 2026-10-30; ~6,9× likes, ~10,6× saves): video người thật nói chuyện có ❌/✅ (cách sửa nụ cười), không phải slideshow.
- @nalilychav 7704719655880985887 (4.6M views): video làm tóc, không phải pose.

## Mẫu chung rút ra

- Mọi bài ≥5× đều: ảnh thật (không AI), chữ trắng viền đen, tên dáng 1–4 từ (nhiều bài trong ngoặc kép hoặc ghép bằng '+'), không dải nền tối, không logo trên ảnh.
- Hầu hết là cặp 'ảnh tham chiếu → ảnh tự làm lại' cho từng dáng (7/8 bài). Ảnh tham chiếu thường của người khác; ta chỉ lấy cấu trúc, thay bằng ảnh Pexels hoặc tự chụp.
- Có 3/8 bài là một người (nalilychav ×2, styledby_taiwo); 5/8 là pose đôi. App ai-pose chủ yếu cho một người nên khuôn một người (`pose-list-tips`) là khuôn chính.
- Caption ngắn, 3–5 hashtag (`#posesforpictures #poseideas #howtopose #duoposes`), nhiều bài kêu gọi lưu hoặc tag bạn.
- 1 bài trong tập (styledby_taiwo) có slide cuối 'Follow'; không áp dụng.
