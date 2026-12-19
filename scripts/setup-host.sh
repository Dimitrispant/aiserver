#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Sets up the two model engines that run directly on the Pi (not in Docker):
#    hailo-ollama  → AI HAT+ 2 models, background service on port 8000
#    Ollama        → models on the Pi's processor, port 11434, reachable from
#                    Docker and from your home network
#
#  Run it as your normal user (NOT with sudo); it asks for your password when
#  it needs it. Safe to run again at any time, e.g. after changing .env:
#    ./scripts/setup-host.sh
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

[[ $EUID -ne 0 ]] || fail "Run this as your normal user, without sudo. It asks for your password when needed."
[[ -f .env ]] || warn "No .env file yet (README step 6). Using the default values."

# ── 1. The Pi and the HAT ────────────────────────────────────────────────────
say "1/4  Checking the Pi and the AI HAT+ 2"

[[ "$(dpkg --print-architecture)" == "arm64" ]] || fail "This needs 64-bit Raspberry Pi OS (arm64)."
model="$(tr -d '\0' </proc/device-tree/model 2>/dev/null || echo unknown)"
if [[ "$model" == *"Raspberry Pi 5"* ]]; then ok "$model"; else warn "Not a Raspberry Pi 5 ($model). Continuing anyway."; fi

if [[ -e /dev/hailo0 ]]; then
  ok "AI HAT driver loaded (/dev/hailo0)"
elif command -v lspci >/dev/null && grep -qi hailo <<<"$(lspci)"; then
  fail "The HAT is on the PCIe bus but its driver isn't loaded. Run: sudo apt install dkms hailo-h10-all, then reboot."
else
  fail "No AI HAT found. Power off, reseat the ribbon cable at both ends, and check: hailortcli fw-control identify"
fi

hailo_ollama="$(command -v hailo-ollama || true)"
[[ -n "$hailo_ollama" ]] || fail "hailo-ollama isn't installed. Install Hailo's GenAI model zoo .deb that matches your HailoRT version (README step 2)."
ok "hailo-ollama found at $hailo_ollama"

runtime_version="$(pkg_version h10-hailort)"
[[ -n "$runtime_version" ]] || runtime_version="$(pkg_version hailort)"
zoo_version="$(pkg_version hailo-gen-ai-model-zoo)"
ok "HailoRT ${runtime_version:-unknown} · GenAI model zoo ${zoo_version:-unknown}"
if [[ -n "$runtime_version" && -n "$zoo_version" && "${runtime_version%%-*}" != "${zoo_version%%-*}" ]]; then
  warn "These two versions differ. They must match or hailo-ollama fails. Reinstall the model zoo .deb for HailoRT ${runtime_version%%-*}."
fi

# ── 2. hailo-ollama as a service ─────────────────────────────────────────────
say "2/4  hailo-ollama as a background service (port 8000)"

if ! systemctl is-active --quiet hailo-ollama 2>/dev/null && pgrep -x hailo-ollama >/dev/null; then
  warn "hailo-ollama is already running in a terminal window. The service needs port 8000."
  if [[ -t 0 ]]; then
    read -rp "    Stop it there with Ctrl+C, then press Enter here... " _
  fi
  ! pgrep -x hailo-ollama >/dev/null || fail "It's still running. Stop it (Ctrl+C in its window), then run this script again."
fi

unit="$(mktemp)"
sed -e "s|@USER@|$USER|g" -e "s|@HOME@|$HOME|g" -e "s|@HAILO_OLLAMA@|$hailo_ollama|g" \
  host/hailo-ollama.service >"$unit"
sudo install -m 644 "$unit" /etc/systemd/system/hailo-ollama.service
rm -f "$unit"
sudo systemctl daemon-reload
sudo systemctl enable hailo-ollama >/dev/null 2>&1
sudo systemctl restart hailo-ollama

if wait_for "$HAT_URL/hailo/v1/list" 60; then
  ok "hailo-ollama answers on port 8000 and starts by itself at boot"
else
  fail "hailo-ollama didn't start. See why with: journalctl -u hailo-ollama -n 50 --no-pager"
fi

# ── 3. Ollama ────────────────────────────────────────────────────────────────
say "3/4  Ollama on the Pi's processor (port 11434)"

if ! command -v ollama >/dev/null; then
  echo "  Installing Ollama (about 1 minute)..."
  curl -fsSL https://ollama.com/install.sh | sh
fi

context="$(env_get OLLAMA_CONTEXT_LENGTH 8192)"
keep_alive="$(env_get OLLAMA_KEEP_ALIVE 30m)"
max_models="$(env_get OLLAMA_MAX_LOADED_MODELS 2)"
[[ "$context" =~ ^[0-9]+$ ]] || fail "OLLAMA_CONTEXT_LENGTH in .env must be a number, e.g. 8192."
[[ "$max_models" =~ ^[0-9]+$ ]] || fail "OLLAMA_MAX_LOADED_MODELS in .env must be a number, e.g. 2."

override="$(mktemp)"
sed -e "s|@CONTEXT@|$context|" -e "s|@KEEP_ALIVE@|$keep_alive|" -e "s|@MAX_MODELS@|$max_models|" \
  host/ollama-override.conf >"$override"
sudo install -d /etc/systemd/system/ollama.service.d
sudo install -m 644 "$override" /etc/systemd/system/ollama.service.d/override.conf
rm -f "$override"
sudo systemctl daemon-reload
sudo systemctl enable ollama >/dev/null 2>&1
sudo systemctl restart ollama

if wait_for "$OLLAMA_URL/api/version" 60; then
  version="$(curl -fsS -m 5 "$OLLAMA_URL/api/version" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)"
  ok "Ollama ${version:-} answers on port 11434 (context $context tokens, keeps models for $keep_alive)"
else
  fail "Ollama didn't start. See why with: journalctl -u ollama -n 50 --no-pager"
fi

# ── 4. Can Docker containers reach both engines? ─────────────────────────────
say "4/4  Checking that Docker apps (n8n) can reach both engines"

if ! command -v docker >/dev/null; then
  warn "Docker isn't installed yet (README step 4). Run this script again afterwards."
elif ! docker info >/dev/null 2>&1; then
  warn "You can't use Docker without sudo yet. Log out and back in (README step 4), then run this again."
else
  for target in "8000/hailo/v1/list AI-HAT" "11434/api/version Ollama"; do
    path="${target%% *}"; name="${target##* }"
    if docker run --rm --add-host=host.docker.internal:host-gateway busybox:latest \
         wget -q -O /dev/null -T 5 "http://host.docker.internal:$path" >/dev/null 2>&1; then
      ok "$name reachable from containers at http://host.docker.internal:${path%%/*}"
    else
      warn "$name is NOT reachable from containers. See README → If something doesn't work."
    fi
  done
fi

say "Done. Next: download the models with  ./scripts/pull-models.sh hat  and  ./scripts/pull-models.sh cpu"
