#!/usr/bin/env bash
# pr-ci "resolve": a bemenetek hitelesítése + pending státusz. NINCS benne privát kód.
# A pr-ci KIZÁRÓLAG `pr` és `sha` bemenetet fogad; a bázist (merge-base) ez a szkript számolja,
# sosem bemenetből jön — így hamis zöld (üres diff) nem csalható ki.
# Env: PR, SHA, KAPIBARI_STATUS_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_num "${PR:-}"; need_sha "${SHA:-}"
api_init "${KAPIBARI_STATUS_TOKEN:-}"

pr="$(api GET "/repos/${PRIV_REPO}/pulls/${PR}")"
[ "$(jq -r .state <<<"${pr}")" = "open" ]                       || die "PR is not open"
[ "$(jq -r .head.sha <<<"${pr}")" = "${SHA}" ]                  || die "sha is not the current PR head"
[ "$(jq -r .base.ref <<<"${pr}")" = "main" ]                    || die "PR does not target main"
[ "$(jq -r .head.repo.full_name <<<"${pr}")" = "${PRIV_REPO}" ] || die "PR head is not in the private repo (fork)"
author_allowed "$(jq -r .user.login <<<"${pr}")"                || die "PR author is not allow-listed"
set_output validated true

main_sha="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
need_sha "${main_sha}"
base_sha="$(api GET "/repos/${PRIV_REPO}/compare/${main_sha}...${SHA}" | jq -r .merge_base_commit.sha)"
need_sha "${base_sha}"
set_output main_sha "${main_sha}"
set_output base_sha "${base_sha}"

post_status "${SHA}" kapibari/ci pending "pending sha=${SHA} run=${GITHUB_RUN_ID}"
echo "resolve ok (pr #${PR})"
