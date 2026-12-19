#!/usr/bin/env bash
# Commit-status írása a privát repóra. Használat: status.sh <sha> <context> <state> <description> [target_url]
# Env: KAPIBARI_STATUS_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
api_init "${KAPIBARI_STATUS_TOKEN:-}"
post_status "$@"
