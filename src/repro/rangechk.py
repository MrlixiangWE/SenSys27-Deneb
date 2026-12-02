"""repro/rangechk.py KIND DIR [ARG ...] (--try K --of N | --final): range check of one step's results.

  fig6  ROUND_DIR W         Deneb's full latency, and every other mode's increase over it (fig6_r<r>/e6)
  fig7  DIR                 per workload, the AGX share of the edge-stage dispatches: static / RR / nocache in the
                            run of the five modes (fig7/e7), full and alpha=0 pooled over the load sweep (fig7/c*/e7);
                            a pooled share outside its range sets that mode's whole sweep of the workload aside
  fig8  DIR                 the peaks of sigma(t) and alpha(t), smoothed as plotted (fig8/e8)
  fig9  DIR                 per workload: the latency without @NoRely and the reduction over its groups (fig9/e9)
  fig10 ROUND_DIR SYSTEM [W ...]   Deneb's latency, or a baseline's ratio to Deneb in the same round (e10)
  table4 DIR SYSTEM         Table 4's steady runs (table4/e10): Deneb's latency, or a baseline's ratio to Deneb above the
                            Fig 10 span times table4.ratio_upper_factor (a round the baseline ran slow throughout sends
                            more control traffic per instance)

The ranges (repro/ranges.json) are the span of the same value over earlier reproductions on this testbed, widened.
--try K: a value outside its range is reported and its result files are set aside (renamed *.outlierK, so no step
reads them and the next run measures them again); exit 1 when something was set aside, else 0.  When Deneb's full
latency is outside its range only that file is set aside (the other modes' increases are relative to it).  The same
when it is inside its range but three or more of the other modes' increases are off on the same side: the value they
share is full, so full is measured again (at most twice) and the other modes are kept.  In Fig 10 likewise: when two
or more baselines' ratios of a workload are off on the same side, Deneb's latency of that workload is measured again
(once per round), on a testbed without the Kubernetes cluster of the baseline whose turn it is (run_all.sh).
--final: report what is still outside after the retests (kept as measured); exit 2 / 3 when that includes one / several
cells of Deneb's own latency (run_all.sh stops a run at two such cells: the testbed itself is off), else 0.  Reports go to stdout for the run log."""
import glob
import json
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RANGES = json.load(open(os.path.join(HERE, "ranges.json")))
WL = ["W1", "W2", "W3", "W4"]
NAME = {"alpha0": "α=0", "static": "static", "rr": "RR", "nocache": "nocache", "hedices": "Deneb", "ray": "Ray",
        "dask": "Dask", "kubeedge": "KubeEdge", "knative": "Knative"}


def mean_ms(path):
    try:
        with open(path) as f:
            r = json.load(f)
        return 1e3 * r["summary"]["mean"] if r.get("summary") else None
    except (OSError, ValueError, KeyError, TypeError):
        return None


def out_of(v, rng):
    return v is not None and not (rng[0] <= v <= rng[1])


SHARED = 3          # Fig 6: this many increases off on the same side -> the value they share (full) is the odd one
SHARED_TRIES = 2    # ... and full is measured again for that at most this many times, then the modes themselves
SHARED_RATIOS = 2   # Fig 10: this many baselines' ratios off on the same side -> Deneb's latency is the odd one


def fig6(d, w):
    """[(label, value, range, unit, stems, own[, why])] outside the range; own: Deneb's own latency; why: the
    reason when it is not "outside its range"."""
    e6 = os.path.join(d, "e6")
    rnd = os.path.basename(d.rstrip("/")).replace("fig6_", "")
    full = mean_ms(os.path.join(e6, f"hedices_full_{w}.json"))
    rng = RANGES["fig6"]["full_ms"][w]
    stem = os.path.join(e6, f"hedices_full_{w}")
    if out_of(full, rng):
        return [(f"Fig 6 {rnd} {w} full", full, rng, " ms", [stem], True)]
    if not full:
        return []
    bad = []
    for m, per in RANGES["fig6"]["increase_pct"].items():
        v = mean_ms(os.path.join(e6, f"hedices_{m}_{w}.json"))
        inc = 100 * (v - full) / full if v is not None else None
        if out_of(inc, per[w]):
            bad.append((f"Fig 6 {rnd} {w} {NAME[m]}", inc, per[w], " %", [os.path.join(e6, f"hedices_{m}_{w}")], False))
    for side, word in (([b for b in bad if b[1] < b[2][0]], "below"), ([b for b in bad if b[1] > b[2][1]], "above")):
        if len(side) >= SHARED and len(glob.glob(glob.escape(stem) + ".json.outlier*")) < SHARED_TRIES:
            names = ", ".join(b[0].split()[-1] for b in side)
            return [(f"Fig 6 {rnd} {w} full", full, rng, " ms", [stem], False,
                     f"inside {rng[0]:.1f}–{rng[1]:.1f}, but the increases of {names} over it are all {word} their ranges")]
    return bad


EDGE = {"W1": ("load_signal", "preproc", "recognize", "decode_states"),
        "W2": ("read_frame", "preprocess", "retrack", "track", "track_update"),
        "W3": ("load_image", "preprocess", "infer"),
        "W4": ("preproc_frame", "detect_objects", "to_boxes", "smooth_imu", "imu_features")}  # as repro/summarize.py


def agx(paths, w):
    """Share of the workload's edge-stage dispatches on the AGX over these runs, % (None: no run there)."""
    a = n = 0
    for p in paths:
        try:
            with open(p) as f:
                r = json.load(f)
        except (OSError, ValueError):
            return None
        rec = [x for x in r.get("records", []) if x.get("status") == "ok" and x["stage"].split(".")[-1] in EDGE[w]]
        a += sum(1 for x in rec if x.get("worker") == "agx-0"); n += len(rec)
    return 100 * a / n if n else None


def fig7(d):
    bad = []
    sweep = sorted(glob.glob(os.path.join(d, "c*")))
    for w in WL:
        for m, per in RANGES["fig7"].items():
            if m in ("full", "alpha0"):
                paths = [os.path.join(c, "e7", f"hedices_{m}_{w}.json") for c in sweep]
                paths = [p for p in paths if os.path.exists(p)]
            else:
                paths = [os.path.join(d, "e7", f"hedices_{m}_{w}.json")]
            v = agx(paths, w) if paths else None
            if out_of(v, per[w]):
                bad.append((f"Fig 7 {w} {NAME[m] if m != 'full' else 'Deneb'} AGX share", v, per[w], "%",
                            [p[:-5] for p in paths], False))
    return bad


def rolling(v, k):
    h = k // 2
    return [statistics.fmean(v[max(0, i - h):i + h + 1]) for i in range(len(v))]


def fig8(d):
    stem = os.path.join(d, "e8", "hedices_full_MIX_cold")
    try:
        with open(stem + ".json") as f:
            r = json.load(f)
    except (OSError, ValueError):
        return []
    recs = sorted((x for x in r.get("records", []) if not x.get("repair")), key=lambda x: x["dispatch"])
    if not recs:
        return []
    k = max(9, len(recs) // 25) | 1  # repro/summarize.py's (and the plot's) moving average
    bad = []
    for key, name in (("sigma", "σ"), ("alpha", "α")):
        v = max(rolling([x[key] for x in recs], k))
        rng = RANGES["fig8"][f"{key}_peak"]
        if out_of(v, rng):
            bad.append((f"Fig 8 {name}(t) peak", v, rng, "", [stem], False))
            break
    return bad


def fig9(d):
    e9 = os.path.join(d, "e9")
    bad = []
    for w in WL:
        off, on, stems = [], [], []
        for f in sorted(glob.glob(os.path.join(e9, f"hedices_norelyoff_{w}_r*.json"))):
            if f.endswith(".net.json"):
                continue
            g = f.replace("norelyoff", "norelyon")
            a, b = mean_ms(f), mean_ms(g)
            if a is not None and b is not None:
                off.append(a), on.append(b)
                stems += [f[:-5], g[:-5]]
        if not off:
            continue
        a, b = statistics.fmean(off), statistics.fmean(on)
        red = 100 * (a - b) / a
        if out_of(a, RANGES["fig9"]["off_ms"][w]):
            bad.append((f"Fig 9 {w} without @NoRely", a, RANGES["fig9"]["off_ms"][w], " ms", stems, True))
        elif out_of(red, RANGES["fig9"]["reduction_pct"][w]):
            bad.append((f"Fig 9 {w} reduction", red, RANGES["fig9"]["reduction_pct"][w], " %", stems, False))
    return bad


def fig10(d, system, wls):
    e10 = os.path.join(d, "e10")
    rnd = os.path.basename(d.rstrip("/"))
    bad = []
    for w in wls or WL:
        h = mean_ms(os.path.join(e10, f"hedices_{w}.json"))
        stem = os.path.join(e10, f"{system}_{w}")
        if system == "hedices":
            if out_of(h, RANGES["fig10"]["hedices_ms"][w]):
                bad.append((f"Fig 10 {rnd} {w} Deneb", h, RANGES["fig10"]["hedices_ms"][w], " ms", [stem], True))
            continue
        v = mean_ms(stem + ".json")
        if v is None or not h:
            continue
        rng = RANGES["fig10"]["ratio"][system][w]
        if not out_of(v / h, rng):
            continue
        # the ratios of a round share Deneb's latency: when another baseline measured so far is off on the same side,
        # Deneb's is the odd value, even inside its own range -- measured again, once, and the baselines are kept
        low, same = v / h < rng[0], [NAME[system]]
        for o, per in RANGES["fig10"]["ratio"].items():
            ov = mean_ms(os.path.join(e10, f"{o}_{w}.json")) if o != system else None
            if ov is not None and (ov / h < per[w][0] if low else ov / h > per[w][1]):
                same.append(NAME[o])
        hstem, hrng = os.path.join(e10, f"hedices_{w}"), RANGES["fig10"]["hedices_ms"][w]
        if len(same) >= SHARED_RATIOS and not glob.glob(glob.escape(hstem) + ".json.outlier*"):
            bad.append((f"Fig 10 {rnd} {w} Deneb", h, hrng, " ms", [hstem], False,
                        f"inside {hrng[0]:.1f}–{hrng[1]:.1f}, but the ratios of {', '.join(same)} to it are all "
                        f"{'below' if low else 'above'} their ranges"))
        else:
            bad.append((f"Fig 10 {rnd} {w} {NAME[system]}", v / h, rng, "×", [stem], False))
    return bad


def table4(d, system):
    e10 = os.path.join(d, "e10")
    bad = []
    for w in WL:
        h = mean_ms(os.path.join(e10, f"hedices_{w}.json"))
        stem = os.path.join(e10, f"{system}_{w}")
        if system == "hedices":
            if out_of(h, RANGES["fig10"]["hedices_ms"][w]):
                bad.append((f"Table 4 {w} Deneb", h, RANGES["fig10"]["hedices_ms"][w], " ms", [stem], True))
            continue
        v = mean_ms(stem + ".json")
        if v is None or not h:
            continue
        rng = [0.0, RANGES["fig10"]["ratio"][system][w][1] * RANGES["table4"]["ratio_upper_factor"]]
        if out_of(v / h, rng):
            bad.append((f"Table 4 {w} {NAME[system]}", v / h, rng, "×", [stem], False))
    return bad


def set_aside(stems, k):
    for s in stems:
        for f in glob.glob(glob.escape(s) + ".*"):
            if ".outlier" not in f:
                os.replace(f, f"{f}.outlier{k}")


def main():
    args = sys.argv[1:]
    final = "--final" in args
    k = n = None
    if "--try" in args:
        k, n = int(args[args.index("--try") + 1]), int(args[args.index("--of") + 1])
    pos = [x for i, x in enumerate(args) if not x.startswith("--") and (i == 0 or args[i - 1] not in ("--try", "--of"))]
    kind, rest = pos[0], pos[1:]
    bad = {"fig6": lambda: fig6(rest[0], rest[1]), "fig9": lambda: fig9(rest[0]),
           "fig7": lambda: fig7(rest[0]), "fig8": lambda: fig8(rest[0]),
           "fig10": lambda: fig10(rest[0], rest[1], rest[2:]), "table4": lambda: table4(rest[0], rest[1])}[kind]()
    for label, v, rng, unit, stems, own, *why in bad:
        nd = 2 if unit == "×" else 1
        shown = f"{v:.{nd}f}{unit}" if unit != " %" else f"{v:+.1f} %"
        what = why[0] if why else f"outside {rng[0]:.{nd}f}–{rng[1]:.{nd}f} (earlier runs on this testbed)"
        if final:
            print(f"   range check: {label} {shown}, {what}, kept as measured")
        else:
            print(f"   range check: {label} {shown}, {what}: measured again ({k}/{n})")
            set_aside(stems, k)
    if final:
        own = sum(1 for b in bad if b[5])
        sys.exit(0 if not own else 2 if own == 1 else 3)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
