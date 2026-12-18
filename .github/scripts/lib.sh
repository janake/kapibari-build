#!/usr/bin/env bash
# KAP-844: közös segédek a CI-szkriptekhez (source-olandó). Ez a repo NYILVÁNOS, a futási logok
# is: ide csak olyan szkript kerülhet, ami semmi titkosat / privát tartalmat nem ír ki.
# Szabályok: nincs `set -x`, nincs env-dump, a tokenek csak 0600 fejléc-fájlban élnek,
# a privát repo tartalma (fájlnevek, branch-nevek, üzenetek) sosem kerül a stdout-ra.
set -euo pipefail

PRIV_REPO="${PRIV_REPO:-janake/kapibari}"
BUILD_REPO="${BUILD_REPO:-${GITHUB_REPOSITORY:-janake/kapibari-build}}"
GH_API="${GH_API:-https://api.github.com}"
# A privát repón dolgozhat PR-szerzők (allow-list): az ügynökök, a tulajdonos és a Dependabot.
ALLOWED_AUTHORS="${ALLOWED_AUTHORS:-janake clade-janak codex-janak dependabot[bot]}"
RUN_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-${BUILD_REPO}}/actions/runs/${GITHUB_RUN_ID:-0}"

die() { echo "::error::$*"; exit 1; }
is_sha() { [[ "${1:-}" =~ ^[0-9a-f]{40}$ ]]; }
need_sha() { is_sha "${1:-}" || die "invalid sha"; }
need_num() { [[ "${1:-}" =~ ^[0-9]{1,9}$ ]] || die "invalid number"; }
set_output() { printf '%s=%s\n' "$1" "$2" >> "${GITHUB_OUTPUT:-/dev/null}"; }

_hdr=""
# api_init <token> — fejléc-fájl 0600; a token nem kerül a parancssorba.
api_init() {
  [ -n "${1:-}" ] || die "missing API token"
  _hdr="$(mktemp)"
  chmod 600 "${_hdr}"
  printf 'Authorization: Bearer %s\n' "$1" > "${_hdr}"
  trap 'rm -f "${_hdr}"' EXIT
}

# api <METHOD> <path> [json-body] — a válasz stdout-ra; hiba esetén nem nyers body-t ír ki.
api() {
  local method="$1" path="$2" body="${3:-}"
  local args=(-fsS --retry 3 --retry-delay 3 --retry-all-errors -X "${method}"
    -H @"${_hdr}" -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28')
  [ -z "${body}" ] || args+=(-H 'Content-Type: application/json' -d "${body}")
  curl "${args[@]}" "${GH_API}${path}"
}

# post_status <sha> <context> <state> <description> [target_url] — a privát repo commit-statusa.
post_status() {
  local sha="$1" ctx="$2" state="$3" desc="$4" url="${5:-${RUN_URL}}"
  case "${state}" in pending|success|failure|error) ;; *) die "bad state" ;; esac
  need_sha "${sha}"
  local body
  body="$(jq -nc --arg s "${state}" --arg d "${desc:0:140}" --arg c "${ctx}" --arg u "${url}" \
    '{state:$s, description:$d, context:$c, target_url:$u}')"
  api POST "/repos/${PRIV_REPO}/statuses/${sha}" "${body}" >/dev/null
}

author_allowed() {
  local a arr
  read -ra arr <<<"${ALLOWED_AUTHORS}"   # nincs glob-kiterjesztés (dependabot[bot])
  for a in "${arr[@]}"; do [ "$a" = "$1" ] && return 0; done
  return 1
}
