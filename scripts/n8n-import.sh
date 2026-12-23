#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Imports the automations in n8n/workflows/ into n8n, ready to use.
#
#  ./scripts/n8n-import.sh           import the ones that aren't in n8n yet
#  ./scripts/n8n-import.sh --force   also replace the ones that are already
#                                    there (changes you made to them are lost)
#
#  It creates the credentials it can make from .env ("Telegram bot",
#  "Portainer API", "pgvector", "Ollama CPU") unless they exist, links every
#  workflow to your credentials by name, and fills in your Telegram chat ID.
#  A workflow whose credential is still missing is skipped: create it in n8n
#  and run this again. Email triage comes in two versions: the one for your
#  mail credential is imported ("Mail" for IMAP, "Gmail" for Google sign-in).
#  See AUTOMATIONS.md.
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

usage() { sed -n '3,15p' "$0" | sed -E 's/^# {0,2}//'; exit 1; }
force=false
case "${1:-}" in
  "") ;;
  --force) force=true ;;
  *) usage ;;
esac

[[ -f .env ]] || fail "No .env file yet (README step 6)."
command -v python3 >/dev/null || fail "python3 is missing: sudo apt install -y python3"
grep -qx n8n <<<"$(docker compose ps --status running --services 2>/dev/null || true)" ||
  fail "n8n isn't running. Start it first: docker compose up -d"

n8n_cli() { docker compose exec -T -u node n8n "$@"; }

# Sets KEY=VALUE in .env (replaces an empty KEY= line or adds one).
env_set() {
  if grep -q "^$1=" .env; then
    sed -i "s|^$1=.*|$1=$2|" .env
  else
    printf '%s=%s\n' "$1" "$2" >>.env
  fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# ── Telegram ────────────────────────────────────────────────────────────────
say "1/4 Telegram"
bot_token="$(env_get TELEGRAM_BOT_TOKEN "")"
if [[ -z "$bot_token" ]]; then
  [[ -t 0 ]] || fail "Set TELEGRAM_BOT_TOKEN in .env (AUTOMATIONS.md, step 1)."
  echo "  Paste your bot's token from @BotFather (it's hidden while you type), then press Enter:"
  read -rs bot_token
  echo
  [[ -n "$bot_token" ]] || fail "No token given."
fi
me="$(curl -fsS -m 15 "https://api.telegram.org/bot${bot_token}/getMe" 2>/dev/null || true)"
bot_name="$(python3 -c 'import json,sys; d=json.loads(sys.stdin.read() or "{}"); print(d.get("result",{}).get("username","") if d.get("ok") else "")' <<<"$me")"
[[ -n "$bot_name" ]] || fail "Telegram doesn't accept that bot token. Check it with @BotFather (/mybots → API Token)."
env_set TELEGRAM_BOT_TOKEN "$bot_token"
ok "bot @$bot_name"

chat_id="$(env_get TELEGRAM_CHAT_ID "")"
if [[ -z "$chat_id" ]]; then
  [[ -t 0 ]] || fail "Set TELEGRAM_CHAT_ID in .env (AUTOMATIONS.md, step 1)."
  echo "  In Telegram, send any message to @$bot_name now. Then press Enter here."
  read -r _
  chat_id="$(curl -fsS -m 15 "https://api.telegram.org/bot${bot_token}/getUpdates" 2>/dev/null |
    python3 -c 'import json,sys
d = json.loads(sys.stdin.read() or "{}")
ids = [u[k]["chat"]["id"] for u in d.get("result", []) for k in ("message", "channel_post") if k in u]
print(ids[-1] if ids else "")' || true)"
  [[ -n "$chat_id" ]] || fail "No message found. Send @$bot_name a message and run this again, or set TELEGRAM_CHAT_ID in .env."
  env_set TELEGRAM_CHAT_ID "$chat_id"
fi
ok "chat ID $chat_id"

# Private addresses, made once and kept in .env: the Uptime Kuma webhook and the documents chat page.
webhook_path="$(env_get N8N_UPTIME_WEBHOOK "")"
[[ -n "$webhook_path" ]] || { webhook_path="uptime-kuma-$(openssl rand -hex 8)"; env_set N8N_UPTIME_WEBHOOK "$webhook_path"; }
docs_chat_id="$(env_get N8N_DOCS_CHAT_ID "")"
[[ -n "$docs_chat_id" ]] || { docs_chat_id="$(python3 -c 'import uuid; print(uuid.uuid4())')"; env_set N8N_DOCS_CHAT_ID "$docs_chat_id"; }

# ── What n8n has already ────────────────────────────────────────────────────
say "2/4 Credentials"
n8n_cli sh -c 'n8n export:credentials --all --output=/tmp/ai-creds.json >/dev/null 2>&1 && cat /tmp/ai-creds.json; rm -f /tmp/ai-creds.json' \
  >"$tmp/existing-creds.json" 2>/dev/null || true
n8n_cli sh -c 'n8n export:workflow --all --output=/tmp/ai-workflows.json >/dev/null 2>&1 && cat /tmp/ai-workflows.json; rm -f /tmp/ai-workflows.json' \
  >"$tmp/existing-workflows.json" 2>/dev/null || true

# Plan: which credentials to create, how to link them, which workflows to import.
PORTAINER_API_KEY="$(env_get PORTAINER_API_KEY "")"
PORTAINER_ENV_ID="$(env_get PORTAINER_ENV_ID 3)"
PGVECTOR_PASSWORD="$(env_get PGVECTOR_PASSWORD "")"
TELEGRAM_BOT_TOKEN="$bot_token" TELEGRAM_CHAT_ID="$chat_id"
N8N_UPTIME_WEBHOOK="$webhook_path" N8N_DOCS_CHAT_ID="$docs_chat_id" FORCE="$force" TMPDIR_PLAN="$tmp"
export PORTAINER_API_KEY PORTAINER_ENV_ID PGVECTOR_PASSWORD TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID
export N8N_UPTIME_WEBHOOK N8N_DOCS_CHAT_ID FORCE TMPDIR_PLAN
python3 - <<'PY'
import json, os, pathlib, random, string

tmp = pathlib.Path(os.environ["TMPDIR_PLAN"])
env = os.environ
rand_id = lambda: "".join(random.SystemRandom().choice(string.ascii_letters + string.digits) for _ in range(16))

try:
    existing = json.loads((tmp / "existing-creds.json").read_text() or "[]")
except ValueError:
    existing = []
have = {(c["type"], c["name"]): c["id"] for c in existing if isinstance(c, dict)}
try:
    known_workflows = {w["id"] for w in json.loads((tmp / "existing-workflows.json").read_text() or "[]") if isinstance(w, dict)}
except ValueError:
    known_workflows = set()

# Credentials this script can make by itself, from .env
makeable = {
    ("telegramApi", "Telegram bot"): {"accessToken": env.get("TELEGRAM_BOT_TOKEN", ""), "baseUrl": "https://api.telegram.org"}
        if env.get("TELEGRAM_BOT_TOKEN") else None,
    ("httpHeaderAuth", "Portainer API"): {"name": "X-API-Key", "value": env.get("PORTAINER_API_KEY", "")}
        if env.get("PORTAINER_API_KEY") else None,
    ("postgres", "pgvector"): {"host": "pgvector", "database": "vectors", "user": "ai",
                               "password": env.get("PGVECTOR_PASSWORD", ""), "port": 5432, "ssl": "disable"}
        if env.get("PGVECTOR_PASSWORD") else None,
    ("ollamaApi", "Ollama CPU"): {"baseUrl": "http://host.docker.internal:11434"},
}
why_missing = {
    ("httpHeaderAuth", "Portainer API"): "set PORTAINER_API_KEY in .env (README step 10)",
    ("postgres", "pgvector"): "set PGVECTOR_PASSWORD in .env",
}
# Email triage comes in two versions. One mail credential is enough:
# "Mail" (IMAP, also Gmail with an app password) or "Gmail" (Google sign-in).
mail_keys = [("imap", "Mail"), ("gmailOAuth2", "Gmail")]
has_mail = any(k in have for k in mail_keys)

files = sorted(pathlib.Path("n8n/workflows").glob("*.json"))
workflows = []
for f in files:
    data = json.loads(f.read_text())
    if not data.get("id"):
        continue                               # the example workflow: imported by hand (README)
    workflows.append((f, data))

needed = {}
for f, data in workflows:
    for node in data["nodes"]:
        for ctype, ref in (node.get("credentials") or {}).items():
            needed[(ctype, ref["name"])] = True

new_creds, report, links = [], [], dict(have)
mail_reported = False
for key in needed:
    if key in have:
        report.append(f"linked\t{key[1]}")
    elif makeable.get(key):
        cid = rand_id()
        new_creds.append({"id": cid, "name": key[1], "type": key[0], "data": makeable[key]})
        links[key] = cid
        report.append(f"created\t{key[1]}")
    elif key in mail_keys:
        if not has_mail and not mail_reported:
            report.append("missing\tMail or Gmail\tcreate one of them in n8n (AUTOMATIONS.md, step 2)")
            mail_reported = True
    else:
        report.append(f"missing\t{key[1]}\t{why_missing.get(key, 'create it in n8n')}")
(tmp / "new-creds.json").write_text(json.dumps(new_creds))
(tmp / "creds-report.txt").write_text("\n".join(report) + "\n")

fill = {
    "__TELEGRAM_CHAT_ID__": env["TELEGRAM_CHAT_ID"],
    "__PORTAINER_ENV_ID__": env.get("PORTAINER_ENV_ID") or "3",
    "__UPTIME_WEBHOOK_PATH__": env["N8N_UPTIME_WEBHOOK"],
    "__DOCS_CHAT_ID__": env["N8N_DOCS_CHAT_ID"],
}
plan = []
for f, data in workflows:
    wid, name = data["id"], data["name"]
    if wid in known_workflows and env["FORCE"] != "true":
        plan.append(f"exists\t{wid}\t{name}")
        continue
    text = f.read_text()
    for k, v in fill.items():
        text = text.replace(k, v)
    data = json.loads(text)
    missing, missing_keys = [], set()
    for node in data["nodes"]:
        for ctype, ref in (node.get("credentials") or {}).items():
            cid = links.get((ctype, ref["name"]))
            if cid:
                ref["id"] = cid
            else:
                missing_keys.add((ctype, ref["name"]))
                if ref["name"] not in missing:
                    missing.append(ref["name"])
    if missing and has_mail and missing_keys <= set(mail_keys):
        other = "Gmail" if ("imap", "Mail") in missing_keys else "Mail"
        plan.append(f"unused\t{wid}\t{name}\tnot needed, you read mail with the {other} credential")
        continue
    if missing:
        plan.append(f"missing\t{wid}\t{name}\t{', '.join(missing)}")
        continue
    (tmp / f"wf-{wid}.json").write_text(json.dumps(data))
    plan.append(f"import\t{wid}\t{name}")
(tmp / "plan.txt").write_text("\n".join(plan) + "\n")
PY

if [[ "$(cat "$tmp/new-creds.json")" != "[]" ]]; then
  n8n_cli sh -c 'cat >/tmp/ai-new-creds.json && n8n import:credentials --input=/tmp/ai-new-creds.json >/dev/null 2>&1; s=$?; rm -f /tmp/ai-new-creds.json; exit $s' \
    <"$tmp/new-creds.json" || fail "n8n couldn't create the credentials."
fi
while IFS=$'\t' read -r state name why; do
  case "$state" in
    linked) ok "$name (already in n8n)" ;;
    created) ok "$name (created from .env)" ;;
    missing) warn "$name is missing: $why" ;;
  esac
done <"$tmp/creds-report.txt"

# ── Workflows ───────────────────────────────────────────────────────────────
say "3/4 Workflows"
imported=0
while IFS=$'\t' read -r state wid name missing; do
  case "$state" in
    exists) ok "$name is already in n8n (--force replaces it)" ;;
    unused) ok "$name: $missing" ;;
    missing) warn "$name skipped: needs the credential $missing" ;;
    import)
      if n8n_cli sh -c 'cat >/tmp/ai-workflow.json && n8n import:workflow --input=/tmp/ai-workflow.json >/dev/null 2>&1; s=$?; rm -f /tmp/ai-workflow.json; exit $s' \
        <"$tmp/wf-$wid.json"; then
        ok "$name imported"
        imported=$((imported + 1))
      else
        warn "$name: import failed (docker compose logs n8n shows why)"
      fi ;;
  esac
done <"$tmp/plan.txt"

mkdir -p n8n/files/inbox

# ── Next steps ──────────────────────────────────────────────────────────────
say "4/4 Next steps"
ip="$(env_get PI5_IP "$(hostname -I | awk '{print $1}')")"
cat <<EOF
  1. Open n8n at http://$ip:5678, open each new workflow, check its Settings node,
     click "Execute workflow" once to try it, then click "Publish".
  2. Self-healing alerts: in Uptime Kuma add a Webhook notification with this URL
       http://n8n:5678/webhook/$webhook_path
  3. Home documents: put files into ~/ai-server/n8n/files/inbox. Your chat page:
       http://$ip:5678/webhook/$docs_chat_id/chat
EOF
