#!/usr/bin/env bash
# Reconciler (*/15): a privát repo nyitott PR-jait és a main HEAD-et egyezteti a commit-statusokkal,
# és pótolja az elveszett CI-futásokat. NEM futtat privát kódot.
#   - PR (allow-listázott szerzők: janake, clade-janak, codex-janak, dependabot[bot]) head-je:
#     nincs kapibari/ci státusz -> pr-ci dispatch;
#   - main HEAD: nincs kapibari/deploy státusz -> main dispatch;
#   - elakadt `pending` (>30 perc és a hivatkozott run már nincs / befejeződött, de nem írt végső
#     státuszt), illetve `stale` hiba: `error` státusz + újraindítás, legfeljebb 2x, utána `error` marad;
#   - dupla indítás ellen: aktív (queued/in_progress) vagy friss (<60 perc) futás ugyanarra az SHA-ra -> kihagyja.
# A dispatch a GITHUB_TOKEN-nel (actions: write) megy — a workflow_dispatch a dokumentált kivétel,
# amit GITHUB_TOKEN is elindíthat. A státuszokat a KAPIBARI_STATUS_TOKEN írja.
# Env: KAPIBARI_STATUS_TOKEN, GITHUB_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
api_init "${KAPIBARI_STATUS_TOKEN:-}"
STALE_SEC=1800
MAX_RETRY=2
MAX_DISPATCH=8
dispatched=0

_hdr2="$(mktemp)"; chmod 600 "${_hdr2}"
printf 'Authorization: Bearer %s\n' "${GITHUB_TOKEN:?GITHUB_TOKEN kell}" > "${_hdr2}"
trap 'rm -f "${_hdr}" "${_hdr2}"' EXIT

now="$(date +%s)"
epoch() { date -d "$1" +%s 2>/dev/null || echo 0; }

latest_status() { # <sha> <context>
  api GET "/repos/${PRIV_REPO}/commits/$1/statuses?per_page=100" \
    | jq -c --arg c "$2" 'first(.[] | select(.context == $c)) // empty'
}
count_stale() { # <sha> <context>
  api GET "/repos/${PRIV_REPO}/commits/$1/statuses?per_page=100" \
    | jq --arg c "$2" '[.[] | select(.context == $c and ((.description // "") | startswith("stale n=")))] | length'
}
# Van-e aktív vagy friss (60 perc) futás az SHA-ra? (run-name: "pr-ci #<pr> <sha>" / "main <sha>")
recent_run() { # <workflow-file> <sha>
  local cut
  cut="$(( now - 3600 ))"
  api GET "/repos/${BUILD_REPO}/actions/workflows/$1/runs?per_page=100" \
    | jq -e --arg s "$2" --argjson cut "${cut}" \
        '[.workflow_runs[] | select(.display_title | contains($s)) | select(.status != "completed" or (.created_at | fromdateiso8601) > $cut)] | length > 0' >/dev/null
}
dispatch() { # <workflow-file> <json-inputs>
  [ "${dispatched}" -lt "${MAX_DISPATCH}" ] || { echo "dispatch limit reached"; return 0; }
  curl -fsS --retry 3 --retry-all-errors -X POST -H @"${_hdr2}" -H 'Accept: application/vnd.github+json' \
    -H 'X-GitHub-Api-Version: 2022-11-28' \
    -d "$(jq -nc --argjson i "$2" '{ref:"main", inputs:$i}')" \
    "${GH_API}/repos/${BUILD_REPO}/actions/workflows/$1/dispatches" >/dev/null
  dispatched=$((dispatched + 1))
}

# handle <kind: pr|main> <sha> <context> <workflow-file> <inputs-json>
handle() {
  local kind="$1" sha="$2" ctx="$3" wf="$4" inputs="$5" st state desc upd id age n
  st="$(latest_status "${sha}" "${ctx}")"
  if [ -z "${st}" ]; then
    if recent_run "${wf}" "${sha}"; then echo "${kind} ${sha:0:8}: run already active/recent"; return 0; fi
    echo "${kind} ${sha:0:8}: no status -> dispatch"
    dispatch "${wf}" "${inputs}"
    return 0
  fi
  state="$(jq -r .state <<<"${st}")"
  desc="$(jq -r .description <<<"${st}")"
  upd="$(jq -r .updated_at <<<"${st}")"
  age=$(( now - $(epoch "${upd}") ))
  case "${state}" in
    success|failure) return 0 ;;
    pending) ;;
    error) case "${desc}" in stale\ n=*) ;; *) return 0 ;; esac ;;   # csak a mi stale-hibánk próbálható újra
    *) return 0 ;;
  esac
  [ "${age}" -gt "${STALE_SEC}" ] || return 0
  if [ "${state}" = "pending" ]; then
    id="$(sed -n 's/.*run=\([0-9][0-9]*\).*/\1/p' <<<"${desc}")"
    if [ -n "${id}" ]; then
      rs="$(api GET "/repos/${BUILD_REPO}/actions/runs/${id}" 2>/dev/null | jq -r '.status // "missing"' 2>/dev/null || echo missing)"
      [ "${rs}" = "completed" ] || [ "${rs}" = "missing" ] || return 0   # még fut: türelem
    fi
  else
    if recent_run "${wf}" "${sha}"; then return 0; fi
  fi
  n="$(count_stale "${sha}" "${ctx}")"
  if [ "${n}" -ge "${MAX_RETRY}" ]; then
    case "${desc}" in "stale: gave up"*) return 0 ;; esac
    post_status "${sha}" "${ctx}" error "stale: gave up after ${MAX_RETRY} retries sha=${sha}"
    echo "${kind} ${sha:0:8}: gave up"
    return 0
  fi
  post_status "${sha}" "${ctx}" error "stale n=$((n + 1)) sha=${sha}"
  echo "${kind} ${sha:0:8}: stale -> retry $((n + 1))"
  dispatch "${wf}" "${inputs}"
}

# --- nyitott PR-ek ---
prs="$(api GET "/repos/${PRIV_REPO}/pulls?state=open&per_page=100")"
while IFS=$'\t' read -r num sha author; do
  [ -n "${num}" ] || continue
  author_allowed "${author}" || continue
  is_sha "${sha}" || continue
  handle pr "${sha}" kapibari/ci pr-ci.yml "$(jq -nc --arg p "${num}" --arg s "${sha}" '{pr:$p, sha:$s}')"
done < <(jq -r --arg r "${PRIV_REPO}" '.[] | select(.base.ref == "main" and .head.repo.full_name == $r) | [.number, .head.sha, .user.login] | @tsv' <<<"${prs}")

# --- main HEAD ---
head="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
if is_sha "${head}"; then
  handle main "${head}" kapibari/deploy main.yml "$(jq -nc --arg s "${head}" '{sha:$s}')"
fi

# --- a másik ütemezett workflow (nightly) életben tartása: a 60 napos inaktivitás-tiltás ellen ---
for wf in nightly.yml; do
  s="$(api GET "/repos/${BUILD_REPO}/actions/workflows/${wf}" | jq -r .state)"
  if [ "${s}" = "disabled_inactivity" ]; then
    curl -fsS -X PUT -H @"${_hdr2}" -H 'X-GitHub-Api-Version: 2022-11-28' "${GH_API}/repos/${BUILD_REPO}/actions/workflows/${wf}/enable" >/dev/null || true
    echo "${wf}: re-enabled"
  fi
done
echo "reconcile done (dispatched ${dispatched})"
