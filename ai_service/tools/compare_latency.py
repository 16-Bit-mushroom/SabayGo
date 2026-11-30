"""Laptop CPU latency, the COCO yolov8n against the person-only cut, side by
side on the same frames, at the counting rule's thresholds.

    venv/bin/python tools/compare_latency.py [--frames 300] [--sizes 640,416,320]

The two models alternate frame by frame, so drift in clock speed or heat
falls on both alike. Ultralytics' own timings per frame: preprocess,
inference (the network) and postprocess (NMS). Run it on a quiet machine;
the phone's figures come from its own Benchmark screen, not from here.
"""
from __future__ import annotations

import argparse
import csv
import os
import statistics as st

from ultralytics import YOLO

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--manifest", default=os.path.join(HERE, "eval", "manifest.csv"))
    ap.add_argument("--frames", type=int, default=300)
    ap.add_argument("--warmup", type=int, default=20)
    ap.add_argument("--sizes", default="640,416,320")
    args = ap.parse_args()
    with open(args.manifest, newline="", encoding="utf-8") as fh:
        paths = [r["image_path"] for r in csv.DictReader(fh) if r["condition"] == "original"]
    paths = paths[:args.frames]
    models = {"yolov8n (80 classes)": YOLO(os.path.join(HERE, "yolov8n.pt")),
              "yolov8n_person": YOLO(os.path.join(HERE, "yolov8n_person.pt"))}
    print(f"{len(paths)} frames each, {args.warmup} warm-up; median (p95) ms")
    print(f"{'size':>4}  {'model':22} {'preprocess':>12} {'inference':>12} {'postprocess':>12} {'total':>12}")
    for size in (int(s) for s in args.sizes.split(",")):
        times = {k: {"preprocess": [], "inference": [], "postprocess": [], "total": []} for k in models}
        for i, p in enumerate(paths[:args.warmup] + paths):
            for name, m in models.items():
                r = m.predict(p, imgsz=size, conf=0.45, iou=0.50, classes=[0],
                              device="cpu", verbose=False)[0]
                if i < args.warmup:
                    continue
                for k in ("preprocess", "inference", "postprocess"):
                    times[name][k].append(r.speed[k])
                times[name]["total"].append(sum(r.speed.values()))
        for name, t in times.items():
            cells = []
            for k in ("preprocess", "inference", "postprocess", "total"):
                v = sorted(t[k])
                cells.append(f"{st.median(v):6.2f} ({v[int(0.95 * (len(v) - 1))]:5.2f})")
            print(f"{size:>4}  {name:22} " + " ".join(f"{c:>12}" for c in cells))


if __name__ == "__main__":
    main()
