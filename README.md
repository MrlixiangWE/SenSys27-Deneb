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

We apply for the **Artifacts Available**, **Artifacts Evaluated – Functional** and **Artifacts Validated – Results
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
- [x] Reference output of every experiment

## Repository Layout

```
AE-process/            one folder per experiment, each with run.sh; run_all.sh; queue.sh; results/ (reference output);
                       img/ (screenshots of the web page)
src/hedices/           the runtime: api.py (Stem-Branch interface), stemsched.py (StemSched, Alg. 1), master.py (Stem),
                       branch.py (Branch: function cache, @NoRely), package.py (content-addressed packages)
src/apps/              W1-W4 for every framework: common/ (shared models and processing), hedices/, ray/, dask/,
                       kubeedge/, knative/
src/experiments/       experiment plans, driver, analysis; configs/phys6r.json holds every workload setting
src/testbed/           network namespaces, cgroups and link shaping across the six devices; Kubernetes clusters
src/repro/             run_all.sh (all steps), queue.sh (job queue), summarize.py (paper vs measured), monitor.py
```

## The Web Page

The testbed is run from a web page; its address and password are in the artifact appendix on HotCRP. Everything an
evaluation needs can be done there: start experiments, follow them live, and read the results next to the paper's.

![The web page](AE-process/img/web_page.png)

1. **Job bar.** The current job: its state, who started it, how long it has run and about how long is left. The
   chips below are its steps in order (Sync, Fig 6 … Fig 13, Summary); the running step is highlighted and the bar
   underneath fills as the job proceeds. Jobs waiting in the queue appear next to it, each with its estimated start.
2. **Run full evaluation** queues every experiment as one job (about 6 hours). To its right: the queue state, the
   clock (all times on the page are AoE) and the connection indicator.
3. **Testbed camera.** A live view of the six boards.
4. **Boards.** One card per board with its role (master, edge, cloud): CPU load, memory in use, temperature and
   network traffic, updated twice a second.
5. **Run log.** What the running job is doing: steps, warm-up and measurement progress, and the mean latency of every
   run as it finishes.
6. **Results.** One card per paper item, in the paper's order. The chip on each card tells its state: Done, Running
   (with elapsed and remaining time; its table fills in as the measurements come), Queued / Waiting (it is part of a
   job that has not reached it yet), or Not run.
7. **Click a card** to open it: the plot and a table of the measured values with the paper's in brackets, as below.
   While an item is being run again, the card keeps showing its last complete result until the new one is done.
8. **Run / Re-run** queues that one experiment. Every button asks for a second click before it acts; on a job of your
   own it becomes **Stop** (or removes the job from the queue).
9. **expand all / collapse all** open or close every result card at once.

![An opened result card](AE-process/img/web_card.png)

**Using the page, step by step** (the numbers refer to the screenshot above):

1. Open the address from the appendix and enter the password. Reviewers are anonymous on the page: jobs are labelled
   Evaluator 1, 2, … The result cards show the jobs run so far, including those of other reviewers: click a card (7)
   to see its plot and table, or use **expand all** (9).
2. To run everything, click **Run full evaluation** (2; it reads **Queue full evaluation** while the testbed is busy).
   The button changes to *Click again to start · ≈ 6 h*; click it again within five seconds. To run one item, click **Run** / **Re-run** on its card (8), then *Click again to run*.
3. Follow the job: the job bar (1) shows the step it is in and the time left, the log (5) shows each measurement as it
   finishes, the boards (4) and the camera (3) show the testbed at work, and the card of the running item says
   *Running* with its own elapsed and remaining time; its table fills in as the measurements come.
4. When an item is done, its card turns to *Done* and shows the new plot and table; compare them with the paper's
   values in brackets and with the expected ranges in [Experimental Validation Steps and Expected
   Results](#experimental-validation-steps-and-expected-results).
5. To stop your job, click its button, now **Stop · job N** (on the header for a full evaluation, on the card for one
   item), then *Click again to stop*; a queued job shows **Queued · N** and is removed the same way. The testbed is reset
   in about a minute and the next job starts.

Jobs belong to the network they were submitted from. Anyone can queue, each reviewer can stop or remove only their
own jobs, and every result is visible to everyone. If another reviewer's job is running, the page marks it as in use;
a job you submit then waits in the queue and shows when it will start. A network can have up to three jobs running or
queued at a time, one of each kind.

## Testbed Access and the Job Queue

| Host | Device | Role | Cores |
|---|---|---|---|
| orin0 | Jetson Orin NX | master + edge worker nx-3 | 4 (slice) |
| agx | Jetson AGX Orin | cloud worker agx-0 | 12 |
| nx6 / nx7 / nx9 | Jetson Orin NX ×3 | edge workers nx-0 / nx-1 / nx-2 | 8 each |
| pi | Raspberry Pi 5 | edge worker pi5-0 | 4 |

The command line is an alternative to the web page; **an SSH account on `orin0` is available on request through
HotCRP.** Everything runs on `orin0`, where the code of `src/` is installed at
`/opt/hedices` (with the experiment scripts in `/opt/hedices/AE-process`).

The experiments share one testbed, so runs never overlap: every `run.sh` **queues** its run and returns at once,
printing the job id, the estimated start time and the result directory. `<name>` is any label for your job:

```bash
cd /opt/hedices/AE-process
bash 1-Ablation/run.sh run1           # queue Experiment 1 with the label "run1"
bash queue.sh status                  # running job (step, estimated end), queued jobs (estimated start), finished jobs
bash queue.sh watch 007               # live view of a running job (Ctrl-C leaves it running); a finished one: its summary
bash queue.sh cancel 007              # remove a queued job, or stop your own running job
```

Results go to `/opt/hedices/results/ae/<id>-<name>/` (`summary.txt`, `run.log`, plots in `<step>/report/`).
Jobs run one after another; a full evaluation takes about 6 hours, so please queue early.

## Hardware and Software Requirements

On the testbed (already installed): five NVIDIA Jetson boards and a Raspberry Pi 5 on one LAN; Python 3.12 with
PyTorch 2.14.1, ONNX Runtime 1.31.0, Ray 2.59.0, Dask 2026.8.0, gRPC 1.84.0 (`src/repro/requirements.txt`); k3s
1.32.13, KubeEdge 1.23.1, Knative 1.20.3; the application assets (inputs and the YOLOX model file, 550 MB). On the reviewer's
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

- **Steps**: `bash 0-GettingStarted/run.sh <name>`
- **Expected Results**: the job's `run.log` shows `SYNC_OK` (code identical on all six hosts), and `summary.txt`
  shows the Fig 8 row of Experiment 2 below.

### Experiment 1: Scheduler Ablation (Fig 6) and Dispatch Distribution (Fig 7)

- **Steps**: `bash 1-Ablation/run.sh <name>`
- **Expected Results**: full is the fastest configuration for every workload. Latency increase over full, %
  (expected range; paper in brackets):

| | α=0 | static | RR | nocache |
|---|---|---|---|---|
| W1 | +2 – +14 (+6.2) | +8 – +16 (+10.7) | +19 – +30 (+22.3) | +43 – +65 (+45.6) |
| W2 | +3 – +19 (+5.4) | +14 – +25 (+16.8) | +24 – +34 (+27.6) | +46 – +57 (+48.9) |
| W3 | +2 – +12 (+4.1) | +8 – +20 (+9.5) | +13 – +22 (+14.8) | +21 – +30 (+24.8) |
| W4 | +2 – +13 (+3.9) | +8 – +19 (+10.1) | +16 – +29 (+18.4) | +27 – +35 (+31.2) |

  Fig 7 shows, for each mode, which share of the edge-stage dispatches lands on each device class; the table lists
  the AGX, % (full and α=0 pooled over a closed-loop load sweep). A class's share depends on how many devices it has:
  the testbed of the paper has ten devices (two AGX, four Orin NX, four Pi 5), this one six (one AGX, four Orin NX, one
  Pi 5). RR, for example, spreads the dispatches evenly over the workers, so the AGX receives about 1/6 here and 2/10
  in the paper. The pattern is the same on both: full keeps edge stages on the edge devices, static and nocache move
  most of them to the AGX. Expected range; paper in brackets:

| | W1 | W2 | W3 | W4 |
|---|---|---|---|---|
| full | 5.0 – 7.0 (6.3) | 7.0 – 10.0 (8.8) | 4.0 – 10.5 (9.3) | 5.0 – 7.5 (6.3) |
| α=0 | 13 – 26 (19.1) | 10 – 27 (11.6) | 8 – 15 (11.8) | 6 – 13 (11.4) |
| static | 60 – 64 (61.3) | 58 – 72 (60.2) | 70 – 76 (72.2) | 54 – 56 (55.2) |
| RR | 15 – 24 (20.9) | 15 – 24 (21.8) | 15 – 24 (19.7) | 15 – 24 (22.4) |
| nocache | 61 – 69 (66.9) | 62 – 72 (64.0) | 74 – 79 (76.6) | 54 – 67 (64.7) |

### Experiment 2: Cache Dynamics (Fig 8)

- **Steps**: `bash 2-CacheDynamics/run.sh <name>`
- **Expected Results**: σ(t) rises while the caches form, peaks and decays to 0; α(t) follows. Peak of the plotted
  curves (expected range; paper in brackets):

| | peak |
|---|---|
| σ(t) | 1.2 – 2.0 (about 1.4) |
| α(t) | 0.4 – 0.55 (about 0.45) |

### Experiment 3: Local Parallelism with @NoRely (Fig 9)

- **Steps**: `bash 3-NoRely/run.sh <name>` (runs on a three-worker layout of the testbed)
- **Expected Results**: latency reduction with @NoRely, % (expected range; paper in brackets):

| | W1 | W2 | W3 | W4 |
|---|---|---|---|---|
| reduction | 14 – 27 (16.4) | 10 – 20 (16.9) | 16 – 26 (18.1) | 10 – 24 (13.4) |

### Experiment 4: Comparison with the Baselines (Fig 10, Fig 11, Fig 12)

- **Steps**: `bash 4-EndToEnd/run.sh <name>`
- **Expected Results**:
  - **Fig 10**: Deneb is the fastest system on every workload. Latency relative to Deneb (expected range; paper in
    brackets):

    | | W1 | W2 | W3 | W4 |
    |---|---|---|---|---|
    | Ray | 1.45 – 2.69 (1.55) | 1.40 – 1.85 (1.47) | 1.35 – 1.79 (1.41) | 1.38 – 1.70 (1.44) |
    | Dask | 1.70 – 2.29 (1.77) | 1.60 – 2.20 (1.69) | 1.50 – 2.11 (1.58) | 1.55 – 2.05 (1.62) |
    | KubeEdge | 1.58 – 1.98 (1.71) | 1.58 – 1.95 (1.65) | 1.45 – 2.10 (1.53) | 1.46 – 1.70 (1.57) |
    | Knative | 1.68 – 2.45 (1.88) | 1.72 – 2.13 (1.79) | 1.58 – 1.88 (1.67) | 1.45 – 1.80 (1.71) |

  - **Fig 11**: Pack / Parse / Transfer stay small next to Control and Execute (Transfer 1–2 % of an instance).
  - **Fig 12**: Deneb has the lowest p95 at every burst size, for every workload.

### Experiment 5: Recovery after a Worker Failure (Fig 13)

- **Steps**: `bash 5-Recovery/run.sh <name>`
- **What it does**: each system runs W4 under load while a busy edge worker is cut off from the network, 10 times per
  system (configs `e13`); a failure's recovery time runs from the cut until instances complete normally again.
- **Expected Results**: Deneb recovers first, and the systems follow in the same order as in the paper. Median
  recovery time, s:

| | Deneb | Ray | Dask | KubeEdge | Knative |
|---|---|---|---|---|---|
| median | about 0.6 | 1.1 – 1.9 | about 2.1 | 6 – 8 | 9 – 17 |

### Experiment 6: Network Traffic per Instance (Table 4)

- **Steps**: `bash 6-Traffic/run.sh <name>`
- **What it does**: Table 4 on its own setting (configs `t4`), apart from the other figures: for every system and
  workload a steady-state run, counting all bytes the nodes send per completed instance, then a deployment session
  (for Dask, whose consecutive stages of a tier run as one task, the application data at its stage boundaries).
- **Expected Results**: Deneb transfers the least per instance on every workload; the baselines move 1.5–3.7× as
  much (paper 1.8–3.2×). Deneb, KB per instance (expected range; paper in brackets):

| | W1 | W2 | W3 | W4 |
|---|---|---|---|---|
| Deneb | 7 – 14 (12.4) | 13 – 20 (18.3) | 22 – 28 (24.1) | 17 – 28 (19.1) |

## Reference Output

`AE-process/results/` holds the output of one full evaluation on the final code (`run_all.sh`, one round, `FIG13_TRIALS=5`),
as a reference for the files a job writes and their format: `summary.txt` (all items against the paper),
`<step>/report/*.png` (plots) and `<step>/report/summary.json`. Fig 6 in `fig6_r1/`, Fig 7 in `fig7/`,
Fig 8 in `fig8/`, Fig 9 in `fig9/`, Fig 10, Fig 11 and Fig 12 in `bexp_r1/`, Table 4 in `table4/`, Fig 13 in `fig13/`
(5 failures per system, as in the runs started from the web page).

## Variance

A value counts as reproduced when it lies in its expected range above. The ranges cover the values measured on this
testbed and the paper's value. One round is enough; `ROUNDS=3` reports the median of three rounds.

## License

Apache License 2.0, see `LICENSE`.
