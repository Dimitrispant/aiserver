#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Backs up everything that can't simply be downloaded again:
#    • Open WebUI: users, chats, documents, settings  (Docker volume open-webui)
#    • n8n: workflows, credentials, encryption key    (Docker volume n8n_data)
#    • Uptime Kuma: monitors, alerts, status page     (Docker volume uptime-kuma)
#    • Portainer: users, settings, access tokens      (Docker volume portainer_data)
#    • the pgvector database (as a dump)
#    • this folder's settings: .env, homepage/, searxng/, n8n/files/, homeassistant/ ...
#    • the lists of installed models (the models themselves are re-downloadable)
#  Those four apps are paused for a few seconds so their databases are copied
#  in a consistent state. Uptime Kuma pauses first and starts last, so it
#  doesn't alert you about the pause.
#
#    ./scripts/backup.sh          run it now
#  Every night at 03:30: run it once by hand, then "crontab -e" and add (your paths):
#    30 3 * * * /home/YOU/ai-server/scripts/backup.sh >> /home/YOU/ai-backups/backup.log 2>&1
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
# cron starts scripts with a short PATH: add the folders where ollama and docker live
export PATH="$PATH:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

backup_root="$(env_get BACKUP_DIR "$HOME/ai-backups")"
keep="$(env_get BACKUP_KEEP 3)"
[[ "$keep" =~ ^[0-9]+$ ]] && ((keep > 0)) || keep=3
dest="$backup_root/ai-server-$(date +%F_%H%M)"
uid="$(id -u)"; gid="$(id -g)"

docker info >/dev/null 2>&1 || fail "Can't talk to Docker (are you in the docker group?)."
mkdir -p "$dest"
say "Backing up to $dest"

# 1. pgvector: a dump stays consistent while the database keeps running
if grep -qx pgvector <<<"$(docker compose ps --status running --services 2>/dev/null)"; then
  docker compose exec -T pgvector pg_dumpall -U ai | gzip >"$dest/pgvector.sql.gz"
  ok "pgvector database"
fi

# 2. Apps that keep databases in volumes: pause, copy the volumes, start again
running="$(docker compose ps --status running --services 2>/dev/null || true)"
paused=()
for app in uptime-kuma open-webui n8n portainer; do     # this order: Uptime Kuma first
  if grep -qx "$app" <<<"$running"; then paused+=("$app"); fi
done
was_paused() { [[ " ${paused[*]} " == *" $1 "* ]]; }
restart_paused() { if ((${#paused[@]})); then docker compose start "${paused[@]}" >/dev/null 2>&1 || true; fi; }
trap restart_paused EXIT
for app in "${paused[@]}"; do docker compose stop "$app" >/dev/null 2>&1; done
for volume in open-webui n8n_data uptime-kuma portainer_data; do
  if docker volume inspect "$volume" >/dev/null 2>&1; then
    docker run --rm -v "$volume:/data:ro" -v "$dest:/backup" busybox:latest \
      sh -c "tar czf /backup/$volume.tar.gz -C /data . && chown $uid:$gid /backup/$volume.tar.gz"
    ok "volume $volume"
  fi
done
for app in "${paused[@]}"; do
  if [[ "$app" != uptime-kuma ]]; then docker compose start "$app" >/dev/null 2>&1 || true; fi
done
if was_paused uptime-kuma; then
  # Let Open WebUI and n8n answer again before Uptime Kuma checks them
  if was_paused open-webui; then wait_for http://127.0.0.1:8080/health 180 || true; fi
  if was_paused n8n; then wait_for http://127.0.0.1:5678/healthz 120 || true; fi
  docker compose start uptime-kuma >/dev/null 2>&1 || true
fi
trap - EXIT
((${#paused[@]} == 0)) || ok "started again: ${paused[*]}"

# 3. This folder's settings (big or re-downloadable folders are left out)
tar czf "$dest/settings.tar.gz" -C "$PROJECT_DIR" --ignore-failed-read \
  --exclude=./pgvector/data --exclude=./homeassistant --exclude=./piper --exclude=./whisper \
  --exclude=./training/.venv --exclude=./training/llama.cpp --exclude=./training/out \
  --exclude=./training/adapter --exclude=./training/merged --exclude='./training/*.gguf' \
  --exclude=./homepage/config/logs \
  . 2>/dev/null || warn "some files in the project folder couldn't be read"
ok "settings (.env, homepage, searxng, n8n/files, ...)"

# Home Assistant's files belong to root, so a container copies them
if [[ -d homeassistant ]]; then
  docker run --rm -v "$PROJECT_DIR/homeassistant:/data:ro" -v "$dest:/backup" busybox:latest \
    sh -c "tar czf /backup/homeassistant.tar.gz -C /data . && chown $uid:$gid /backup/homeassistant.tar.gz"
  ok "Home Assistant"
fi

# 4. Which models were installed (to download the same ones again)
ollama list >"$dest/ollama-models.txt" 2>/dev/null || true
curl -fsS -m 10 "$HAT_URL/hailo/v1/list" >"$dest/hat-models.json" 2>/dev/null || true
ok "model lists"

# 5. Keep only the newest backups
mapfile -t old < <(find "$backup_root" -maxdepth 1 -type d -name 'ai-server-*' | sort -r | tail -n +"$((keep + 1))")
for dir in "${old[@]}"; do rm -rf -- "$dir"; done
((${#old[@]} == 0)) || ok "removed ${#old[@]} old backup(s), keeping $keep"

say "Done: $(du -sh "$dest" | cut -f1) in $dest"
echo "  The backup contains passwords and keys: keep it private. Copy it off the Pi now and then (README Backup)."
