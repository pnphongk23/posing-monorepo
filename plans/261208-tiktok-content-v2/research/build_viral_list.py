"""Builds viral-list.md from fetched post stats + channel listings.

Inputs (scratch, not committed):
  /tmp/apr/pool/<id>.json   yt-dlp -J of the post (views/likes/saves/comments/shares/date/caption/music)
  /tmp/apr/chan/<handle>.json  yt-dlp --flat-playlist -J of the channel (last 14 posts)
Run: python3 -I build_viral_list.py > ../viral-list.md
"""
import datetime
import json
import statistics as st

POOL = "/tmp/apr/pool"
CHAN = "/tmp/apr/chan"

POSTS = [
    {
        "id": "7665782383077018913", "user": "duc.newyen", "kind": "duo",
        "slides": ['"Aesthetic Poses For Two People"', '"Shoulder Rest"', '"Photo Session"', '"Triangle Pose"',
                   '"Big Stepper"', '"Sit & Stand"', '"Side By Side"'],
        "present": "Mỗi dáng là một cặp: ảnh tham chiếu chuyên nghiệp (tối/đen trắng, không chữ) rồi ảnh tự làm lại cùng dáng trong phòng chung. Chữ trắng viền đen mảnh, font tròn kiểu TikTok, ~60 px, nằm 1/5 trên của ảnh (slide bìa nằm giữa). Tên dáng trong ngoặc kép, 2–3 từ. Ảnh thật, không AI. Mỗi slide giữ ~1 giây.",
        "why": "Dáng có tên dễ nhớ, người xem lưu để dùng làm danh sách khi đi chụp với bạn. Có ảnh mẫu + ảnh làm lại nên thấy ngay là làm được. Caption kêu gọi tag bạn.",
    },
    {
        "id": "7707217868747722016", "user": "duc.newyen", "kind": "duo/solo (không lộ mặt)",
        "slides": ['"We don\'t know how to pose camera shy"', '"Praying Duo"', '"Hands Over Face"', '"Shoe Mirror"',
                   '"Faceless Photo"', '"Heart Selfie"', '"Holding Phone"', '"Head Snap"', '"Follow me" (slide cuối)'],
        "present": "Cùng khuôn với bài trên nhưng đề tài 'ngại ống kính': ảnh POV từ trên xuống, chân, điện thoại che mặt. Chữ trắng viền đen, tên dáng trong ngoặc kép, ~60–70 px, nằm trên hoặc giữa. Ảnh thật.",
        "why": "Giải đúng nỗi sợ 'không biết đặt mặt ở đâu', dáng nào cũng làm được ngay không cần đẹp. Chủ đề ngại ống kính có sẵn nhu cầu lưu lại.",
    },
    {
        "id": "7710931086712245536", "user": "christof.lv", "kind": "duo",
        "slides": ['"DUO POSES FOR BESTIES PART 3"', '"SIDES"', '"LEAN & POINT"', '"POINTING"', '"LOOK AT HER"'],
        "present": "Ảnh đường phố, tên dáng chữ hoa trong ngoặc kép, font bo tròn rất dày, trắng viền đen, ~50–60 px, giữa ảnh (bìa giữa to hơn). Xen ảnh tham chiếu đen trắng. Ảnh thật, tự chụp. Là 'Part 3' của một series.",
        "why": "Series đánh số (Part 3) tạo thói quen theo dõi và lưu cả chuỗi. Dáng vui, dễ làm với bạn, caption rủ gọi bạn thân.",
    },
    {
        "id": "7713586561337658657", "user": "christof.lv", "kind": "duo (chủ đề anime)",
        "slides": ['"DUO POSES INSPIRED BY ANIMES NARUTO EDITION"', '"TRUE SIBLINGS"', '"CROUCH AND REST"', '"RIVALS"', '"PRESENTING"'],
        "present": "Mỗi dáng: khung anime gốc (manga/anime) rồi ảnh người thật làm lại trên nền tường gạch. Chữ giống bài trên. Ảnh anime là chất liệu của người khác nên khuôn của ta KHÔNG dùng; chỉ lấy ý 'chủ đề + tham chiếu → làm lại'.",
        "why": "Chủ đề cộng đồng (anime) có sẵn fan chia sẻ; caption hỏi 'Which anime is next?' kéo comment.",
    },
    {
        "id": "7704362413264506120", "user": "hamadabentoten", "kind": "duo (dáng biểu diễn)",
        "slides": ['"Crazy duo pics part 1:"', '"POSE 1:"', '"Pose 2:"', '"Pose 3:"', '"Pose 4:"'],
        "present": "Ảnh dáng 'ảo' (đá, nâng, nằm) chụp trong văn phòng xen ảnh tham chiếu nền trắng. Chữ nhỏ ở góc trên trái, trắng, viền nhẹ, đánh số 'Pose N:'. Ảnh thật.",
        "why": "Nội dung gây bất ngờ để chia sẻ (40.7K lượt chia sẻ, nhiều hơn lượt lưu nhiều bài khác). Kênh chỉ có 8 bài với tương tác rất thấp trước đó nên hệ số bị thổi phồng; dùng như tín hiệu 'dáng lạ được chia sẻ', không phải khuôn đều đặn.",
    },
    {
        "id": "7676184711462522120", "user": "styledby_taiwo", "kind": "một người (nam, hoodie)",
        "slides": ['"Best Hoodie Poses For Pictures"', '"Walk Away + Hood Grab"', '"Hands in Pockets + Side Look"',
                   '"Hand in Pocket + Forehead Touch"', '"Hood Hold"', '"Hood Pull + Face Cover"', '"Follow @styledby_taiwo For more." (slide cuối)'],
        "present": "Mỗi dáng: ảnh tham chiếu đen trắng/studio rồi ảnh tự làm lại trước cửa gỗ. Chữ trắng nhỏ (~40 px), viền mảnh, giữa ngực; bìa chữ to hơn. Ảnh thật. Có slide CTA 'Follow' ở cuối.",
        "why": "Danh sách dáng cho một đồ cụ thể (hoodie), tên dáng kiểu '+' ghép hai động tác (Walk Away + Hood Grab) nên làm theo được ngay. Caption nói thẳng 'Save for your next photoshoot'.",
    },
    {
        "id": "7679470423905455390", "user": "nalilychav", "kind": "một người (nữ)",
        "slides": ['"best poses for your next pictures"', '"Hands on hip + Walking"', '"Side + Hand over head"', '(+ ít nhất 1 dáng nữa, chữ bị cắt trong ảnh tách)'],
        "present": "Mỗi dáng: ảnh tham chiếu đường phố/cửa gỗ rồi ảnh tự làm lại trong phòng cùng một bộ đồ (nền xám, tranh trắng đen). Chữ trắng rất nhỏ (~36–40 px), không viền đậm, nằm giữa, tên dáng ghép bằng '+'. Ảnh thật. Nhạc trending.",
        "why": "Dáng một người, toàn thân, mỗi dáng gọn 2 chữ nên dễ nhớ và dễ chụp lại; người xem lưu để làm theo trước gương. 132K lượt lưu, 45% lượt thích.",
    },
    {
        "id": "7676872818121887007", "user": "nalilychav", "kind": "một người (nữ)",
        "slides": ['"best post ideas for your next pictures"', '"Crossed arms + Tree leg"', '"Side + Fixing shoes"',
                   '"Leg out + Cup on the head"', '"Walking + Looking back"'],
        "present": "Như bài trên (cùng kênh, cùng khuôn tham chiếu → làm lại): ảnh mẫu của người khác xen ảnh tự làm; chữ trắng nhỏ giữa ảnh. Ảnh thật.",
        "why": "Cùng lý do như bài 7679470423905455390; có dáng vui (Cup on the head) để dễ nhớ.",
    },
]

# Bài tham khảo cấu trúc trước/sau: KHÔNG phải slideshow (video người thật nói chuyện), ghi riêng.
REF_BEFORE_AFTER = {
    "id": "7704113228091100430", "user": "lookgoodinphotos",
    "text": 'Chữ: "STOP TAKING PHOTOS LIKE THIS" (❌ ảnh dáng cứng ôm nhau) → "TRY THIS..." → "SHIFT WEIGHT" → "CROSS LEG" → "GATHER HANDS" → "TOUCH ARM" → ✅ ảnh sau → "GET MY COUPLES POSING GUIDE details in profile" (CTA bán hướng dẫn). Một cặp, một địa điểm, cùng ánh sáng; chỉ đổi dáng. Ký hiệu ❌ / ✅ làm rõ trước/sau.',
}


def d(ts):
    return datetime.date.fromtimestamp(ts).isoformat()


def k(n):
    if n is None:
        return "?"
    return f"{n/1e6:.1f}M" if n >= 1e6 else (f"{n/1e3:.1f}K" if n >= 1e4 else f"{n:,}")


def channel_median(user, pid):
    try:
        es = json.load(open(f"{CHAN}/{user}.json"))["entries"]
    except Exception:
        return None
    es = sorted([e for e in es if e.get("timestamp")], key=lambda e: -e["timestamp"])
    rest = [e for e in es if e["id"] != pid][:12]
    if len(rest) < 8:
        return None
    return {
        "n": len(rest),
        "span": f"{d(rest[-1]['timestamp'])}..{d(rest[0]['timestamp'])}",
        **{m: st.median([e[m] for e in rest if e.get(m) is not None]) for m in ("view_count", "like_count", "save_count")},
    }


def mult(v, m):
    if m is None or not m:
        return "n/a"
    r = v / m
    if r >= 1000:
        return ">1000× (trung vị gần 0)"
    return f"{r:.1f}×" if r < 100 else f"{r:,.0f}×"


print("# Slideshow pose viral thật (đăng 2026-06 → 2026-12)\n")
print("Số liệu lấy ngày 2026-12-08, không đăng nhập: trang bài TikTok (`itemStruct.statsV2`, `collectCount` = lưu) và `yt-dlp -J`. Hệ số = số liệu bài ÷ **trung vị của tối đa 12 bài gần nhất khác của kênh** (lấy từ `yt-dlp --flat-playlist`, bỏ chính bài đó). Dựng bằng `research/build_viral_list.py` từ cache `/tmp/apr` (không commit).\n")
print("**Lưu ý cách nhận biết slideshow.** TikTok trả bài ảnh cho người xem không đăng nhập dưới dạng video mp4 (không có cờ `imagePost`). Tôi nhận ra slideshow bằng các khung hình ảnh tĩnh cắt cứng (mỗi ảnh ~1–2 giây, nhạc nền, thời lượng 11–21 giây) khi tách bằng ffmpeg; slide tách nằm ở `research/ref/<id>/` (nội bộ, không commit, không đăng lại). Không đọc được số slide chính xác từ API; số slide dưới đây là số ảnh khác nhau đếm được từ khung hình.\n")
print("**Giới hạn trung vị.** Trang kênh chỉ liệt kê tối đa 14 bài gần nhất, nên trung vị là của các bài trước ngày lấy số liệu chứ không phải quanh ngày đăng bài. Với kênh đăng mỗi ngày (duc.newyen, christof.lv) đó là bài của 1–3 tuần gần đây.\n")

rows = []
for p in POSTS:
    j = json.load(open(f"{POOL}/{p['id']}.json"))
    rows.append((p, j, channel_median(p["user"], p["id"])))

print("## Tóm tắt\n")
print("| # | Bài | Loại | Đăng | Views | Likes | Saves | Cmt | Share | Trung vị likes/saves (n bài) | Hệ số likes | Hệ số saves |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
for n, (p, j, m) in enumerate(rows, 1):
    link = f"https://www.tiktok.com/@{p['user']}/video/{p['id']}"
    med = f"{k(m['like_count'])} / {k(m['save_count'])} ({m['n']})" if m else "chưa lấy được"
    ml = mult(j["like_count"], m["like_count"]) if m else "n/a"
    ms = mult(j["save_count"], m["save_count"]) if m else "n/a"
    print(f"| {n} | [{p['user']}/{p['id']}]({link}) | {p['kind']} | {d(j['timestamp'])} | {k(j['view_count'])} | {j['like_count']:,} | {j['save_count']:,} | {j.get('comment_count')} | {k(j.get('repost_count'))} | {med} | {ml} | {ms} |")
print()

for n, (p, j, m) in enumerate(rows, 1):
    link = f"https://www.tiktok.com/@{p['user']}/video/{p['id']}"
    print(f"## {n}. @{p['user']}: {link}\n")
    print(f"- Kênh: @{p['user']} · Loại: {p['kind']} · Đăng {d(j['timestamp'])} · Thời lượng {j.get('duration')} giây")
    print(f"- Số liệu: {j['view_count']:,} views · {j['like_count']:,} likes · **{j['save_count']:,} saves** · {j.get('comment_count')} comments · {j.get('repost_count'):,} shares")
    if m:
        print(f"- Trung vị kênh ({m['n']} bài, {m['span']}): {m['view_count']:,.0f} views · {m['like_count']:,.0f} likes · {m['save_count']:,.0f} saves → **hệ số {mult(j['like_count'], m['like_count'])} likes, {mult(j['save_count'], m['save_count'])} saves, {mult(j['view_count'], m['view_count'])} views**")
    else:
        print("- Trung vị kênh: chưa lấy được (trang kênh bị chặn/timeout). Không bịa hệ số.")
    print(f"- Slide (nguyên văn, theo khung hình): {' · '.join(p['slides'])}")
    print(f"- Trình bày: {p['present']}")
    print(f"- Caption + hashtag (nguyên văn): `{(j.get('description') or '').strip()}`")
    print(f"- Nhạc: {j.get('track')} ({', '.join(j.get('artists') or [])})")
    print(f"- Vì sao lưu: {p['why']}\n")

print("## Tham khảo cấu trúc trước/sau (KHÔNG phải slideshow viral)\n")
j = json.load(open(f"{POOL}/{REF_BEFORE_AFTER['id']}.json"))
m = channel_median(REF_BEFORE_AFTER["user"], REF_BEFORE_AFTER["id"])
print(f"- https://www.tiktok.com/@{REF_BEFORE_AFTER['user']}/video/{REF_BEFORE_AFTER['id']} · đăng {d(j['timestamp'])} · {j['view_count']:,} views · {j['like_count']:,} likes · {j['save_count']:,} saves")
if m:
    print(f"- Trung vị kênh ({m['n']} bài): {m['like_count']:,.0f} likes · {m['save_count']:,.0f} saves → hệ số {mult(j['like_count'], m['like_count'])} likes, {mult(j['save_count'], m['save_count'])} saves (likes dưới ngưỡng 5×).")
print(f"- {REF_BEFORE_AFTER['text']}")
print("- Đây là **video người thật nói chuyện**, không phải slideshow, và không đạt ≥5× về likes, nên **chưa có bài trước/sau slideshow viral nào trong 6 tháng**. Khuôn `before-after-fix` trong `templates.json` dựa vào cấu trúc này, ghi là suy luận.\n")

print("## Bài đã loại (để khỏi tìm lại)\n")
print("- @yessy_boy 7675681709370658069 (10.5M views): video nhảy, không phải slideshow.")
print("- @sumicophotography 7672632003635793170: video quay liền một người, không phải slideshow.")
print("- @aadavedenoja 7685877250792656150: ghi màn hình quảng cáo app (đúng kiểu cần tránh).")
print("- @fashionandhairstyle.7 7653356589574868245: một ảnh bảng pose, không phải bộ slide.")
print("- @omgadrian 7659065253740809486 (1.2M views, 170.9K likes, 60.4K saves, 2026-07-05): video nói chuyện 74 giây.")
print("- @anastasiagerrans 7632058859045031182 (2.1M views): đăng 2026-04-24 (ngoài 6 tháng), video 116 giây.")
print("- @lookgoodinphotos 7602456283752533278 (2026-02-03): ngoài 6 tháng.")
print("- @mildredsauce 7659887003382680863 (3.8M views, 676.8K likes, 30.4K saves, 2026-07-08): video quay liền một người, không phải slideshow.")
print("- @lookgoodinphotos 7702233330309221662 (231K views, 4,111 likes, 1,111 saves, 2026-10-30; ~6,9× likes, ~10,6× saves): video người thật nói chuyện có ❌/✅ (cách sửa nụ cười), không phải slideshow.")
print("- @nalilychav 7704719655880985887 (4.6M views): video làm tóc, không phải pose.\n")

print("## Mẫu chung rút ra\n")
print("- Mọi bài ≥5× đều: ảnh thật (không AI), chữ trắng viền đen, tên dáng 1–4 từ (nhiều bài trong ngoặc kép hoặc ghép bằng '+'), không dải nền tối, không logo trên ảnh.")
print("- Hầu hết là cặp 'ảnh tham chiếu → ảnh tự làm lại' cho từng dáng (7/8 bài). Ảnh tham chiếu thường của người khác; ta chỉ lấy cấu trúc, thay bằng ảnh Pexels hoặc tự chụp.")
print("- Có 3/8 bài là một người (nalilychav ×2, styledby_taiwo); 5/8 là pose đôi. App ai-pose chủ yếu cho một người nên khuôn một người (`pose-list-tips`) là khuôn chính.")
print("- Caption ngắn, 3–5 hashtag (`#posesforpictures #poseideas #howtopose #duoposes`), nhiều bài kêu gọi lưu hoặc tag bạn.")
print("- 1 bài trong tập (styledby_taiwo) có slide cuối 'Follow'; không áp dụng.")
