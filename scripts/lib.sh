#!/usr/bin/env bash
# Shared helpers for the scripts in this folder. Not meant to be run directly.

# Always work from the project folder (the one with docker-compose.yml).
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR" || exit 1

if [[ -t 1 ]]; then
  _b=$'\033[1m'; _g=$'\033[32m'; _y=$'\033[33m'; _r=$'\033[31m'; _n=$'\033[0m'
else
  _b=""; _g=""; _y=""; _r=""; _n=""
fi
say()  { printf '\n%s%s%s\n' "$_b" "$*" "$_n"; }
ok()   { printf '  %s✓%s %s\n' "$_g" "$_n" "$*"; }
warn() { printf '  %s!%s %s\n' "$_y" "$_n" "$*"; }
fail() { printf '  %s✗%s %s\n' "$_r" "$_n" "$*" >&2; exit 1; }

# env_get KEY DEFAULT – reads one value from .env (without running .env as code)
env_get() {
  local value=""
  if [[ -f .env ]]; then
    value="$(grep -E "^[[:space:]]*$1=" .env | tail -n 1 | cut -d= -f2- | tr -d '\r' || true)"
    value="${value%%[[:space:]]#*}"                  # drop a trailing " # comment"
    value="${value%"${value##*[![:space:]]}"}"       # drop trailing spaces
    value="${value%\"}"; value="${value#\"}"         # allow KEY="value"
  fi
  printf '%s' "${value:-$2}"
}

# pkg_version NAME – version of an installed Debian package, empty if not installed
pkg_version() {
  dpkg-query -W -f='${db:Status-Abbrev}|${Version}\n' "$1" 2>/dev/null |
    awk -F'|' '$1 ~ /^ii/ { print $2 }'
}

# wait_for URL SECONDS – succeeds as soon as the URL answers
wait_for() {
  local url="$1" secs="${2:-30}" i
  for ((i = 0; i < secs; i++)); do
    curl -fsS -m 3 -o /dev/null "$url" 2>/dev/null && return 0
    sleep 1
  done
  return 1
}

# shellcheck disable=SC2034  # used by the scripts that source this file
HAT_URL="http://127.0.0.1:8000"       # hailo-ollama (AI HAT+ 2)
# shellcheck disable=SC2034
OLLAMA_URL="http://127.0.0.1:11434"   # Ollama (Pi's processor)
