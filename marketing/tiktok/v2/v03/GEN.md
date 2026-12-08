# GEN — v03 (before/after-fix)

Higgsfield CLI `higgsfield generate create gpt_image_2_5 … --aspect_ratio 9:16 --resolution 2k --quality high --wait`, run on 2026-12-08 with the lane's existing login (no credential read or printed).
Reference image for every gen after the first: `raw/gen/after-a.png` (same woman, same spot, same outfit). Person is not a real or famous person.

| # | file | slide | prompt idea | result |
|---|---|---|---|---|
| 1 | `raw/gen/after-a.png` | 3 | good pose: 3/4 turn, weight on back leg, one hand in pocket, chin down (no reference) | ok |
| 2 | `raw/gen/rejected/before-a.png` | 2 | same person/place: arms rigid, feet together, straight on, stiff smile | rejected: looked like normal standing |
| 3 | `raw/gen/rejected/before-b.png` | 4 | same: slouched, head forward, eyes on the ground | rejected: not bad enough |
| 4 | `raw/gen/after-b.png` | 5 | same: tall, shoulders back, hand in hair, one foot crossed | ok |
| 5 | `raw/gen/cover.png` | 1 | same: leaning on the wall, ankles crossed, hands in pockets, laughing | ok |
| 6 | `raw/gen/payoff.png` | 6 | same: mid-step toward camera, hand behind ear | ok (first try failed on an upload error before a job was created; retried once) |

| 7 | `raw/gen/before-a.png` | 2 | redo: shot from high above, shoulders shrugged, fists, feet jammed together, eyes squeezed shut | ok, used |
| 8 | `raw/gen/before-b.png` | 4 | redo: badly slouched, head dropped, eyes half shut, knees knocked, shot from hip height | ok, used |

Gens: **8 of 8** (budget used up; the person's build looks a little heavier in the slide 4 redo) (budget ≤8). Slide order: 1 cover, 2 before-a, 3 after-a, 4 before-b, 5 after-b, 6 payoff → `raw/01.png … 06.png` are copies of these files.
