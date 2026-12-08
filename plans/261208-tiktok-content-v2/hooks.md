# Hook variants (10 per template)

Luật: tiếng Anh, giọng nói chuyện, dưới 12 từ, không "step N", không quảng cáo app.
Mỗi template có 10 dòng gồm hook slide 1 (cover) và hook slide giữa/cuối: mọi slide đều là một hook (ký hiệu `[cover]`, `[mid]`, `[last]`).

## T1 `pose-list-tips`: mỗi slide 1 dáng + 1 mẹo
1. [cover] Save these 6 poses before your next photoshoot
2. [cover] Poses that make you look taller instantly
3. [mid] Stop standing like a soldier. Try this.
4. [mid] Hand in pocket, but do it like this
5. [mid] Turn your toes out. Thank me later.
6. [mid] This one hides your arms and nobody notices
7. [mid] Lean on anything. Instant model energy.
8. [mid] Shift your weight onto the back leg
9. [mid] Your hands stop looking weird with this trick
10. [last] Chin down a little, eyes up, trust me

## T2 `before-after-fix`: ảnh trước hỏng thật → sửa
1. [cover] You're probably posing wrong. Swipe to fix it.
2. [cover] Why your photos look stiff, and the fix
3. [cover] This is why you hate your photos
4. [cover] Same person. Same spot. One tiny change.
5. [mid] Before: arms glued to your sides
6. [mid] After: one hand moves and everything changes
7. [mid] Feet flat looks awkward. Do this instead.
8. [mid] Facing the camera straight on makes you look wider
9. [mid] Angle your shoulders and watch what happens
10. [last] Nobody told you this about photos

## T3 `duo-pose-ideas`: dáng đôi bạn
1. [cover] Duo poses for when you two have no clue
2. [cover] Tag the friend who takes bad photos
3. [cover] Steal these poses for your next trip together
4. [mid] One sits, one stands. Always works.
5. [mid] Shoulder rest: the easiest duo pose ever
6. [mid] Back to back looks way harder than it is
7. [mid] Point at each other and laugh. Done.
8. [mid] Bestie photos that don't look staged
9. [mid] Lean in, look away, look cool
10. [last] Walk toward the camera, not at it

## T4 `camera-shy-tricks`: ảnh khi ngại ống kính
1. [cover] Camera shy? These poses don't show your face.
2. [cover] Five ways to take photos without showing your face
3. [mid] Hide behind your hands, it looks aesthetic
4. [mid] Shoe mirror shot. Zero effort, looks planned.
5. [mid] Hold your phone like this and disappear
6. [mid] Faceless photos that still get saved
7. [mid] Awkward on camera? Look away on purpose.
8. [mid] Cover half your face, keep the mood
9. [mid] Try shooting from the floor, not the front
10. [last] When you hate your face, do this

## Đếm từ (bằng chứng)
Lệnh: `python3 -I research/count_hooks.py hooks.md` (đọc các dòng `N. [vai trò] hook`, tách theo khoảng trắng).

```
T1  1 words= 8 Save these 6 poses before your next photoshoot
T1  2 words= 7 Poses that make you look taller instantly
T1  3 words= 7 Stop standing like a soldier. Try this.
T1  4 words= 8 Hand in pocket, but do it like this
T1  5 words= 7 Turn your toes out. Thank me later.
T1  6 words= 8 This one hides your arms and nobody notices
T1  7 words= 6 Lean on anything. Instant model energy.
T1  8 words= 7 Shift your weight onto the back leg
T1  9 words= 8 Your hands stop looking weird with this trick
T1 10 words= 8 Chin down a little, eyes up, trust me
T2  1 words= 8 You're probably posing wrong. Swipe to fix it.
T2  2 words= 8 Why your photos look stiff, and the fix
T2  3 words= 7 This is why you hate your photos
T2  4 words= 7 Same person. Same spot. One tiny change.
T2  5 words= 6 Before: arms glued to your sides
T2  6 words= 7 After: one hand moves and everything changes
T2  7 words= 7 Feet flat looks awkward. Do this instead.
T2  8 words= 9 Facing the camera straight on makes you look wider
T2  9 words= 7 Angle your shoulders and watch what happens
T2 10 words= 6 Nobody told you this about photos
T3  1 words= 9 Duo poses for when you two have no clue
T3  2 words= 7 Tag the friend who takes bad photos
T3  3 words= 8 Steal these poses for your next trip together
T3  4 words= 6 One sits, one stands. Always works.
T3  5 words= 7 Shoulder rest: the easiest duo pose ever
T3  6 words= 9 Back to back looks way harder than it is
T3  7 words= 7 Point at each other and laugh. Done.
T3  8 words= 6 Bestie photos that don't look staged
T3  9 words= 6 Lean in, look away, look cool
T3 10 words= 7 Walk toward the camera, not at it
T4  1 words= 8 Camera shy? These poses don't show your face.
T4  2 words= 9 Five ways to take photos without showing your face
T4  3 words= 7 Hide behind your hands, it looks aesthetic
T4  4 words= 7 Shoe mirror shot. Zero effort, looks planned.
T4  5 words= 7 Hold your phone like this and disappear
T4  6 words= 6 Faceless photos that still get saved
T4  7 words= 7 Awkward on camera? Look away on purpose.
T4  8 words= 7 Cover half your face, keep the mood
T4  9 words= 8 Try shooting from the floor, not the front
T4 10 words= 7 When you hate your face, do this
T1: 10 hooks, max words 8
T2: 10 hooks, max words 9
T3: 10 hooks, max words 9
T4: 10 hooks, max words 9
ALL OK (10 per template, each < 12 words)
```
