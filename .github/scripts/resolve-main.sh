#!/usr/bin/env bash
# main "resolve": az SHA ellenőrzése + a bázis (utolsó sikeres kapibari/deploy) meghatározása.
# A bázis SOSEM bemenet. Deploy-őr: csak akkor megy tovább, ha
#   - az SHA a privát main HEAD őse vagy maga a HEAD (nem PR-/branch-commit), ÉS
#   - az SHA == HEAD, vagy az utolsó sikeres deploy leszármazottja (nincs rollback régi SHA-ra).
# Env: SHA, KAPIBARI_STATUS_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_sha "${SHA:-}"
api_init "${KAPIBARI_STATUS_TOKEN:-}"

head="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
need_sha "${head}"
set_output head_sha "${head}"
set_output validated true

skip() { # <reason> <write-status: yes|no>
  set_output deploy_ok false
  set_output reason "$1"
  set_output write_status "$2"
  echo "skip: $1"
  exit 0
}

# 1) az SHA a main őse vagy a HEAD? (compare HEAD...SHA: identical|behind)
st="$(api GET "/repos/${PRIV_REPO}/compare/${head}...${SHA}" | jq -r .status)"
case "${st}" in identical|behind) ;; *) skip "sha-not-on-main" yes ;; esac

# 2) az utolsó sikeres kapibari/deploy a HEAD őseiből (max. 100 commit)
last=""
while read -r c; do
  [ -n "${c}" ] || continue
  s="$(api GET "/repos/${PRIV_REPO}/commits/${c}/statuses?per_page=100" \
        | jq -r 'first(.[] | select(.context == "kapibari/deploy")) | .state // empty')"
  if [ "${s}" = "success" ]; then last="${c}"; break; fi
done < <(api GET "/repos/${PRIV_REPO}/commits?sha=${head}&per_page=100" | jq -r '.[].sha')

if [ "${last}" = "${SHA}" ]; then
  set_output base_sha "${last}"
  skip "already-deployed" no
fi

if [ -z "${last}" ]; then
  # nincs ismert deploy: csak a HEAD mehet (teljes deploy)
  [ "${SHA}" = "${head}" ] || skip "superseded-no-base" yes
  base=""
else
  if [ "${SHA}" != "${head}" ]; then
    # nem HEAD: csak az utolsó deploy leszármazottja lehet
    rel="$(api GET "/repos/${PRIV_REPO}/compare/${last}...${SHA}" | jq -r .status)"
    case "${rel}" in ahead|identical) ;; *) skip "rollback-blocked" yes ;; esac
  fi
  base="${last}"
fi
set_output base_sha "${base}"
set_output deploy_ok true
post_status "${SHA}" kapibari/deploy pending "pending sha=${SHA} run=${GITHUB_RUN_ID}"
echo "resolve ok (head=$([ "${SHA}" = "${head}" ] && echo yes || echo no), base=$([ -n "${base}" ] && echo known || echo none))"
