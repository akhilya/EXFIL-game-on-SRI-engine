#!/usr/bin/env python3
# flicker_analyze.py — luminance-series analysis of flicker capture runs.
# Usage: python tools/flicker_analyze.py _artifacts/flicker/baseline [more dirs ...]
# Metrics:
#   range  — (max-min)/mean, % — slow variation across the sweep (scene content)
#   hf     — std(series - smooth5)/mean, % — rapid fluctuation = the flicker itself
#   step   — max jump between neighbour frames per second, %/s — discrete clicks
import sys
import os
import csv

def load_series(rundir):
    stamps = {}
    csvpath = os.path.join(rundir, "timestamps.csv")
    if os.path.exists(csvpath):
        with open(csvpath) as f:
            for row in csv.DictReader(f):
                stamps[int(row["frame"])] = int(row["ms"])
    from PIL import Image
    frames = sorted(fn for fn in os.listdir(rundir) if fn.startswith("f") and fn.endswith(".jpg"))
    series, top_series, bot_series, times = [], [], [], []
    for fn in frames:
        idx = int(fn[1:5])
        img = Image.open(os.path.join(rundir, fn)).convert("L")
        small = img.resize((96, 54), Image.BILINEAR)
        px = list(small.getdata())
        n = len(px)
        series.append(sum(px) / n)
        top_series.append(sum(px[: n // 3]) / (n // 3))
        bot_series.append(sum(px[n // 3:]) / (n - n // 3))
        times.append(stamps.get(idx, idx * 200))
    return times, series, top_series, bot_series

def windowed(times, s, t0, t1):
    out = [v for v, t in zip(s, times) if t0 <= t <= t1]
    return out

def metrics(s):
    if len(s) < 8:
        return None
    mean = sum(s) / len(s)
    rng = (max(s) - min(s)) / mean * 100
    hf_vals = []
    for i in range(2, len(s) - 2):
        sm = sum(s[i - 2:i + 3]) / 5
        hf_vals.append(s[i] - sm)
    hf = (sum(v * v for v in hf_vals) / len(hf_vals)) ** 0.5 / mean * 100
    steps = [abs(s[i] - s[i - 1]) / mean * 100 for i in range(1, len(s))]
    return mean, rng, hf, max(steps)

def main():
    dirs = sys.argv[1:]
    if not dirs:
        print("specify run dirs"); sys.exit(1)
    print(f"{'run':<16} {'frames':>6} {'meanL':>7} {'range%':>7} {'hf%':>6} {'maxstep%':>8}   (sweep window 6-26s)")
    for d in dirs:
        name = os.path.basename(d.rstrip("/\\"))
        times, s, top, bot = load_series(d)
        # sweep window: rotation runs from ~2.2s after scene start; capture starts at game launch.
        # game reaches scene at ~5-7s, sweep runs ~7-29s of capture time. use 8-28s window.
        tt0 = times[0]
        rel = [t - tt0 for t in times]
        win = [(r, v) for r, v in zip(rel, s) if 8000 <= r <= 28000]
        ws = [v for _, v in win]
        m = metrics(ws if len(ws) >= 8 else s)
        if not m:
            print(f"{name:<16} {len(s):>6}  TOO FEW")
            continue
        mean, rng, hf, step = m
        print(f"{name:<16} {len(ws):>6} {mean:>7.2f} {rng:>7.1f} {hf:>6.2f} {step:>8.1f}")
        with open(os.path.join(d, "lum.csv"), "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["ms", "mean", "top", "bot"])
            for row in zip(rel, s, top, bot):
                w.writerow(row)
    # detail for first run: luminance series compact
    d0 = dirs[0]
    times, s, top, bot = load_series(d0)
    tt0 = times[0]
    rel = [t - tt0 for t in times]
    name0 = os.path.basename(d0.rstrip("/\\"))
    jumps = sorted(((abs(s[i] - s[i - 1]), rel[i], i) for i in range(1, len(s))), reverse=True)[:6]
    print(f"\ntop jumps in '{name0}' (dL, ms, frame):")
    for dj, ms, i in jumps:
        print(f"  {dj:6.2f}  @ {ms}ms  frame {i}")
    print(f"\nseries '{name0}' (per-frame meanL):")
    print(" ".join(f"{v:.0f}" for v in s))

if __name__ == "__main__":
    main()
