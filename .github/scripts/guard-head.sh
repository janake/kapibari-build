#!/usr/bin/env bash
# Igaz (ok=true), ha az SHA a privát main jelenlegi HEAD-je (pl. APK-build csak a HEAD-ről megy).
# Env: SHA, KAPIBARI_STATUS_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_sha "${SHA:-}"
api_init "${KAPIBARI_STATUS_TOKEN:-}"
head="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
if [ "${head}" = "${SHA}" ]; then set_output ok true; echo "sha is main HEAD"; else set_output ok false; echo "sha is not main HEAD: skipped"; fi
set_output head_sha "${head}"
