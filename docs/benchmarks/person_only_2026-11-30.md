# Person-only YOLOv8n against the 80-class model, 30 Nov 2026

**Result: the same count on every frame, slightly less work.** Cutting the
model down to its person output changes no count, no score and no box.
It saves the 79 other class scores the counting rule never used: about
1.5–3 % of the time on this laptop. It is not a more accurate person
detector, and it cannot be one without retraining.

## What was made

`ai_service/tools/person_only.py` takes the pretrained `yolov8n.pt` and
keeps row 0 (COCO class 0, person) of the last 1×1 convolution in each of
the three class branches of the Detect head, with its bias. YOLOv8 has
no objectness score; each class is its own sigmoid on shared features,
so the person score of every box is computed by that row alone. Nothing
is trained and no weight changes.

| | 80-class | person-only |
|---|---|---|
| Parameters | 3,157,200 | 3,138,003 |
| Output | [1, 84, A] | [1, 5, A] (4 box values, person score) |
| Phone files | `yolov8n_320/416.tflite`, 12.8 MB | `yolov8n_person_320/416.tflite`, 12.7 MB |

A = 2,100 anchors at 320 px, 3,549 at 416, 8,400 at 640.

## Proof that the cut is exact

1. **Raw tensors** (`person_only.py`, run on every export). The
   person-only output against rows 0–4 of the full output, on random
   input at 320, 416 and 640 px: largest difference 9×10⁻¹³, i.e. float
   rounding.
2. **The phone's files on real frames.** Both LiteRT files at 320 and 416
   px, run through `Detector.kt`'s rule (person ≥ 0.45, best class, NMS
   0.50) on the first 400 original frames of the manifest: largest
   difference in box and person score 0.0, and the same count on all 400
   at both sizes.
3. **The evaluation harness at 320 px** (`eval/evaluate.py --sweep
   --imgsz 320`, the phone's input), 11,501 frames (1,643 images × 7
   conditions), five thresholds: Tables 1–4 are **identical** to the
   16 Nov run of the 80-class model
   (`ai_count_2026-11-16_1621_imgsz320.txt`), and so is every per-image
   row (count and average confidence) of the CSV. Report:
   `ai_count_2026-11-30_1924_person_imgsz320.txt`. Headline at the
   deployed 0.45: MAE 0.452, exact 70.2 %, leakage-rule false alarm
   2.3 %, one hidden passenger caught 72.4 %, unchanged.

The full harness was not rerun at 416 and 640 px; items 1 and 2 cover
416, and 640 is the paper's figure for the server, which no longer
runs.

## Why nothing changed

The only behaviour the cut could change is the "best class must be
person" condition: with 80 classes, a box scoring 0.60 person and 0.70
backpack is dropped; with one class, it would be kept. On these frames
that never happened at any threshold from 0.25 up. When the person
score clears 0.25, no other COCO class outscores it on the same box.

## Speed

Laptop CPU (x86_64, 16 threads, PyTorch 2.15 CPU, Ultralytics 8.4.215),
`ai_service/tools/compare_latency.py`: 300 original frames, 20 warm-up,
the two models alternating frame by frame on a quiet machine. Median
(p95) ms per frame, Ultralytics' own timings:

| Input | Model | Inference | Postprocess (NMS) | Total | Change |
|---|---|---|---|---|---|
| 640 | 80-class | 33.95 (46.21) | 0.91 | 35.62 (48.24) | |
| 640 | person-only | 33.00 (41.30) | 0.85 | 34.59 (43.07) | −2.9 % |
| 416 | 80-class | 14.48 (19.10) | 0.70 | 15.96 (21.10) | |
| 416 | person-only | 14.27 (17.94) | 0.68 | 15.72 (19.84) | −1.5 % |
| 320 | 80-class | 12.85 (20.52) | 0.75 | 14.16 (22.71) | |
| 320 | person-only | 12.71 (19.87) | 0.73 | 13.92 (22.25) | −1.7 % |

The LiteRT files on the same laptop (XNNPACK, 4 threads, 400 frames,
with other work running): 14.5 → 14.3 ms at 320, 24.2 → 23.8 ms at 416.
The harness's own latency table (Table 5 of the 320 px report) was taken
while the phone models were being exported, so it is not a comparison.

The saving is the one class branch's last convolution (80 outputs → 1
at three scales, about 1 % of the network's arithmetic), the sigmoid and
copy of 79 × A values, and the decoder's search for the best class (on
the phone, 79 comparisons for each anchor that clears the threshold).
On the phone the output buffer read back from the accelerator shrinks
from 84 × A to 5 × A floats (705 KB → 42 KB at 320 px), which may count
for more on the GPU backends than on the CPU. Only the phone's own
Benchmark can say: it lists both models, and a Sweep times them side by
side (not run yet; the new APK is built but not installed).

## What it does not fix

The hanging clothes counted as a person in the van test were a wrong
**person** score: the person-only model gives the same score and counts
them the same. Making the detector better at people in a cabin, and
worse at coats on hooks, is a fine-tune on labelled frames from the
vans, not a change to the head.

## Recommendation

Either model can run on the phone with no change to the count. Keep
counting on the 80-class files (`Link.MODELS`) until the phone Sweep has
timed both; switch to the person-only files if the phone shows a gain,
since the count is proven the same. The paper can say the detector is
restricted to the person class at the output layer, with these three
checks as the evidence that it changes no count.
