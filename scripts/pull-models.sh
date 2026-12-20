#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Downloads the models listed in models/hat-models.txt and models/cpu-models.txt
#
#    ./scripts/pull-models.sh hat              AI HAT+ 2: the recommended models
#    ./scripts/pull-models.sh hat full         AI HAT+ 2: also the bigger one
#    ./scripts/pull-models.sh hat --list       show what your hailo-ollama offers
#    ./scripts/pull-models.sh hat --all        every model your hailo-ollama offers
#    ./scripts/pull-models.sh cpu [minimal|recommended|full]   Ollama (default: recommended)
#    ./scripts/pull-models.sh all              hat + cpu recommended
#
#  Safe to run again: models you already have aren't downloaded twice.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

usage() { sed -n '3,12p' "$0" | sed -E 's/^# {0,2}//'; exit 1; }

failed=()

# Prints hailo-ollama's streamed download messages as a short progress line.
# Exit code: 0 = hailo-ollama said "success", 1 = it reported an error,
#            2 = the messages stopped before either (connection lost?).
read -r -d '' PROGRESS_PY <<'PY' || true
import json, sys
last = ""
ok = False
for raw in sys.stdin:
    raw = raw.strip()
    if not raw:
        continue
    try:
        msg = json.loads(raw)
    except ValueError:
        print("    " + raw[:200])
        continue
    if not isinstance(msg, dict):
        continue
    if msg.get("error"):
        if last == "bar":
            print()
        print("    error: " + str(msg["error"]))
        sys.exit(1)
    status = str(msg.get("status", ""))
    if status.lower() == "success":
        ok = True
    total, done = msg.get("total"), msg.get("completed")
    if isinstance(total, (int, float)) and total and isinstance(done, (int, float)):
        print("\r    %-40s %3d%%" % (status[:40], 100 * done / total), end="", flush=True)
        last = "bar"
    elif status and status != last:
        if last == "bar":
            print()
        print("    " + status)
        last = status
if last == "bar":
    print()
sys.exit(0 if ok else 2)
PY

# ── AI HAT+ 2 (hailo-ollama) ────────────────────────────────────────────────
hat_available() {
  local list
  list="$(curl -fsS -m 15 "$HAT_URL/hailo/v1/list")" ||
    fail "hailo-ollama isn't answering on port 8000. Start it: sudo systemctl start hailo-ollama"
  # Model names look like name:tag (qwen2:1.5b). Pick them out of the answer.
  printf '%s' "$list" | grep -oE '[A-Za-z0-9._-]+:[A-Za-z0-9._-]+' | sort -u
}

# True if the model is already downloaded (hailo-ollama's /api/tags lists those).
hat_installed() {
  local tags
  tags="$(curl -fsS -m 15 "$HAT_URL/api/tags" 2>/dev/null)" || return 1
  grep -qxF "$1" <<<"$(grep -oE '[A-Za-z0-9._-]+:[A-Za-z0-9._-]+' <<<"$tags")"
}

hat_pull() {
  local st=0
  printf '  ↓ %s\n' "$1"
  # hailo-ollama closes the connection right after "success" without ending its
  # reply properly, so curl reports "error 18" even when the download worked.
  # hailo-ollama's own messages decide, not curl's exit code.
  curl -sS -N -m 7200 "$HAT_URL/api/pull" \
    -H 'Content-Type: application/json' \
    -d "{\"model\": \"$1\", \"stream\": true}" 2>/dev/null |
    python3 -c "$PROGRESS_PY" || st=${PIPESTATUS[1]}
  case "$st" in
    0) return 0 ;;                  # hailo-ollama said "success"
    1) return 1 ;;                  # hailo-ollama reported an error
    *) hat_installed "$1" ;;        # messages broke off: is the model there anyway?
  esac
}

pull_hat() {
  local mode="${1:-recommended}" available levels lvl role candidates pick c m
  local -a chosen=()
  available="$(hat_available)"
  [[ -n "$available" ]] || fail "hailo-ollama answered but listed no models."

  case "$mode" in
    --list)
      say "Models your hailo-ollama offers"
      while read -r m; do printf '  %s\n' "$m"; done <<<"$available"
      return 0 ;;
    --all)
      mapfile -t chosen <<<"$available" ;;
    recommended|full)
      levels="recommended"; [[ "$mode" == full ]] && levels="recommended full"
      say "Choosing AI HAT models ($mode)"
      while read -r lvl role candidates; do
        [[ " $levels " == *" $lvl "* ]] || continue
        pick=""
        for c in $candidates; do
          if grep -qxF "$c" <<<"$available"; then pick="$c"; break; fi
        done
        if [[ -n "$pick" ]]; then
          printf '  %-10s → %s\n' "$role" "$pick"
          [[ " ${chosen[*]-} " == *" $pick "* ]] || chosen+=("$pick")
        else
          warn "$role: your hailo-ollama offers none of: $candidates"
        fi
      done < <(grep -vE '^[[:space:]]*(#|$)' models/hat-models.txt)
      ;;
    *) usage ;;
  esac

  local -a todo=()
  for m in "${chosen[@]}"; do
    if hat_installed "$m"; then ok "$m is already downloaded"; else todo+=("$m"); fi
  done
  ((${#todo[@]})) || return 0
  say "Downloading ${#todo[@]} AI HAT model(s). Each is a few GB, so this takes a while."
  for m in "${todo[@]}"; do
    hat_pull "$m" || { warn "$m failed"; failed+=("hat:$m"); }
  done
}

# ── Ollama (Pi's processor) ─────────────────────────────────────────────────
pull_cpu() {
  local level="${1:-recommended}" levels installed need=0 free_gb lvl model gb m
  local -a todo=()
  case "$level" in
    minimal)     levels="minimal" ;;
    recommended) levels="minimal recommended" ;;
    full)        levels="minimal recommended full" ;;
    *)           fail "Unknown level '$level'. Use minimal, recommended or full." ;;
  esac
  command -v ollama >/dev/null || fail "Ollama isn't installed. Run ./scripts/setup-host.sh first."
  wait_for "$OLLAMA_URL/api/version" 10 || fail "Ollama isn't answering on port 11434. Start it: sudo systemctl start ollama"

  say "Choosing Ollama models ($level)"
  installed="$(ollama list 2>/dev/null | awk 'NR > 1 { print $1 }')"
  while read -r lvl model gb _; do
    [[ " $levels " == *" $lvl "* ]] || continue
    [[ "$model" == *:* ]] || model="$model:latest"
    if grep -qxF "$model" <<<"$installed"; then
      ok "$model (already downloaded)"
    else
      todo+=("$model")
      need="$(awk -v a="$need" -v b="${gb:-0}" 'BEGIN { printf "%.1f", a + b }')"
      printf '  + %-24s %s GB\n' "$model" "${gb:-?}"
    fi
  done < <(grep -vE '^[[:space:]]*(#|$)' models/cpu-models.txt)

  if ((${#todo[@]} == 0)); then ok "Nothing new to download."; return 0; fi

  free_gb="$(df -BG --output=avail / | tail -n 1 | tr -dc '0-9')"
  if awk -v need="$need" -v free="$free_gb" 'BEGIN { exit !(need + 3 > free) }'; then
    fail "These need about $need GB but only $free_gb GB is free. Free up space or choose a smaller level (minimal)."
  fi
  say "Downloading ${#todo[@]} model(s), about $need GB ($free_gb GB free)"
  for m in "${todo[@]}"; do
    ollama pull "$m" || { warn "$m failed"; failed+=("cpu:$m"); }
  done
  say "Ollama models on this Pi"
  ollama list
}

case "${1:-}" in
  hat) pull_hat "${2:-recommended}" ;;
  cpu) pull_cpu "${2:-recommended}" ;;
  all) pull_hat recommended; pull_cpu recommended ;;
  *)   usage ;;
esac

if ((${#failed[@]})); then
  say "Some downloads failed: ${failed[*]}"
  echo "  Run the same command again to retry. Names that don't exist anymore can be changed in models/*.txt."
  exit 1
fi
[[ "${2:-}" == "--list" ]] || say "Done."
