"""repro/rangechk.py KIND DIR [ARG ...] (--try K --of N | --final): range check of one step's results.

  fig6  ROUND_DIR W         Deneb's full latency, and every other mode's increase over it (fig6_r<r>/e6)
  fig9  DIR                 per workload: the latency without @NoRely and the reduction over its groups (fig9/e9)
  fig10 ROUND_DIR SYSTEM [W ...]   Deneb's latency, or a baseline's ratio to Deneb in the same round (e10)
  table4 DIR SYSTEM         Table 4's steady runs (table4/e10): Deneb's latency, or a baseline's ratio to Deneb above the
                            Fig 10 span times table4.ratio_upper_factor (a round the baseline ran slow throughout sends
                            more control traffic per instance)

The ranges (repro/ranges.json) are the span of the same value over earlier reproductions on this testbed, widened.
--try K: a value outside its range is reported and its result files are set aside (renamed *.outlierK, so no step
reads them and the next run measures them again); exit 1 when something was set aside, else 0.  When Deneb's full
latency is outside its range only that file is set aside (the other modes' increases are relative to it).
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


def fig6(d, w):
    """[(label, value, range, unit, stems, own)] outside the range; own: Deneb's own latency."""
    e6 = os.path.join(d, "e6")
    rnd = os.path.basename(d.rstrip("/")).replace("fig6_", "")
    full = mean_ms(os.path.join(e6, f"hedices_full_{w}.json"))
    rng = RANGES["fig6"]["full_ms"][w]
    if out_of(full, rng):
        return [(f"Fig 6 {rnd} {w} full", full, rng, " ms", [os.path.join(e6, f"hedices_full_{w}")], True)]
    if not full:
        return []
    bad = []
    for m, per in RANGES["fig6"]["increase_pct"].items():
        v = mean_ms(os.path.join(e6, f"hedices_{m}_{w}.json"))
        inc = 100 * (v - full) / full if v is not None else None
        if out_of(inc, per[w]):
            bad.append((f"Fig 6 {rnd} {w} {NAME[m]}", inc, per[w], " %", [os.path.join(e6, f"hedices_{m}_{w}")], False))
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
        if out_of(v / h, rng):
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
           "fig10": lambda: fig10(rest[0], rest[1], rest[2:]), "table4": lambda: table4(rest[0], rest[1])}[kind]()
    for label, v, rng, unit, stems, own in bad:
        nd = 2 if unit == "×" else 1
        shown = f"{v:.{nd}f}{unit}" if unit != " %" else f"{v:+.1f} %"
        span = f"{rng[0]:.{nd}f}–{rng[1]:.{nd}f}"
        if final:
            print(f"   range check: {label} {shown}, outside {span} (earlier runs on this testbed), kept as measured")
        else:
            print(f"   range check: {label} {shown}, outside {span} (earlier runs on this testbed): measured again ({k}/{n})")
            set_aside(stems, k)
    if final:
        own = sum(1 for b in bad if b[5])
        sys.exit(0 if not own else 2 if own == 1 else 3)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
