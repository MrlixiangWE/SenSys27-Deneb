# Reproducing the evaluation

One script runs every figure and table of the evaluation on the six-device testbed and prints the
measured values next to the paper's:

```bash
cd /opt/hedices            # this repository, at the same path on every host
bash repro/run_all.sh      # or: bash repro/run_all.sh fig6 fig10 summary
```

One round of everything (`ROUNDS=1 bash repro/run_all.sh sync hexp bexp table4 fig13 summary`) takes about
6 hours, three rounds about 10 hours. On a shared testbed, queue runs with `repro/queue.sh submit <name> <step>...`
(or the per-experiment scripts in `AE-process/`): jobs run one at a time, and a run started by hand refuses to
start while a queued job holds the testbed.
Each step skips result files that already exist, so an interrupted run is resumed by starting it again.
Results go to `results/repro/` (`REPRO_OUT` changes it); the paper-vs-measured table is written to
`results/repro/summary.txt`.

## Testbed

Six workers on five Jetson boards and a Raspberry Pi 5 (`testbed/topology_phys6r_nd.json`):

| Host | Address | Role | Cores | Link |
|---|---|---|---|---|
| Orin (orin0) | 192.168.3.4 | master + worker nx-3 | 4 (slice) | 1 Gb/s |
| AGX Orin | 192.168.3.5 | agx-0 (cloud tier) | 12 | 1 Gb/s |
| Orin NX | 192.168.3.6 | nx-0 | 8 | 100 Mb/s |
| Orin NX | 192.168.3.7 | nx-1 | 8 | 1 Gb/s |
| Orin NX | 192.168.3.9 | nx-2 | 8 | 1 Gb/s |
| Raspberry Pi 5 | 192.168.3.116 | pi5-0 | 4 | 1 Gb/s |

The testbed (`testbed/tb.py`) joins the hosts' bridges with a VXLAN overlay, runs every node in its own
network namespace and cgroup slice, and shapes the cross-tier links to 100 Mb/s (Fig 6/7 topology `_nd`;
the other figures add nothing on top).  Fig 9 runs on `topology_phys6r_f9b.json` (agx-0, nx-1, nx-2).
Different addresses or users: edit the topology files and `repro/hosts`.

## Setup (once)

On every host, as the user that owns `/opt/hedices`:

1. Clone this repository to `/opt/hedices`.
2. Python 3.12 virtualenv: `python3.12 -m venv /opt/hedices/.venv && /opt/hedices/.venv/bin/pip install -r repro/requirements.txt`.
3. Native execution channel: `bash hedices/native/build.sh` (builds `_hedx.*.so` for the host's Python).
4. Application assets in `/opt/hedices/assets/` (not in git, 650 MB): `script_model_cpu.pt` (W3 detector),
   `yoloxna-320.onnx` (W2 / W4 detector), `pics40.npz` (frames), `w1/` (`model_weights`, `CurrentDSet`,
   `TotalCurrent.npy`: the W1 recognizer and its signal data).  Copy them from the original testbed.
5. Passwordless `sudo` (the testbed creates namespaces, cgroups, qdiscs) and, from the master, key-based
   ssh to every worker (`REPRO_SSH_KEY`, default `~/.ssh/id_hedices`).

On the master only:

6. `cp repro/hosts.example repro/hosts` and adjust it.
7. Kubernetes baselines: `bash repro/k8s_fetch.sh` (k3s 1.32.13, KubeEdge 1.23.1, EdgeMesh 1.17.0,
   Knative 1.20.3 + Kourier); Docker for the local image registry (`testbed/k8s.py` builds and pushes the
   application images itself each time it brings a cluster up).
8. `bash repro/run_all.sh sync` pushes the code to the workers and compares checksums (`SYNC_OK`).
   Run it again after any change to the code.

## What each step runs

All workload settings come from `experiments/configs/phys6r.json`; the steps only fix the run length.

| Step | Paper item | Plan (`python -m experiments.orchestrate --plan ...`) | Settings in `phys6r.json` |
|---|---|---|---|
| `fig6` | Fig 6 | `e6`, five modes per workload, `ROUNDS` rounds | `e6` |
| `fig7` | Fig 7 | `e7`, five modes, then full / alpha=0 over a closed-loop load sweep | `e7` |
| `fig8` | Fig 8 | `e8`, 150 instances from cold caches | |
| `fig9` | Fig 9 | `e9`, @NoRely on / off, five groups, on `topology_phys6r_f9b.json` | `e9` |
| `bexp` | Fig 10, 11, 12 | `eB` steady state and bursts, all five systems, `ROUNDS` rounds | `e10` |
| `table4` | Table 4 | `eB` steady state and deployment session, all five systems | `t4` |
| `fig13` | Fig 13 | `e13`, worker failures under W4 load, all five systems | `e13` |

`hexp` is `fig6 fig7 fig8 fig9`. `fig10` and `fig12` run the steady-state and burst phases of `bexp` on their own.

Every run goes through `run_guarded` (`repro/guard.sh`): it waits for a stable master uplink
(`LINK_IF`, default `eno1`) and redoes a run up to three times when it failed, rebuilding the testbed.

## Expected results

`repro/summarize.py` prints every measured value next to the paper's; the expected values of each experiment are
listed in the artifact README (Experiments 1-6).
