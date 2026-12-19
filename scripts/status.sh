#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  One look at everything: the Pi, the AI HAT, both model engines, the apps.
#    ./scripts/status.sh
# ─────────────────────────────────────────────────────────────────────────────
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

ip="$(env_get PI5_IP "$(hostname -I 2>/dev/null | awk '{ print $1 }')")"

say "The Pi"
temp="$(vcgencmd measure_temp 2>/dev/null | cut -d= -f2)"
throttled="$(vcgencmd get_throttled 2>/dev/null | cut -d= -f2)"
echo "  Temperature: ${temp:-unknown}   (the Pi slows itself down above about 85'C)"
if [[ "$throttled" == "0x0" ]]; then
  ok "No overheating or power problems since boot"
elif [[ -n "$throttled" ]]; then
  warn "Throttled flags: $throttled (anything but 0x0 means heat or power trouble: check the fan and the 27 W supply)"
fi
free -h | awk 'NR == 2 { printf "  Memory: %s used of %s (%s available)\n", $3, $2, $7 }'
df -h / | awk 'NR == 2 { printf "  Disk:   %s used of %s (%s free)\n", $3, $2, $4 }'

say "AI HAT+ 2 (hailo-ollama, port 8000)"
if [[ -e /dev/hailo0 ]]; then ok "HAT driver loaded"; else warn "/dev/hailo0 missing: the HAT isn't detected"; fi
if systemctl is-active --quiet hailo-ollama 2>/dev/null; then ok "hailo-ollama service running"; else warn "hailo-ollama service not running (sudo systemctl start hailo-ollama)"; fi
if hat_list="$(curl -fsS -m 10 "$HAT_URL/hailo/v1/list" 2>/dev/null)"; then
  count="$(grep -oE '[A-Za-z0-9._-]+:[A-Za-z0-9._-]+' <<<"$hat_list" | sort -u | wc -l)"
  ok "answering · $count model name(s) offered (./scripts/pull-models.sh hat --list)"
else
  warn "not answering on port 8000"
fi

say "Ollama (Pi's processor, port 11434)"
if systemctl is-active --quiet ollama 2>/dev/null; then ok "ollama service running"; else warn "ollama service not running (sudo systemctl start ollama)"; fi
if version="$(curl -fsS -m 5 "$OLLAMA_URL/api/version" 2>/dev/null)"; then
  ok "answering · version $(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$version" | head -n 1)"
  echo "  Downloaded:"; ollama list 2>/dev/null | sed 's/^/    /'
  echo "  In memory right now:"; ollama ps 2>/dev/null | sed 's/^/    /'
else
  warn "not answering on port 11434"
fi

say "Apps in Docker"
if docker info >/dev/null 2>&1; then
  docker compose ps --format 'table {{.Name}}\t{{.Status}}' 2>/dev/null | sed 's/^/  /'
else
  warn "can't talk to Docker (is it installed, and are you in the docker group?)"
fi

say "Addresses"
cat <<EOF
  Dashboard    http://$ip:3000
  Open WebUI   http://$ip:8080
  n8n          http://$ip:5678
  SearXNG      http://$ip:8888
  Uptime Kuma  http://$ip:3001
  Portainer    https://$ip:9443
  AI HAT API   http://$ip:8000   (inside n8n: http://host.docker.internal:8000)
  Ollama API   http://$ip:11434  (inside n8n: http://host.docker.internal:11434)
EOF
