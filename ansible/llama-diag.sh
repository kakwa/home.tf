#!/usr/bin/env bash
# llama-diag.sh — read-only diagnostic probe for the llama-server on ai.local.
#
# Safe to run at any time: it only reads state (HTTP GETs, journal, sysfs,
# ps) and sends at most a couple of tiny completion requests (canaries).
# It never restarts or reconfigures anything.
#
# Usage (on ai.local):
#   bash llama-diag.sh
#
# Knobs (env vars):
#   BASE=http://127.0.0.1:8080   server endpoint (loopback = no nginx auth)
#   CANARIES=2                   number of canary prompts to run (0 = skip)
#   SINCE="1 hour ago"           journal window
#   JOURNAL_LINES=120            max journal lines per section
#   LLAMA_API_KEY=...            only needed if llama.cpp itself has an API key
#
# Output is plain text; capture with e.g.:
#   bash llama-diag.sh 2>&1 | tee /tmp/llama-diag-$(date +%F-%H%M).log

set -u

BASE="${BASE:-http://127.0.0.1:8080}"
CANARIES="${CANARIES:-2}"
SINCE="${SINCE:-1 hour ago}"
JOURNAL_LINES="${JOURNAL_LINES:-120}"

AUTH=()
if [ -n "${LLAMA_API_KEY:-}" ]; then
  AUTH=(-H "Authorization: Bearer ${LLAMA_API_KEY}")
fi

hr()  { printf '\n===== %s =====\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

# journalctl without sudo first; fall back to passwordless sudo.
journal() {
  if journalctl "$@" --no-pager >/dev/null 2>&1; then
    journalctl "$@" --no-pager
  elif sudo -n journalctl "$@" --no-pager >/dev/null 2>&1; then
    sudo -n journalctl "$@" --no-pager
  else
    echo "(no journal access — run with sudo or as a user in the systemd-journal group)" >&2
    return 1
  fi
}

hr "HOST"
date -u '+%F %T UTC'
hostname
uname -sr
uptime

hr "SERVICE STATE"
if have systemctl; then
  systemctl show llama-server \
    -p LoadState -p ActiveState -p SubState -p MainPID \
    -p ExecMainStartTimestamp -p NRestarts -p MemoryPeak 2>/dev/null
else
  echo "systemctl not found?"
fi

hr "DEPLOYED ENV (/etc/default/llama-server)"
if [ -r /etc/default/llama-server ]; then
  cat /etc/default/llama-server
else
  echo "(not readable — try: sudo cat /etc/default/llama-server)"
fi

hr "SERVER /health"
curl -s -m 5 "${AUTH[@]}" "${BASE}/health" || echo "(no response from ${BASE}/health)"

hr "SERVER /props (live config)"
if have python3; then
  curl -s -m 5 "${AUTH[@]}" "${BASE}/props" \
    | python3 -m json.tool 2>/dev/null \
    || echo "(could not fetch/parse /props)"
else
  curl -s -m 5 "${AUTH[@]}" "${BASE}/props" || echo "(no python3 to pretty-print)"
fi

hr "SERVER /metrics (llama:* lines, trimmed)"
curl -s -m 5 "${AUTH[@]}" "${BASE}/metrics" \
  | grep -E '^llama:' \
  | grep -vE '_created|_bucket' \
  | head -60 \
  || echo "(no /metrics — is LLAMA_ARG_ENDPOINT_METRICS=1?)"

# ---------------------------------------------------------------------------
# Canary completions: deterministic prompts at temp 0. Used to compare output
# quality across configs and to flag degenerate text (runs of one character,
# e.g. the "/////" garbage seen with the ngl=99/n_cpu_moe=8 placement).
# ---------------------------------------------------------------------------
if [ "${CANARIES}" -gt 0 ] && have curl && have python3; then
  hr "CANARY COMPLETIONS (x${CANARIES})"
  canary() {
    local label="$1" prompt="$2" maxtok="$3"
    local i body
    for i in $(seq 1 "${CANARIES}"); do
      body=$(printf '%s' \
        "{\"messages\":[{\"role\":\"user\",\"content\":$(printf '%s' "$prompt" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')}],\"max_tokens\":${maxtok},\"temperature\":0}" \
        | curl -s -m 180 "${AUTH[@]}" -H 'Content-Type: application/json' \
            -d @- "${BASE}/v1/chat/completions")
      printf '%s\n' "$body" | python3 -c '
import json, sys, collections, re
label = sys.argv[1]
try:
    d = json.load(sys.stdin)
except Exception as e:
    print(f"[{label}] PARSE FAIL: {e}"); sys.exit(0)
if "error" in d:
    print(f"[{label}] API ERROR: {d[\"error\"]}"); sys.exit(0)
ch = d["choices"][0]["message"]
content = ch.get("content") or ""
reasoning = ch.get("reasoning_content") or ""
t = d.get("timings", {})
tps = t.get("predicted_per_second")
acc = f"{t.get(\"draft_n_accepted\", \"?\")}/{t.get(\"draft_n\", \"?\")}" if t.get("draft_n") else "n/a"
# Degeneracy heuristics: long run of one char, or >40% of chars are "/"
runs = max((len(g) for g in re.findall(r"(.)\1{3,}", content)), default=0)
slash_frac = (content.count("/") / len(content)) if content else 0.0
flag = "DEGENERATE?" if (runs >= 8 or slash_frac > 0.4) else "ok"
print(f"[{label}] run={flag} maxchar_run={runs} slash_frac={slash_frac:.2f} "
      f"tok/s={tps if tps is not None else \"?\"} mtp_accept={acc}")
print(f"  content  : {content[:300]!r}")
if reasoning:
    print(f"  reasoning: {reasoning[:200]!r}{'...' if len(reasoning) > 200 else \"\"}")
' "$label"
    done
  }
  canary "canary-1-exact" "Reply with exactly: CANARY-OK" 64
  canary "canary-2-primes" "List the first five prime numbers separated by commas. Reply with only the numbers." 32
fi

hr "GPU MEMORY (rocm-smi)"
if have rocm-smi; then
  rocm-smi --showmeminfo vram --showuse 2>/dev/null | grep -vE '^$|^=' | head -12 \
    || rocm-smi --showmeminfo vram 2>/dev/null | head -8
else
  echo "rocm-smi not found"
fi

hr "SYSTEM MEMORY / PRESSURE"
free -h 2>/dev/null | head -3
for p in memory cpu io; do
  [ -r "/proc/pressure/$p" ] && { echo "-- /proc/pressure/$p"; cat "/proc/pressure/$p"; }
done

hr "TOP RSS PROCESSES"
ps -eo pid,user,comm,rss --sort=-rss 2>/dev/null | head -7

hr "JOURNAL: warnings/errors (${SINCE} ..)"
if journal -u llama-server --since "${SINCE}" 2>/dev/null | \
   grep -E ' (W|E) ' | grep -viE 'print_timing|graph realloc|no API key|reasoning|image-min|Qwen-VL|verbosity' | \
   tail -n "${JOURNAL_LINES}"; then
  :
else
  echo "(none found)"
fi

hr "JOURNAL: placement/offload/debug lines (${SINCE} ..)"
if journal -u llama-server --since "${SINCE}" 2>/dev/null | \
   grep -iE 'fused top-k|override|n_cpu_moe|cpu_moe|moe|offload|tensor|alloc|oom|out of memory|nan|degrad|fallback|fall back|split|graph.reserve|compute buffer' | \
   grep -vE 'print_timing|graph reallocs' | \
   tail -n "${JOURNAL_LINES}"; then
  :
else
  echo "(none found)"
fi

hr "JOURNAL: fused-top-k warning count (${SINCE} ..)"
if journal -u llama-server --since "${SINCE}" 2>/dev/null | grep -c 'fused top-k mask'; then :; fi

hr "DONE"
echo "Re-run after any config change to compare. Knobs: CANARIES=0 SINCE='30 min ago' JOURNAL_LINES=200"
