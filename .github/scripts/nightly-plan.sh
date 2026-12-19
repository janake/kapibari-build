#!/usr/bin/env bash
# A nightly.yml tervezője: a privát main HEAD SHA-ja + melyik feladat fusson (ütemezés vagy kézi `job`).
# Env: KAPIBARI_STATUS_TOKEN, SCHEDULE (github.event.schedule), JOB (workflow_dispatch input)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
api_init "${KAPIBARI_STATUS_TOKEN:-}"
head="$(api GET "/repos/${PRIV_REPO}/commits/main" | jq -r .sha)"
need_sha "${head}"
set_output sha "${head}"
which="${JOB:-}"
case "${SCHEDULE:-}" in
  '30 2 * * *') which="daily" ;;
  '45 2 * * *') which="ask-archive" ;;
  '15 3 * * 0') which="course-pdf" ;;
  '17 5 * * 1') which="ask-audit" ;;
esac
w=false; e=false; a=false; p=false; u=false
case "${which}" in
  daily)        w=true; e=true ;;
  watchdog)     w=true ;;
  e2e-live)     e=true ;;
  ask-archive)  a=true ;;
  course-pdf)   p=true ;;
  ask-audit)    u=true ;;
  *) die "unknown nightly job" ;;
esac
set_output do_watchdog "${w}"; set_output do_e2e "${e}"; set_output do_archive "${a}"
set_output do_pdf "${p}"; set_output do_audit "${u}"
echo "plan: ${which}"
