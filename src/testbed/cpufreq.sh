#!/bin/bash
# testbed/cpufreq.sh set <class> <kHz> | restore <class> | check | lock | links
# Cap (or restore) the CPU frequency of one device class's hosts: a per-figure compute setting (configs
# "cpu_max_khz", applied by experiments/orchestrate.py around a workload's runs). agx: the AGX host; pi5: the Raspberry Pi; nx: the three NX
# boards that host nothing else (the master's own board, nx-3's host, is left alone). Writes scaling_max_freq on
# every CPU of the host; restore puts back cpuinfo_max_freq.
# Safeguard: every cap is recorded in $MARK and removed on restore; "check" (run by orchestrate at start-up) restores
# every class that is marked or whose hosts run below their top frequency, so no later experiment inherits a cap.
# lock: the five Jetson boards run in MAXN with their clocks held at the top frequency (jetson_clocks); a reboot
# drops jetson_clocks and leaves the CPUs scaling down from it (a stage then runs up to 2.7x slower).  "lock" checks
# every board and applies jetson_clocks where it is missing; "check" does the same after restoring caps.  Exits 1
# when a board is not in MAXN (changing the power mode needs a reboot).
set -u
op=$1; cls=${2:-}; khz=${3:-}
MARK=${HEDICES_CPUFREQ_MARK:-/opt/hedices/results/.cpufreq_capped}
hosts_of() {
  case $1 in
    agx) echo "lixiang@192.168.3.5" ;;
    nx)  echo "orin@192.168.3.6 orin@192.168.3.7 orin@192.168.3.9" ;;
    pi5) echo "leexiangdanaer@192.168.3.116" ;;
    *) echo "cpufreq: unknown class $1" >&2; return 2 ;;
  esac
}
as=${SUDO_USER:-$(id -un)}
KEY=$(eval echo "~$as")/.ssh/id_hedices  # the testbed key (repro/sync.sh, qsync.sh): authorized on every worker host
rsh() {  # rsh <user@host> <command>: as the testbed account when run under sudo
  local k=(); [ -f "$KEY" ] && k=(-i "$KEY")
  if [ "$(id -u)" = 0 ] && [ "$as" != root ]; then
    sudo -u "$as" ssh -n "${k[@]}" -o ConnectTimeout=8 -o BatchMode=yes "$1" "$2"
  else
    ssh -n "${k[@]}" -o ConnectTimeout=8 -o BatchMode=yes "$1" "$2"
  fi
}
SET='for f in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_max_freq; do echo KHZ | sudo -n tee $f > /dev/null; done'
RESTORE='for d in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do cat $d/cpuinfo_max_freq | sudo -n tee $d/scaling_max_freq > /dev/null; done'
CAPPED='for d in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do [ "$(cat $d/scaling_max_freq)" -lt "$(cat $d/cpuinfo_max_freq)" ] && echo capped && break; done'
restore() {
  for h in $(hosts_of "$1"); do rsh "$h" "$RESTORE"; echo "cpufreq restore $1 $h: $(rsh "$h" 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq')"; done
  [ -f "$MARK" ] && { grep -vx "$1" "$MARK" > "$MARK.tmp" || true; mv -f "$MARK.tmp" "$MARK"; [ -s "$MARK" ] || rm -f "$MARK"; }
  return 0
}
# the Jetson boards: the master's own (orin0, nx-3's host) and the four worker boards; the Pi has no jetson_clocks
JETSONS="local lixiang@192.168.3.5 orin@192.168.3.6 orin@192.168.3.7 orin@192.168.3.9"
# "maxn" missing: another power mode; "unlocked": a CPU may run below the top of its (possibly capped) range
LOCKED='nvpmodel -q 2>/dev/null | grep -q MAXN || echo maxn; for d in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do [ "$(cat $d/scaling_min_freq)" -lt "$(cat $d/scaling_max_freq)" ] && echo unlocked && break; done'
jrun() { if [ "$1" = local ]; then bash -c "$2"; else rsh "$1" "$2"; fi; }
lock() {
  local h s bad=0
  for h in $JETSONS; do
    s=$(jrun "$h" "$LOCKED" 2>/dev/null)
    case $s in *maxn*) echo "clocks: ${h#*@} is not in the MAXN power mode"; bad=1; continue ;; esac
    if [ -n "$s" ]; then
      jrun "$h" "sudo -n jetson_clocks" > /dev/null 2>&1
      s=$(jrun "$h" "$LOCKED" 2>/dev/null)
      if [ -n "$s" ]; then echo "clocks: ${h#*@} could not be held at the top frequency"; bad=1
      else echo "clocks: ${h#*@} was scaling down, held at the top frequency again (jetson_clocks)"; fi
    fi
  done
  return $bad
}
# the testbed's one slow link: nx-0's board (nx6) sits on a 100 Mb/s port (README, topology). Its kernel cannot shape
# (no htb), so the port itself is held at 100 Mb/s full duplex (auto-negotiation on, only that mode advertised,
# kept by NetworkManager) -- a re-cabled port that came up at 1 Gb/s changes where W3 places its stages
LINKS="orin@192.168.3.6:eno1:100"
links() {
  local spec h dev want got bad=0
  for spec in $LINKS; do
    IFS=: read -r h dev want <<< "$spec"
    got=$(rsh "$h" "cat /sys/class/net/$dev/speed" 2>/dev/null)
    [ "$got" = "$want" ] && continue
    rsh "$h" "c=\$(nmcli -t -f NAME,DEVICE con show --active | sed -n 's/:$dev\$//p' | head -1); [ -n \"\$c\" ] &&
      sudo -n nmcli con mod \"\$c\" 802-3-ethernet.auto-negotiate yes 802-3-ethernet.speed $want 802-3-ethernet.duplex full &&
      sudo -n nmcli con up \"\$c\"" > /dev/null 2>&1
    for _ in $(seq 1 30); do got=$(rsh "$h" "cat /sys/class/net/$dev/speed" 2>/dev/null); [ "$got" = "$want" ] && break; sleep 2; done
    if [ "$got" = "$want" ]; then echo "links: ${h#*@} $dev was not at $want Mb/s, set again"; else echo "links: ${h#*@} $dev at ${got:-?} Mb/s, not $want"; bad=1; fi
  done
  return $bad
}
case $op in
  set)
    for h in $(hosts_of "$cls"); do rsh "$h" "${SET//KHZ/$khz}"; echo "cpufreq set $cls $h: $(rsh "$h" 'cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq')"; done
    grep -qx "$cls" "$MARK" 2>/dev/null || echo "$cls" >> "$MARK" ;;
  restore) restore "$cls" ;;
  check)
    for c in agx nx pi5; do
      need=0; grep -qx "$c" "$MARK" 2>/dev/null && need=1
      for h in $(hosts_of "$c"); do [ -n "$(rsh "$h" "$CAPPED" 2>/dev/null)" ] && need=1; done
      [ $need = 1 ] && { echo "cpufreq check: $c was left capped, restoring"; restore "$c"; }
    done
    lock ;;
  lock) lock ;;
  links) links ;;
  *) echo "usage: cpufreq.sh set <agx|nx|pi5> <kHz> | restore <agx|nx|pi5> | check | lock | links"; exit 2 ;;
esac
