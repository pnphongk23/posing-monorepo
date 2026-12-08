# GEN — r03

Higgsfield CLI `higgsfield generate create gpt_image_2_5 … --wait`, run from `marketing/tiktok/`. No credentials in this file.
Add Pose: 1 real job on the S2 photo (outline saved as `raw/outline.png`), via `r01/outline_job.py`.

| post | slide | file | model | params | result | note |
|---|---|---|---|---|---|---|
| r03 | S5 | `raw/gen/s5-a.png` | gpt_image_2_5 | 4:5, 2k, high, reference = S2 photo | ok |  |
| r03 | S3 | `raw/gen/s3-a.png` | gpt_image_2_5 | 4:5, 2k, high, reference = s5-a (identity) | ok |  |
| r03 | S4 preview | `raw/gen/s4-a.png` | gpt_image_2_5 | 9:16, 2k, high, reference = s5-a | redo | person too large for the frame |
| r03 | S4 preview | `raw/gen/s4-b.png` | gpt_image_2_5 | 9:16, 2k, high, reference = s5-a | ok | camera further back; used |

Gens for this post: 4. Whole batch (r01+r02+r03): 12 of the 15 budget.
