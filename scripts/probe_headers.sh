#!/usr/bin/env bash
# Extract the key QNX 8.0 structures and DCMD definitions used by this project to /tmp/header_probe_raw.txt
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
load_sdp || exit 1
INC="$QNX_TARGET/usr/include"
# The output quotes QNX SDP headers (BlackBerry proprietary): it goes to /tmp only and must not be committed
OUT="${OUT:-/tmp/header_probe_raw.txt}"
: > "$OUT"

sec() { echo -e "\n##### $1" >> "$OUT"; }

# Print a block starting at "typedef struct _xxx {" or "struct _xxx {" up to the closing "} name;"
extract_struct() { # $1=file $2=structure name pattern
  awk -v key="$2" '
    $0 ~ "struct[[:space:]]+" key "[[:space:]]*\\{" {p=1; depth=0}
    p { print; n=gsub(/\{/,"{"); m=gsub(/\}/,"}"); depth+=n-m; if (depth<=0 && NR>1 && /\}/) {p=0; print "----"} }
  ' "$1" >> "$OUT"
}

sec "DCMD_PROC_* list (sys/procfs.h)"
grep -n -E '#define[[:space:]]+DCMD_PROC_' "$INC/sys/procfs.h" >> "$OUT"

sec "procfs_info definition (debug_process_t)"
grep -n -E 'procfs_info|debug_process_t|_debug_process_info' "$INC/sys/procfs.h" "$INC/sys/debug.h" | head -20 >> "$OUT"
extract_struct "$INC/sys/debug.h" "_debug_process_info[0-9]*"

sec "procfs_status (debug_thread_t)"
grep -n -E 'procfs_status|debug_thread_t|_debug_thread_info' "$INC/sys/procfs.h" "$INC/sys/debug.h" | head -20 >> "$OUT"
extract_struct "$INC/sys/debug.h" "_debug_thread_info[0-9]*"

sec "procfs_channel / channel info"
grep -n -E 'procfs_channel|_debug_channel|CHANNELS' "$INC/sys/procfs.h" "$INC/sys/debug.h" | head -20 >> "$OUT"
extract_struct "$INC/sys/debug.h" "_debug_channel[a-z_]*"

sec "RUNMASK / RMSK"
grep -rn -E 'RUNMASK|RMSK_SIZE|_procfs_threadctl|procfs_threadctl' "$INC/sys/procfs.h" "$INC/sys/neutrino.h" "$INC/sys/debug.h" | head -30 >> "$OUT"

sec "procfs_debuginfo / mapinfo"
grep -n -E 'procfs_debuginfo|procfs_mapinfo|_procfs_debug_info|_procfs_map_info' "$INC/sys/procfs.h" | head -10 >> "$OUT"
extract_struct "$INC/sys/procfs.h" "_procfs_debug_info"
extract_struct "$INC/sys/procfs.h" "_procfs_map_info"

sec "STATE_* (sys/states.h)"
grep -n -E '#define[[:space:]]+STATE_|STATE_[A-Z]+[[:space:]]*,' "$INC/sys/states.h" | head -40 >> "$OUT"

sec "syspage cpuinfo / qtime"
grep -n -E 'struct cpuinfo_entry|struct qtime_entry' "$INC/sys/syspage.h" >> "$OUT"
extract_struct "$INC/sys/syspage.h" "cpuinfo_entry"

sec "SCHED_* (sched.h)"
grep -n -E '#define[[:space:]]+SCHED_(FIFO|RR|OTHER|SPORADIC|NOCHANGE|ADJTOHEAD)' "$INC/sched.h" "$INC/sys/sched.h" 2>/dev/null >> "$OUT"

sec "pthread_timedjoin / getloadavg"
grep -rn -E 'pthread_timedjoin|getloadavg' "$INC/pthread.h" "$INC/stdlib.h" 2>/dev/null | head >> "$OUT"

wc -l "$OUT"
