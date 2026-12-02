#!/bin/bash
# repro/run_all.sh [STEP ...] -- reproduce the evaluation on the six-device testbed (see repro/README.md).
#
# Run on the master host (orin0), from the repository installed at the same path on every host
# (/opt/hedices).  "all" = sync hexp bexp table4 fig13 summary (the whole evaluation); every figure also runs on its own:
#   sync    push hedices/ experiments/ testbed/ apps/ tools/ to every worker host and check md5
#   fig6    scheduler ablation: W1-W4 x full/alpha0/static/rr/nocache, ROUNDS rounds
#   fig7    dispatch distribution per device class on its own setting (configs "e7"), one round
#   fig8    alignment dynamics under co-deployment (cold start)
#   fig9    @NoRely on/off on its own topology (topology_phys6r_f9b.json), FIG9_TRIALS trials
#   fig10   end-to-end comparison (+ Fig 11 breakdown): 5 systems x W1-W4 in steady state, ROUNDS rounds
#   table4  Table 4, network traffic per instance, on its own setting (configs "t4"): steady state + deployment
#           session, 5 systems x W1-W4 (table3: the same step, its earlier name)
#   fig12   bursts 1-8, p95: 5 systems x W1-W4
#   fig13   recovery after a worker failure on its own setting (configs "e13"): 5 systems, W4
#   summary paper-vs-measured table of everything above (repro/summarize.py)
#   hexp    fig6 fig7 fig8 fig9;  bexp  fig10-12 as one campaign (plan eB), ROUNDS rounds
# fig10 / fig12 are the phases of the bexp campaign run on their own (plan eB --eb-phases); table4 and fig13 run the
# session / failure phases of the same plan on their own settings, once.
# Every workload / figure setting is read from experiments/configs/phys6r.json; nothing is set here
# beyond what each step's command line shows.  Results go to $REPRO_OUT (default results/repro);
# a step whose result files exist is skipped, so an interrupted run resumes where it stopped.
set -u
cd "$(dirname "$0")/.." && export ROOT=$PWD
. repro/guard.sh
PY=$ROOT/.venv/bin/python
O="sudo -E $PY -m experiments.orchestrate"
R=${REPRO_OUT:-results/repro}; mkdir -p "$R/logs"
ROUNDS=${ROUNDS:-2}
FIG9_TRIALS=${FIG9_TRIALS:-5}
# Fig 12: rounds of each burst size (q instances of every workload per round); the P95 of a burst size is taken over
# rounds x q samples
FIG12_ROUNDS=${FIG12_ROUNDS:-4}
WL=${WL:-"W1 W2 W3 W4"}
SYSTEMS=${SYSTEMS:-"hedices ray dask kubeedge knative"}
# long runs and cold starts trip the stalled-sample check (>= 2 samples above 5x the median) without a
# stall; every final measurement was taken with it off
export NO_STALLCHK=${NO_STALLCHK:-1}
# Fig 13's failures per system: FIG13_TRIALS overrides configs e13 "trials" for this run
[ -n "${FIG13_TRIALS:-}" ] && export HEDICES_E13_TRIALS=$FIG13_TRIALS
# scan overrides must not leak into a reproduction
unset HEDICES_E6_CACHE HEDICES_E6_SEGMENT HEDICES_E6_CONC HEDICES_INPUT_IMU HEDICES_INPUT_SEGMENT HEDICES_CACHE_ENTRIES

own() { sudo chown -R "$(id -un)" "$@" 2>/dev/null; }
analyze() { $PY -m experiments.analyze "$1" > "$1/analyze.log" 2>&1 || echo "   analyze $1 failed, see $1/analyze.log"; }
# the testbed reads its topology at start-up: tear the cluster down under the old one before switching
topo() {
  local want=topology_phys6r_$1.json
  if [ "${HEDICES_TOPOLOGY:-}" != "$want" ]; then
    [ -n "${HEDICES_TOPOLOGY:-}" ] && sudo -E $PY testbed/tb.py down-cluster > /dev/null 2>&1
    export HEDICES_TOPOLOGY=$want
    sudo -E $PY testbed/tb.py down-cluster > /dev/null 2>&1
  fi
}
log() { echo "$(date +%H:%M:%S) $*"; }
# retest CHECK CMD...: after CMD, a value outside the span earlier reproductions on this testbed measured
# (repro/ranges.json, repro/rangechk.py CHECK) is set aside (its files kept as *.outlierK, listed by summarize) and
# CMD runs again, which measures just what was set aside; at most RANGE_RETESTS times (0: no check).  A value still
# outside is kept as measured.  Deneb's own latency outside in two or more cells of a run means the testbed itself is
# off (all workloads drift together, as with the boards' clocks unlocked): the run stops; a single cell carries on.
RANGE_RETESTS=${RANGE_RETESTS:-5}  # as Fig 13's retests (configs e13)
retest() {
  local chk=$1 k rc; shift
  [ "$RANGE_RETESTS" -gt 0 ] 2>/dev/null || return 0
  for k in $(seq 1 "$RANGE_RETESTS"); do
    sudo -E $PY repro/rangechk.py $chk --try "$k" --of "$RANGE_RETESTS"; rc=$?
    [ $rc = 1 ] || return 0
    "$@"
  done
  sudo -E $PY repro/rangechk.py $chk --final; rc=$?
  if [ $rc -ge 2 ]; then  # 2: one cell of Deneb's own latency outside, 3: two or more in this check
    echo "$chk" >> "$R/.range_own"; [ $rc = 3 ] && echo "$chk" >> "$R/.range_own"
    if [ "$(wc -l < "$R/.range_own")" -ge 2 ]; then
      echo "   Deneb's own latency stayed outside the span of earlier runs in $(wc -l < "$R/.range_own") cells: stopping"
      echo "   (check the boards: bash testbed/cpufreq.sh lock; then run the step again, finished parts are kept)"
      exit 1
    fi
  fi
}

step_sync() { bash repro/sync.sh; }


step_fig6() {
  # nocache redeploys a stage at every dispatch with no cache anywhere: the master packages the function anew too
  # (--pack-on-dispatch 1, Sec 4.4: a deployment introspects and serializes the function), ships and parses it; the
  # cached modes reuse the master's content-addressed package on a miss (--pack-on-dispatch 0)
  topo nd
  for r in $(seq 1 "$ROUNDS"); do for w in $WL; do
    log "fig6 round $r $w"
    fig6_cell $r $w
    retest "fig6 $R/fig6_r$r $w" fig6_cell $r $w
  done; own "$R/fig6_r$r"; analyze "$R/fig6_r$r"; done
}
fig6_cell() {  # one workload of one round, the modes whose result files are missing
  local r=$1 w=$2
  run_guarded "$R/logs/fig6_r${r}_$w" $O --out "$R/fig6_r$r" --plan e6 --workloads $w \
    --modes full,alpha0,static,rr --warmup 30 --n 200 --cold-cache --nocache-state package --pack-on-dispatch 0
  run_guarded "$R/logs/fig6_r${r}_${w}_nocache" $O --out "$R/fig6_r$r" --plan e6 --workloads $w \
    --modes nocache --warmup 30 --n 200 --cold-cache --nocache-state package --pack-on-dispatch 1
}

step_fig7() {
  # Fig 7 on its own setting (configs "e7": the Fig 6 run where edge caches / load do not force a stage off its tier)
  topo nd; log "fig7"
  fig7_runs
  retest "fig7 $R/fig7" fig7_runs
  own "$R/fig7"; analyze "$R/fig7"
}
fig7_runs() {  # the runs whose result files are missing
  run_guarded "$R/logs/fig7" $O --out "$R/fig7" --plan e7 --workloads W1,W2,W3,W4 \
    --modes full,alpha0,static,rr,nocache --warmup 30 --n 200 --cold-cache --nocache-state package --pack-on-dispatch 0
  # the cost-based modes (full, alpha0) also over a load sweep: on six workers a stage's placement is discrete (all
  # of its dispatches on the AGX or none), so Fig 7 pools their dispatches over closed-loop concurrency FIG7_CONC
  # (each workload at the levels of its configs "e7" "load_sweep", default 2-5)
  for c in ${FIG7_CONC:-2 3 4 5 6}; do
    HEDICES_E7_SWEEP=1 HEDICES_E6_CONC=$c run_guarded "$R/logs/fig7_c$c" $O --out "$R/fig7/c$c" --plan e7 --workloads W1,W2,W3,W4 \
      --modes full,alpha0 --warmup 30 --n 200 --cold-cache --nocache-state package --pack-on-dispatch 0
  done
}

step_fig8() {
  topo nd; log "fig8"
  fig8_run
  retest "fig8 $R/fig8" fig8_run
  own "$R/fig8"; analyze "$R/fig8"
}
fig8_run() {
  run_guarded "$R/logs/fig8" $O --out "$R/fig8" --plan e8 --e8-instances 150 --concurrency 4
}

eb_sys() {  # eb_sys DIR PHASES TAG SECTION SYSTEM: plan eB for one system, the result files that are missing
  run_guarded "$R/logs/${3}_$5" $O --out "$1" --plan eB --systems $5 --eb-phases "$2" --eb-section "$4" \
    --warmup 60 --n ${FIG10_N:-200} --eb-session-n 200 --eb-burst-systems hedices,ray,dask,kubeedge,knative --rounds "$FIG12_ROUNDS" --bursts 1,2,3,4,5,6,7,8 \
    --trials 5 --e13-workload W4
}

# one or more phases of the baseline comparison (plan eB, exactly as in bexp) for all five systems: eb_part DIR PHASES TAG
eb_part() {  # eb_part DIR PHASES TAG [SECTION]: SECTION, the configs section of the load and driver settings (e10)
  local d=$1 ph=$2 tag=$3 sec=${4:-e10} s
  topo nd
  for s in $SYSTEMS; do
    case $s in kubeedge|knative)  # a Kubernetes baseline on a freshly built cluster
      sudo -E $PY testbed/k8s.py down > "$R/logs/${tag}_${s}_down.log" 2>&1
      bash repro/registry_gc.sh || exit 1 ;; esac
    log "$tag $s"
    eb_sys "$d" "$ph" "$tag" "$sec" "$s"
    # Table 4: a steady run set aside by the range check (a baseline slow throughout the round) is measured again
    [ "$tag" = table4 ] && retest "table4 $d $s" eb_sys "$d" "$ph" "$tag" "$sec" "$s"
  done
  own "$d"; analyze "$d"
  sudo -E $PY testbed/k8s.py down > /dev/null 2>&1
}

step_fig12() { eb_part "$R/fig12" burst fig12; }

step_fig13() { eb_part "$R/fig13" failure fig13; }

step_fig10() {
  topo nd
  for r in $(seq 1 "$ROUNDS"); do for s in $SYSTEMS; do
    case $s in kubeedge|knative)  # every round of a Kubernetes baseline on a freshly built cluster
      sudo -E $PY testbed/k8s.py down > "$R/logs/fig10_r${r}_${s}_down.log" 2>&1
      bash repro/registry_gc.sh || exit 1 ;; esac
    for w in $WL; do
      log "fig10 round $r $s $w"
      e10_one $r $s $w
      retest "fig10 $R/fig10_r$r $s $w" fig10_again $r $s $w
    done
  done; own "$R/fig10_r$r"; analyze "$R/fig10_r$r"; done
  sudo -E $PY testbed/k8s.py down > /dev/null 2>&1
}

e10_one() {  # e10_one ROUND SYSTEM W: the steady state of one system and workload, when its result file is missing
  run_guarded "$R/logs/fig10_r${1}_${2}_$3" $O --out "$R/fig10_r$1" --plan e10 --systems $2 --workloads $3 --warmup 60 --n ${FIG10_N:-200}
}

# A retest of a baseline's steady state.  The ratios of a round share Deneb's latency, so the range check may have
# set that aside instead (repro/rangechk.py): then Deneb's is measured first, on a testbed without the Kubernetes
# cluster of the baseline whose turn it is.
deneb_again() {  # deneb_again DIR SYSTEM TAG W...: true when Deneb's steady state of one of the W is missing
  local d=$1 s=$2 tag=$3 w; shift 3
  [ "$s" = hedices ] && return 1
  for w in "$@"; do
    [ -f "$d/e10/hedices_$w.json" ] && continue
    case $s in kubeedge|knative) sudo -E $PY testbed/k8s.py down > "$R/logs/${tag}_${s}_down_again.log" 2>&1 ;; esac
    return 0
  done
  return 1
}
fig10_again() {  # fig10_again ROUND SYSTEM W
  if deneb_again "$R/fig10_r$1" $2 "fig10_r$1" $3; then log "fig10 round $1 hedices $3 (again)"; e10_one $1 hedices $3; fi
  e10_one $1 $2 $3
}
bexp_again() {  # bexp_again ROUND SYSTEM
  if deneb_again "$R/bexp_r$1" $2 "bexp_r$1" $WL; then log "bexp round $1 hedices (again)"; bexp_one $1 hedices; fi
  bexp_one $1 $2
}

# Table 4 on its own setting (configs "t4"), apart from Fig 10-12: the steady state (all traffic per instance) and the
# deployment session (Dask's application data at its stage boundaries), five systems x W1-W4, results in table4/
step_table4() { eb_part "$R/table4" steady,session table4 t4; }
step_table3() { step_table4; }  # the earlier name of this step

step_fig9() {
  topo f9b; log "fig9"
  run_guarded "$R/logs/fig9" $O --out "$R/fig9" --plan e9 --warmup 60 --n 40 --trials "$FIG9_TRIALS"
  retest "fig9 $R/fig9" run_guarded "$R/logs/fig9" $O --out "$R/fig9" --plan e9 --warmup 60 --n 40 --trials "$FIG9_TRIALS"
  own "$R/fig9"; analyze "$R/fig9"
}

# the two campaigns of the evaluation as one step each:
#   hexp  Deneb alone (Fig 6 / 7 / 8 / 9): the main topology for Fig 6, Fig 7 and
#         Fig 8, then Fig 9 on its three-worker topology (on six workers W1 / W2 do not queue: -2 / +2 %)
#   bexp  the comparison with the baselines (Fig 10 / 11 / 12) as plan eB, ROUNDS rounds: per system, the steady
#         state of each workload, then bursts (all five systems); Table 4 (table4) and the failures of Fig 13 (fig13)
#         are their own steps with their own settings
step_hexp() { step_fig6; step_fig7; step_fig8; step_fig9; }

step_bexp() {
  topo nd
  for r in $(seq 1 "$ROUNDS"); do for s in $SYSTEMS; do
    case $s in kubeedge|knative)
      sudo -E $PY testbed/k8s.py down > "$R/logs/bexp_r${r}_${s}_down.log" 2>&1
      bash repro/registry_gc.sh || exit 1 ;; esac
    log "bexp round $r $s"
    bexp_one $r $s
    retest "fig10 $R/bexp_r$r $s" bexp_again $r $s  # a steady state set aside is measured again (the other phases are kept)
  done; own "$R/bexp_r$r"; analyze "$R/bexp_r$r"; done
  sudo -E $PY testbed/k8s.py down > /dev/null 2>&1
}

bexp_one() {  # one system of one round of the campaign, the phases / workloads whose result files are missing
  local r=$1 s=$2
  run_guarded "$R/logs/bexp_r${r}_$s" $O --out "$R/bexp_r$r" --plan eB --systems $s --eb-phases steady,burst \
    --warmup 60 --n ${FIG10_N:-200} \
    --eb-session-n 200 --eb-burst-systems hedices,ray,dask,kubeedge,knative --rounds "$FIG12_ROUNDS" --bursts 1,2,3,4,5,6,7,8 \
    --trials 5 --e13-workload W4
}

step_summary() { $PY repro/summarize.py "$R" | tee "$R/summary.txt"; }

STEPS=("$@"); [ ${#STEPS[@]} -eq 0 ] && STEPS=(all)
[ "${STEPS[0]}" = all ] && STEPS=(sync hexp bexp table4 fig13 summary)
for s in "${STEPS[@]}"; do
  declare -F "step_$s" > /dev/null || { echo "unknown step: $s"; exit 2; }
done

# one run on the testbed at a time: a run started by hand takes the lock the queue (repro/queue.sh) runs its jobs under
if [ -z "${AE_QUEUE_JOB:-}" ] && [ -z "${REPRO_CHILD:-}" ]; then
  mkdir -p "$ROOT/queue" 2>/dev/null; exec 9>>"$ROOT/queue/testbed.lock"
  flock -n 9 || { echo "The testbed is running another job (bash repro/queue.sh status). Queue this run instead:"
                  echo "  ROUNDS=$ROUNDS bash repro/queue.sh submit <name> ${STEPS[*]}"; exit 3; }
fi

# On a terminal the steps run in the background (their output in $R/run.log) and repro/monitor.py redraws a live
# view in place: the step, elapsed / remaining time, CPU / memory / temperature of every host, the latest log lines.
# NO_MONITOR=1 prints the log to the terminal instead.
if [ -t 1 ] && [ -z "${NO_MONITOR:-}" ] && [ -z "${REPRO_CHILD:-}" ]; then
  REPRO_CHILD=1 bash "$ROOT/repro/run_all.sh" "${STEPS[@]}" > "$R/run.log" 2>&1 &
  child=$!
  $PY repro/monitor.py --out "$R" --steps "${STEPS[*]}" --rounds "$ROUNDS" --pid "$child"
  if kill -0 "$child" 2>/dev/null; then
    echo "The run goes on in the background (log: $R/run.log); watch it again with:"
    echo "  $PY repro/monitor.py --out $R --steps \"${STEPS[*]}\" --rounds $ROUNDS --pid $child"
    exit 0
  fi
  wait "$child"; rc=$?
  tail -n 3 "$R/run.log"
  [ -f "$R/summary.txt" ] && echo "summary: $R/summary.txt"
  exit $rc
fi

: > "$R/.progress"
rm -f "$R/.range_own"  # cells of Deneb's own latency kept outside their range in this invocation (retest)
# the boards first: no CPU frequency cap left over, every Jetson in MAXN with its clocks held at the top frequency
# (testbed/cpufreq.sh; a reboot drops jetson_clocks and a stage then runs up to 2.7x slower)
if [ "${STEPS[*]}" != summary ]; then
  bash testbed/cpufreq.sh check || { echo "   the boards are not at their full clocks (above): stopping"; exit 1; }
  echo "   clocks: every Jetson board in MAXN, held at the top frequency"
  bash testbed/cpufreq.sh links || { echo "   a link is not at its rate (above): stopping"; exit 1; }
  echo "   links: nx-0's board on its 100 Mb/s port"
fi
for STEP in "${STEPS[@]}"; do  # not "s": the steps loop over the systems with it
  echo "$(date +%s) start $STEP" >> "$R/.progress"
  "step_$STEP"
  echo "$(date +%s) end $STEP $?" >> "$R/.progress"
done
log "done: ${STEPS[*]} -> $R"
