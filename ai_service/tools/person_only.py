"""Make the person-only YOLOv8n: the same weights, with the class head cut
to its first output, COCO class 0 (person).

    venv/bin/python tools/person_only.py            # -> yolov8n_person.pt
    venv/bin/python tools/person_only.py --src yolov8n.pt --dst yolov8n_person.pt

Why a cut and not a retrain. YOLOv8 has no objectness score: each class is
an independent sigmoid on the same features, so the person score of every
box is computed by its own row of the last 1x1 convolution in each of the
three class branches (Detect.cv3[i][-1], 80 rows). Keeping row 0 and its
bias gives a model whose person scores are the original's, bit for bit or
within float rounding, and which computes and outputs nothing else: output
[1, 5, A] (four box values and the person score) instead of [1, 84, A].
No training data, no new weights, nothing to validate except the cut
itself, which --check does on the raw tensors.

What changes, and why it is not a no-op. With all 80 classes, the counting
rule keeps a box only when person is its BEST class (Ultralytics' NMS with
classes=[0] takes the argmax first, then filters; Detector.kt does the
same). A box scoring 0.60 person and 0.70 backpack was dropped. With one
class there is nothing to lose to, so that box is kept when 0.60 clears the
threshold. The person-only model is therefore exactly the original with
the "best class must be person" condition removed, and the benchmark
(docs/benchmarks/person_only_*.md) measures what that does to the count.

The pretrained person class is what it was: a coat on a hook that scores
as a person still does. Fixing that is a retrain on cabin images, which
needs labelled frames from the vans.
"""
from __future__ import annotations

import argparse
import os
import sys

import torch
from ultralytics import YOLO
from ultralytics.nn.modules import Detect

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PERSON = 0


def cut(src: str, dst: str) -> YOLO:
    y = YOLO(src)
    head = y.model.model[-1]
    if not isinstance(head, Detect) or getattr(head, "end2end", False):
        sys.exit(f"{src}: expected a YOLOv8 Detect head, found {type(head).__name__}")
    if y.model.names.get(PERSON) != "person":
        sys.exit(f"{src}: class {PERSON} is {y.model.names.get(PERSON)!r}, not person")
    for branch in head.cv3:
        old = branch[-1]
        new = torch.nn.Conv2d(old.in_channels, 1, kernel_size=1, bias=True)
        with torch.no_grad():
            new.weight.copy_(old.weight[PERSON:PERSON + 1])
            new.bias.copy_(old.bias[PERSON:PERSON + 1])
        branch[-1] = new
    head.nc = 1
    head.no = head.nc + head.reg_max * 4
    y.model.nc = 1
    y.model.yaml["nc"] = 1
    y.model.names = {0: "person"}
    y.save(dst)
    return YOLO(dst)


def check(src: str, dst: str) -> float:
    """The person-only raw output against rows 0..4 of the original's."""
    full, person = YOLO(src).model.eval().float(), YOLO(dst).model.eval().float()
    worst = 0.0
    torch.manual_seed(0)
    with torch.no_grad():
        for size in (320, 416, 640):
            x = torch.rand(2, 3, size, size)
            a, b = full(x), person(x)
            a = a[0] if isinstance(a, (list, tuple)) else a
            b = b[0] if isinstance(b, (list, tuple)) else b
            anchors = sum((size // s) ** 2 for s in (8, 16, 32))
            assert tuple(a.shape) == (2, 84, anchors), a.shape
            assert tuple(b.shape) == (2, 5, anchors), b.shape
            diff = (a[:, :5] - b).abs().max().item()
            worst = max(worst, diff)
            print(f"  {size} px: output {list(b.shape)} vs {list(a.shape)}, "
                  f"largest difference in box and person score {diff:.2e}")
    return worst


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", default=os.path.join(HERE, "yolov8n.pt"))
    ap.add_argument("--dst", default=os.path.join(HERE, "yolov8n_person.pt"))
    args = ap.parse_args()
    y = cut(args.src, args.dst)
    head = y.model.model[-1]
    print(f"{args.dst}: {os.path.getsize(args.dst) / 1e6:.2f} MB, nc={head.nc}, "
          f"names={y.model.names}, parameters {sum(p.numel() for p in y.model.parameters()):,} "
          f"(was {sum(p.numel() for p in YOLO(args.src).model.parameters()):,})")
    worst = check(args.src, args.dst)
    if worst > 1e-4:
        print(f"FAIL: the cut changed the person scores (largest difference {worst:.2e})")
        return 1
    print("OK: the person-only model's boxes and person scores are the original's.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
