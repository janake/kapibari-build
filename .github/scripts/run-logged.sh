#!/usr/bin/env bash
# Parancs futtatása úgy, hogy a teljes stdout/stderr FÁJLBA megy (később age-titkosítva töltjük fel);
# a nyilvános logba csak a címke, a kilépőkód és az idő kerül.
# Használat: run-logged.sh <címke> <parancs> [arg...]
# Env: CI_LOG_DIR (alap: $RUNNER_TEMP/ci-logs)
set -uo pipefail
label="${1:?címke kell}"; shift
[[ "${label}" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "::error::bad label"; exit 2; }
dir="${CI_LOG_DIR:-${RUNNER_TEMP:-/tmp}/ci-logs}"
mkdir -p "${dir}"
start=$(date +%s)
"$@" >> "${dir}/${label}.log" 2>&1
rc=$?
secs=$(( $(date +%s) - start ))
if [ "${rc}" -eq 0 ]; then
  echo "[${label}] ok (${secs}s)"
else
  echo "[${label}] FAILED exit=${rc} (${secs}s) — details: encrypted log artifact"
fi
exit "${rc}"
