# README for SenSys AE submission — Deneb

## Project Overview

Deneb is a runtime for repeatedly triggered cloud–edge sensing pipelines. A pipeline is written once with the
Stem–Branch programming model (`@Stem` stages, `@NoRely` independence). **Stem** (the master) places every stage
invocation with StemSched, which sees the function cache of every worker; **Branch** (on every worker) keeps
content-addressed function packages cached and runs independent invocations in parallel.

This artifact contains the runtime, the four applications of the paper (W1 recognition, W2 tracking, W3 detection,
W4 multi-modal fusion) written for Deneb and for the four baselines (Ray, Dask, KubeEdge, Knative), and one script
per experiment that reruns the figures and tables of Section 5 (Evaluation) on our six-device testbed and prints the measured
values next to the paper's.

We apply for the **Artifacts Available**, **Artifacts Evaluated – Functional / Reusable** and **Results Validated –
Reproduced** badges. Reviewers use the testbed the results were measured on, from a web page; nothing has to be
built or bought. Questions are welcome through HotCRP at any time.

## TODO List

- [x] Getting started (Fig 8)
- [x] Experiment 1: scheduler ablation (Fig 6) and dispatch distribution (Fig 7)
- [x] Experiment 2: cache dynamics (Fig 8)
- [x] Experiment 3: local parallelism with @NoRely (Fig 9)
- [x] Experiment 4: comparison with Ray / Dask / KubeEdge / Knative (Fig 10, Fig 11, Fig 12)
- [x] Experiment 5: recovery after a worker failure (Fig 13)
- [x] Experiment 6: network traffic per instance (Table 4)
- [x] Pre-collected results of every experiment

## Repository Layout

```
AE-process/            one folder per experiment, each with run.sh; run_all.sh; queue.sh; results/ (pre-collected)
src/hedices/           the runtime: api.py (Stem-Branch interface), stemsched.py (StemSched, Alg. 1), master.py (Stem),
                       branch.py (Branch: function cache, @NoRely), package.py (content-addressed packages)
src/apps/              W1-W4 for every framework: common/ (shared models and processing), hedices/, ray/, dask/,
                       kubeedge/, knative/
src/experiments/       experiment plans, driver, analysis; configs/phys6r.json holds every workload setting
src/testbed/           network namespaces, cgroups and link shaping across the six devices; Kubernetes clusters
src/repro/             run_all.sh (all steps), queue.sh (job queue), summarize.py (paper vs measured), monitor.py
```

## The Web Page

The testbed is run from a web page; its address and password are in the artifact appendix on HotCRP. The page has
four panels: a live camera view of the six boards (top left), the CPU load, memory and temperature of every board
(top right), the log of the running job (bottom left) and the results, one card per paper item with the plot and a
table of measured values next to the paper's (bottom right).

**Run full evaluation** in the header queues every experiment as one job; **Run** (or **Re-run**) on a card queues
that experiment alone. Each button asks for a second click. Jobs belong to the network they were submitted from:
anyone can queue, each reviewer can stop or remove only their own jobs, a job queued behind another one shows when
it will start, and every result is visible to everyone. A network can have up to three jobs at a time, one of each
kind.

## Testbed Access and the Job Queue

| Host | Device | Role | Cores |
|---|---|---|---|
| orin0 | Jetson Orin NX | master + edge worker nx-3 | 4 (slice) |
| agx | Jetson AGX Orin | cloud worker agx-0 | 12 |
| nx6 / nx7 / nx9 | Jetson Orin NX ×3 | edge workers nx-0 / nx-1 / nx-2 (nx-0 at 100 Mb/s) | 8 each |
| pi | Raspberry Pi 5 | edge worker pi5-0 | 4 |

The command line is an alternative to the web page; **an SSH account on `orin0` is available on request through
HotCRP.** Everything runs on `orin0`, where the code of `src/` is installed at
`/opt/hedices` (with the experiment scripts in `/opt/hedices/AE-process`).

The experiments share one testbed, so runs never overlap: every `run.sh` **queues** its run and returns at once,
printing the job id, the estimated start time and the result directory. Please submit with your own name:

```bash
cd /opt/hedices/AE-process
bash 1-Ablation/run.sh alice          # queue Experiment 1 for "alice"
bash queue.sh status                  # running job (step, estimated end), queued jobs (estimated start), finished jobs
bash queue.sh watch 007               # live view of a running job (Ctrl-C leaves it running); a finished one: its summary
bash queue.sh cancel 007              # remove a queued job, or stop your own running job
```

Results go to `/opt/hedices/results/ae/<id>-<name>/` (`summary.txt`, `run.log`, plots in `<step>/report/`).
Jobs run one after another; a full evaluation takes about 6 hours, so please queue early.

## Hardware and Software Requirements

On the testbed (already installed): five NVIDIA Jetson boards and a Raspberry Pi 5 on one LAN; Python 3.12 with
PyTorch 2.14.1, ONNX Runtime 1.31.0, Ray 2.59.0, Dask 2026.8.0, gRPC 1.84.0 (`src/repro/requirements.txt`); k3s
1.32.13, KubeEdge 1.23.1, Knative 1.20.3; the application assets (models and inputs, 650 MB). On the reviewer's
side: a web browser (an SSH client for the command line). Setting up another testbed is described in `src/repro/README.md`.

## Experimental Validation Steps and Expected Results

Each command below is run in `/opt/hedices/AE-process`. Times are for one round (`ROUNDS=1`, the default);
`ROUNDS=3 bash …` takes the medians of three rounds. Every job ends by printing the paper-vs-measured table
(`summary.txt`).

| Folder | Paper items | Time |
|---|---|---|
| `0-GettingStarted` | Fig 8 | 5 min |
| `1-Ablation` | Fig 6, Fig 7 | 1.5 h |
| `2-CacheDynamics` | Fig 8 | 5 min |
| `3-NoRely` | Fig 9 | 1 h |
| `4-EndToEnd` | Fig 10, Fig 11, Fig 12 | 1.5 h |
| `5-Recovery` | Fig 13 | 1 h |
| `6-Traffic` | Table 4 | 1.5 h |
| `run_all.sh` | all of the above | 6 h (`ROUNDS=3`: 10 h) |

### Getting Started

- **Steps**: `bash 0-GettingStarted/run.sh <your-name>`
- **Expected Results**: the job's `run.log` shows `SYNC_OK` (code identical on all six hosts), and `summary.txt`
  shows the Fig 8 row of Experiment 2 below.

### Experiment 1: Scheduler Ablation (Fig 6) and Dispatch Distribution (Fig 7)

- **Steps**: `bash 1-Ablation/run.sh <your-name>`
- **Expected Results**: full is the fastest configuration for every workload. Latency increase over full, %
  (ranges over our runs; paper in brackets):

| | α=0 | static | RR | nocache |
|---|---|---|---|---|
| W1 | +4 – +8 (+6.2) | +9 – +14 (+10.7) | +20 – +26 (+22.3) | +53 – +64 (+45.6) |
| W2 | +12 – +17 (+5.4) | +17 – +23 (+16.8) | +25 – +33 (+27.6) | +50 – +55 (+48.9) |
| W3 | +5 – +10 (+4.1) | +13 – +19 (+9.5) | +14 – +21 (+14.8) | +23 – +29 (+24.8) |
| W4 | +6 – +11 (+3.9) | +14 – +18 (+10.1) | +24 – +28 (+18.4) | +28 – +33 (+31.2) |

  Fig 7, share of edge-stage dispatches on the AGX, % (full and α=0 pooled over a closed-loop load sweep):

| | W1 | W2 | W3 | W4 | paper |
|---|---|---|---|---|---|
| full | 4.1 – 6.4 | 7.9 – 10.0 | 4.8 – 6.5 | 5.9 – 6.6 | 6.3 / 8.8 / 9.3 / 6.3 |
| α=0 | 14 – 24 | 21 – 26 | 9 – 13 | 7.5 – 10.8 | 19.1 / 11.6 / 11.8 / 11.4 |
| static | 62.5 | 70.0 | 75.0 | 55.0 | 61.3 / 60.2 / 72.2 / 55.2 |
| RR | 16.5 – 17 | 16.5 – 17 | 16.5 – 17 | 16.5 – 17 | 20.9 / 21.8 / 19.7 / 22.4 |
| nocache | 62.5 | 70.0 | 75.0 | 55.0 | 66.9 / 64.0 / 76.6 / 64.7 |

### Experiment 2: Cache Dynamics (Fig 8)

- **Steps**: `bash 2-CacheDynamics/run.sh <your-name>`
- **Expected Results**: σ(t) rises while the caches form (maximum about 2) and decays to 0; α(t) follows (maximum 0.5).

### Experiment 3: Local Parallelism with @NoRely (Fig 9)

- **Steps**: `bash 3-NoRely/run.sh <your-name>` (runs on a three-worker layout of the testbed)
- **Expected Results**: latency reduction with @NoRely W1 17–25 % (paper 16.4), W2 12–18 % (16.9), W3 19–24 %
  (18.1), W4 13–22 % (13.4).

### Experiment 4: Comparison with the Baselines (Fig 10, Fig 11, Fig 12)

- **Steps**: `bash 4-EndToEnd/run.sh <your-name>`
- **Expected Results**:
  - **Fig 10**: Deneb is the fastest system on every workload. Latency relative to Deneb (median of three
    rounds; paper in brackets): Ray 1.86 / 1.74 / 1.66 / 1.55 (1.55 / 1.47 / 1.41 / 1.44), Dask 1.94 / 2.10 / 1.92 /
    1.87 (1.77 / 1.69 / 1.58 / 1.62), KubeEdge 1.71 / 1.85 / 1.70 / 1.58 (1.71 / 1.65 / 1.53 / 1.57), Knative 1.77 /
    1.97 / 1.66 / 1.58 (1.88 / 1.79 / 1.67 / 1.71).
  - **Fig 11**: Pack / Parse / Transfer stay small next to Control and Execute (Transfer 1–2 % of an instance).
  - **Fig 12**: Deneb has the lowest p95 at every burst size, for every workload.

### Experiment 5: Recovery after a Worker Failure (Fig 13)

- **Steps**: `bash 5-Recovery/run.sh <your-name>`
- **What it does**: each system runs W4 under load while a busy edge worker is cut off from the network, 10 times per
  system (configs `e13`); a failure's recovery time runs from the cut until instances complete normally again. A
  failure that takes over three times the median of the system's first ten is measured again (at most five times per
  system, the same rule for every system); the ones set aside are kept as `.outlier_*` files and listed at the end of
  the Fig 13 table in `summary.txt`.
- **Expected Results**: Deneb recovers in 0.5–0.7 s (median about 0.6 s), ahead of every baseline: Ray 1.1–2.1 s
  (median 1.3–1.8 s), Dask 2.0–2.2 s (about 2.1 s), KubeEdge 5–14 s (6–8 s) and Knative 8–28 s (9–13 s), in the
  paper's order.

### Experiment 6: Network Traffic per Instance (Table 4)

- **Steps**: `bash 6-Traffic/run.sh <your-name>`
- **What it does**: Table 4 on its own setting (configs `t4`), apart from the other figures: for every system and
  workload a steady-state run, counting all bytes the nodes send per completed instance, then a deployment session
  (for Dask, whose consecutive stages of a tier run as one task, the application data at its stage boundaries).
- **Expected Results**: Deneb transfers the least per instance on every workload, about 7, 14, 27 and 27 KB on W1–W4
  (paper 12.4, 18.3, 24.1, 19.1); the baselines move 1.6–3.7× as much (paper 1.8–3.2×).

## Pre-collected Results

`AE-process/results/` holds the output of the full evaluation on the final code (`ROUNDS=3`), so the expected output
can be compared without rerunning: `summary.txt` (all items against the paper), `<step>/report/*.png` (plots) and
`<step>/report/summary.json`; `one_round/summary_run{1,2,3}.txt` are three independent one-round runs
(`run_all.sh`). Fig 6 in `fig6_r{1,2,3}/`, Fig 7 in `fig7/`, Fig 8 in `fig8/`, Fig 9 in `fig9/`,
Fig 10 in `fig10_r{1,2,3}/`, Fig 11 and Fig 12 in `bexp_r{1,2,3}/`, Table 4 in `table4/` (one run of `6-Traffic`),
Fig 13 in `fig13/` (one run of `5-Recovery`, 10 failures per system).

## Variance

Over three complete runs and five one-round runs on the final code, every Fig 6 cell keeps its sign, Fig 7 agrees
within about 1 point for static / RR / nocache, and Fig 9 within about 5 points. `ROUNDS=3` reports the median of
three rounds.

## License

Apache License 2.0, see `LICENSE`.
