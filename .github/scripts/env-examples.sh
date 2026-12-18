#!/usr/bin/env bash
# A .env.example fájlok csak placeholder értéket tartalmazhatnak (a privát ci.yml `checks` job
# régi inline lépése). A nyilvános logba CSAK a találatszám kerül; a fájlnevek a titkosított logba.
# Futtatás a privát checkout gyökerében (cd src).
set -uo pipefail
dir="${CI_LOG_DIR:-${RUNNER_TEMP:-/tmp}/ci-logs}"
mkdir -p "${dir}"
bad=0
while IFS= read -r f; do
  if grep -inE \
    -e '(api[_-]?key|secret|client[_-]?secret|private[_-]?key|password|passwd|token)[[:space:]]*[:=][[:space:]]*['\''"]?[A-Za-z0-9/_+=.\-]{20,}['\''"]?' \
    -e 'AKIA[0-9A-Z]{16}' -e 'ASIA[0-9A-Z]{16}' -e 'gh[pousr]_[A-Za-z0-9]{36}' \
    -e '-----BEGIN (RSA|EC|OPENSSH|DSA) PRIVATE KEY-----' "${f}" >/dev/null 2>&1; then
    echo "${f}" >> "${dir}/env-examples-offenders.txt"
    bad=$((bad + 1))
  fi
done < <(find . -type f -name '.env.example' -not -path '*/node_modules/*' -not -path '*/target/*')
echo "env-examples offending=${bad}"
[ "${bad}" -eq 0 ]
