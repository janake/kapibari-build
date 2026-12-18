#!/usr/bin/env bash
# Összegző commit-státusz (kapibari/ci vagy kapibari/deploy). Fut `if: always()` report jobból;
# NEM futtat privát kódot. Szabályok:
#   - a státusz csak akkor 'success', ha minden `needs` job success/skipped ÉS nincs FAILED_EXTRA;
#   - ha a run megszakadt (cancelled) és nincs hiba: NEM írunk státuszt (a megelőző/utódfutás
#     vagy a reconciler dönt) — így egy lecserélt futás nem írja felül az újat;
#   - ha a resolve nem validálta a bemenetet (VALIDATED != true): semmi nem íródik.
# A description tartalmazza a tesztelt SHA-t (és a kapibari/ci-nél a tesztelt main SHA-t) — a
# merge-szabály ezt ellenőrzi. Max 140 karakter: az SHA-k a farokban, a lista elöl csonkul.
# Env: KAPIBARI_STATUS_TOKEN, CONTEXT, SHA, NEEDS_JSON, VALIDATED, [MAIN_SHA], [FAILED_EXTRA], [NOTE],
#      [EXCLUDE] (a NEEDS_JSON-ból kihagyott job-kulcs, pl. e2e-live)
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
need_sha "${SHA:-}"
[ "${VALIDATED:-}" = "true" ] || { echo "input not validated: no status written"; exit 0; }
api_init "${KAPIBARI_STATUS_TOKEN:-}"

extra="${FAILED_EXTRA:-}"
NEEDS_JSON="$(jq -c --arg ex "${EXCLUDE:-}" 'del(.[$ex])' <<<"${NEEDS_JSON}")"
# Ha a tests részletes (komponens-szintű) listát adott, a gyűjtő "tests" kulcs felesleges.
failed="$(jq -r --arg extra "${extra}" '[to_entries[] | select(.value.result == "failure" and (.key != "tests" or $extra == "")) | .key] | join(",")' <<<"${NEEDS_JSON}")"
cancelled="$(jq -r '[to_entries[] | select(.value.result == "cancelled") | .key] | length' <<<"${NEEDS_JSON}")"
resolve_res="$(jq -r '.resolve.result // "success"' <<<"${NEEDS_JSON}")"

tail_txt="sha=${SHA}"
[ -z "${MAIN_SHA:-}" ] || tail_txt="${tail_txt} main=${MAIN_SHA}"

if [ -n "${failed}" ] || [ -n "${extra}" ]; then
  state=failure
  list="${failed}${failed:+${extra:+,}}${extra}"
  prefix="FAIL(${list})"
elif [ "${resolve_res}" != "success" ]; then
  state=error
  prefix="resolve ${resolve_res}"
elif [ "${cancelled}" -gt 0 ]; then
  echo "run cancelled: no status written"
  exit 0
else
  state=success
  prefix="ok${NOTE:+ ${NOTE}}"
fi
room=$(( 140 - ${#tail_txt} - 1 ))
desc="${prefix:0:${room}} ${tail_txt}"
post_status "${SHA}" "${CONTEXT:?context kell}" "${state}" "${desc}"
echo "status ${CONTEXT}: ${state}"
