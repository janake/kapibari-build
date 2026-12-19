#!/usr/bin/env bash
# Komponens-érintettség a privát checkoutban (git diff BASE..SHA). A logba CSAK számok kerülnek
# (a fájlnevek privát útvonalak / KAP-témák); a flagek GITHUB_OUTPUT-ba mennek.
# Env: SRC_DIR (alap: src), BASE (üres = minden), SHA
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
src="${SRC_DIR:-src}"
need_sha "${SHA:-}"
all=0
files=""
if [ -z "${BASE:-}" ]; then
  all=1
else
  need_sha "${BASE}"
  if ! files="$(git -C "${src}" diff --name-only "${BASE}" "${SHA}" 2>/dev/null)"; then all=1; fi
fi
nfiles=$(printf '%s' "${files}" | grep -c . || true)
nondoc="$(printf '%s\n' "${files}" | grep -Ev '\.md$' || true)"

hit() { # <ERE> — igaz, ha van nem-dokumentációs változás a mintán
  [ "${all}" -eq 1 ] && return 0
  printf '%s\n' "${nondoc}" | grep -Eq "$1"
}
emit() { # <flag> <ERE>
  if hit "$2"; then set_output "$1" true; echo true; else set_output "$1" false; echo false; fi
}
n=0
for spec in \
  'web|^kapibari-web/' \
  'backend|^kapibari-backend/' \
  'gateway|^kapibari-gateway/' \
  'mobile|^kapibari-mobile/' \
  'ask|^(kapibari-ask/|deploy/ask-archive/)' \
  'migrations|^kapibari-backend/src/main/resources/db/migration/' \
  'web_image|^kapibari-web/(Dockerfile|\.dockerignore|Caddyfile|package\.json|package-lock\.json)$' \
  'backend_deploy|^(kapibari-backend/|deploy/app/|deploy/monitoring/|deploy/db-admin/|scripts/ci/(lib-deploy|deploy-backend)\.sh)' \
  'edge_deploy|^(kapibari-web/|kapibari-gateway/|deploy/edge/|deploy/monitoring/|scripts/ci/(lib-deploy|deploy-edge)\.sh)' \
  'ask_deploy|^(kapibari-ask/|deploy/app/(compose\.yaml|deploy-containers\.sh|provision-ask\.sh|ask-egress\.sh|kapibari-ask-egress\.service)$|scripts/ci/(lib-deploy|deploy-ask)\.sh)'
do
  flag="${spec%%|*}"; re="${spec#*|}"
  r="$(emit "${flag}" "${re}")"
  [ "${r}" != "true" ] || n=$((n + 1))
done
echo "changed files: ${nfiles}, flags set: ${n}$([ "${all}" -eq 1 ] && echo ' (full run)')"
