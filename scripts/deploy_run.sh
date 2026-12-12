#!/usr/bin/env bash
# Deploy dist/btop to the QNX VM and smoke-test it (--version, then N seconds in a real tty without crashing)
# Usage: deploy_run.sh [seconds, default 5] [evidence file prefix, default baseline] [extra btop options...]
# QNX's stty cannot set the window size, so script(1) creates a COLSxROWS pty on the host
# and ssh passes that size to the pty on the QNX side.
set -uo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
SECS="${1:-5}"; TAG="${2:-baseline}"; shift 2 2>/dev/null || true
EXTRA="$*"
EVID="${EVID_DIR:-$REPO_ROOT/docs/evidence}"
COLS="${COLS:-160}"; ROWS="${ROWS:-45}"
BIN="${BTOP_BIN:-$REPO_ROOT/dist/btop}"
mkdir -p "$EVID"

[ -f "$BIN" ] || { echo "[ERROR] $BIN not found, run build_qnx.sh first" >&2; exit 1; }
qnx_scp "$BIN" root@127.0.0.1:/data/btop || { echo "[ERROR] scp failed" >&2; exit 1; }
echo "[INFO] deployed to /data/btop"

# No third-party trademarks in screenshots and videos: btop's custom_cpu_name shows a neutral CPU name
# (CPU_NAME= empty shows the real model)
CPU_NAME="${CPU_NAME-QEMU x86_64}"
if [ -n "$CPU_NAME" ]; then
  qnx_ssh "mkdir -p \$HOME/.config/btop && echo 'custom_cpu_name = \"$CPU_NAME\"' > \$HOME/.config/btop/btop.conf" \
    || { echo "[ERROR] cannot write btop.conf on the target" >&2; exit 1; }
else
  qnx_ssh "rm -f \$HOME/.config/btop/btop.conf"
fi

echo "== --version =="
qnx_ssh "chmod +x /data/btop; /data/btop --version" 2>&1 | tee "$EVID/${TAG}_version.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] || { echo "[ERROR] --version failed" >&2; exit 1; }

echo "== running ${SECS}s in a ${COLS}x${ROWS} tty =="
# btop owns the tty in the foreground; a background timer checks it is alive, then sends SIGTERM
REMOTE="rm -f /tmp/btop_alive; export TERM=xterm-256color; \
( sleep $SECS; if pidin -f aN | grep -q ' btop'; then echo ALIVE > /tmp/btop_alive; fi; slay -f -s TERM btop >/dev/null 2>&1 ) & \
/data/btop --force-utf $EXTRA; echo; echo BTOP_EXIT=\$?; cat /tmp/btop_alive 2>/dev/null"
cmdfile="$(mktemp)"; trap 'rm -f "$cmdfile"' EXIT
printf '%s' "$REMOTE" > "$cmdfile"
ssh_cmd="ssh ${QNX_SSH_OPTS[*]} -tt -p $QNX_SSH_PORT root@127.0.0.1"

# Key injection: KEYS_FILE is a scenario file with lines "delay_seconds keys"; keys may use printf escapes (\r Enter, \e[B Down); # starts a comment
feed_keys() {
  local d k
  if [ -n "${KEYS_FILE:-}" ]; then
    [ -f "$KEYS_FILE" ] || { echo "[ERROR] scenario file not found: $KEYS_FILE" >&2; return 1; }
    while read -r d k; do
      [ -z "$d" ] || [[ "$d" == \#* ]] && continue
      sleep "$d"
      if [[ "$k" == *\\* ]]; then
        # shellcheck disable=SC2059
        printf "$k"                      # special keys with escapes (Enter, arrows) are sent as one sequence
      else
        local i                          # plain text is sent one character at a time, otherwise btop reads it as one key
        for ((i = 0; i < ${#k}; i++)); do printf '%s' "${k:i:1}"; sleep 0.05; done
      fi
    done < <(sed 's/\r$//' "$KEYS_FILE")
  fi
  sleep $((SECS + 3))   # keep stdin open until the remote timer has stopped btop
}
feed_keys | script -q -e -c "stty rows $ROWS cols $COLS; $ssh_cmd \"\$(cat $cmdfile)\"" /dev/null \
  > "$EVID/${TAG}_tty_raw.txt" 2>&1
grep -a -o -E 'BTOP_EXIT=[0-9]+|ALIVE|Terminal size too small' "$EVID/${TAG}_tty_raw.txt" | tee "$EVID/${TAG}_smoke.txt"
echo "[INFO] raw terminal output $(wc -c < "$EVID/${TAG}_tty_raw.txt") bytes -> ${TAG}_tty_raw.txt"

if command -v python3 >/dev/null && python3 -c 'import pyte' 2>/dev/null; then
  python3 "$REPO_ROOT/scripts/render_tty.py" "$EVID/${TAG}_tty_raw.txt" "$EVID/${TAG}_screen.txt" "$COLS" "$ROWS"
fi

if grep -q ALIVE "$EVID/${TAG}_smoke.txt" && ! grep -q 'too small' "$EVID/${TAG}_smoke.txt"; then
  echo "[OK] smoke test passed: btop ran ${SECS}s in a ${COLS}x${ROWS} tty without crashing"
else
  echo "[FAIL] smoke test failed"; exit 1
fi
