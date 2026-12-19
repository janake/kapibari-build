#!/usr/bin/env bash
# KAP-832 ask-archive futtatása a privát hoston (a korábbi ask-archive.yml inline logikája).
# A munka a hoston fut (deploy/ask-archive/run.sh); az SSH-lánc az edge jump hoston át megy.
# Futtatás a workspace gyökeréből (src/ = privát checkout), run-logged alatt.
# Env: EDGE_HOST, EDGE_USER, PRIVATE_HOST, PRIVATE_USER, MAX_DAYS
set -euo pipefail
: "${EDGE_HOST:?}" "${EDGE_USER:?}" "${PRIVATE_HOST:?}" "${PRIVATE_USER:?}"
MAX_DAYS="${MAX_DAYS:-31}"
[[ "${MAX_DAYS}" =~ ^[0-9]{1,3}$ ]]
REMOTE_SRC=/tmp/kapibari-ask-archive
PROXY="ssh -i ${HOME}/.ssh/kapibari_edge -W %h:%p ${EDGE_USER}@${EDGE_HOST}"
rsh() { ssh -i ~/.ssh/kapibari_private -o "ProxyCommand=${PROXY}" "${PRIVATE_USER}@${PRIVATE_HOST}" "$@"; }
trap 'rsh "rm -rf ${REMOTE_SRC}" || true' EXIT
rsh "rm -rf ${REMOTE_SRC}"
scp -q -r -i ~/.ssh/kapibari_private -o "ProxyCommand=${PROXY}" src/deploy/ask-archive "${PRIVATE_USER}@${PRIVATE_HOST}:${REMOTE_SRC}"
rsh "bash ${REMOTE_SRC}/run.sh ${MAX_DAYS}"
