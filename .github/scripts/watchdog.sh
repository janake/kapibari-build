#!/usr/bin/env bash
# Éjszakai őr: (1) a státusz-PAT lejárata, (2) a reconciler workflow engedélyezett-e (60 napos
# inaktivitás-tiltás ellen: API-n újra-engedélyezi). Eredmény: `kapibari/nightly` státusz a
# privát main HEAD-en — 30 napon belüli lejáratnál failure. Nem ír ki tokent/fájlnevet.
# Env: KAPIBARI_STATUS_TOKEN, GITHUB_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
api_init "${KAPIBARI_STATUS_TOKEN:-}"
_hdr2="$(mktemp)"; chmod 600 "${_hdr2}"
printf 'Authorization: Bearer %s\n' "${GITHUB_TOKEN:?GITHUB_TOKEN kell}" > "${_hdr2}"
trap 'rm -f "${_hdr}" "${_hdr2}"' EXIT

head="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
need_sha "${head}"

# (1) token-lejárat: a fine-grained PAT-os válaszok fejlécében van (classic PAT-nál hiányzik).
exp="$(curl -sS -D - -o /dev/null -H @"${_hdr}" "${GH_API}/repos/${PRIV_REPO}" | tr -d '\r' \
        | sed -n 's/^[Gg]ithub-authentication-token-expiration: *//p' | head -n1)"
msg="token ok"
state=success
if [ -n "${exp}" ]; then
  days=$(( ( $(date -d "${exp}" +%s 2>/dev/null || echo 0) - $(date +%s) ) / 86400 ))
  if [ "${days}" -lt 30 ]; then
    state=failure
    msg="status token expires in ${days}d - renew"
  else
    msg="token valid ${days}d"
  fi
else
  msg="token expiry header missing"
fi

# (2) a reconciler tiltva van-e
for wf in reconciler.yml; do
  s="$(api GET "/repos/${BUILD_REPO}/actions/workflows/${wf}" | jq -r .state)"
  if [ "${s}" != "active" ]; then
    curl -fsS -X PUT -H @"${_hdr2}" -H 'X-GitHub-Api-Version: 2022-11-28' "${GH_API}/repos/${BUILD_REPO}/actions/workflows/${wf}/enable" >/dev/null \
      && msg="${msg}; ${wf} re-enabled" || { state=failure; msg="${msg}; ${wf} DISABLED"; }
  fi
done
post_status "${head}" kapibari/nightly "${state}" "${msg} sha=${head}"
echo "watchdog: ${state}"
