#!/usr/bin/env bash
# KAP-816 kurzus-PDF gyártás (a korábbi course-pdf.yml inline logikája): a privát host exportálja a
# kurzusokat, a runner rendereli (pandoc + Typst, Docker), majd a privát host feltölti az Object Storage-ba.
# Futtatás a workspace gyökeréből (src/ = privát checkout), run-logged alatt — a kimenet DB-tartalmat
# is hordozhat, ezért kizárólag a titkosított logba kerül.
# Env: EDGE_HOST, EDGE_USER, PRIVATE_HOST, PRIVATE_USER, SLUG (opcionális)
set -euo pipefail
: "${EDGE_HOST:?}" "${EDGE_USER:?}" "${PRIVATE_HOST:?}" "${PRIVATE_USER:?}"
SLUG="${SLUG:-}"
if [ -n "${SLUG}" ] && ! [[ "${SLUG}" =~ ^[a-z0-9-]+$ ]]; then echo "invalid slug" >&2; exit 1; fi
REMOTE_SRC=/tmp/kapibari-course-pdf
REMOTE_DATA=/tmp/kapibari-course-pdf-data
REMOTE_OUT=/tmp/kapibari-course-pdf-out
WORK="${RUNNER_TEMP:-/tmp}/course-pdf"
PROXY="ssh -i ${HOME}/.ssh/kapibari_edge -W %h:%p ${EDGE_USER}@${EDGE_HOST}"
rsh() { ssh -i ~/.ssh/kapibari_private -o "ProxyCommand=${PROXY}" "${PRIVATE_USER}@${PRIVATE_HOST}" "$@"; }
rcp() { scp -q -r -i ~/.ssh/kapibari_private -o "ProxyCommand=${PROXY}" "$@"; }
trap 'rsh "rm -rf ${REMOTE_SRC} ${REMOTE_DATA} ${REMOTE_OUT}" || true; rm -rf "${WORK}"' EXIT

ARGS=""
[ -z "${SLUG}" ] || ARGS="--slug ${SLUG}"
rsh "rm -rf ${REMOTE_SRC} ${REMOTE_DATA} ${REMOTE_OUT}"
rcp src/deploy/course-pdf "${PRIVATE_USER}@${PRIVATE_HOST}:${REMOTE_SRC}"
rsh "bash ${REMOTE_SRC}/export.sh ${REMOTE_DATA} ${ARGS}"
mkdir -p "${WORK}/data" "${WORK}/out"
rcp "${PRIVATE_USER}@${PRIVATE_HOST}:${REMOTE_DATA}/courses.json" "${WORK}/data/courses.json"

docker build -q -t kapibari-course-pdf src/deploy/course-pdf
rc=0
# A hibás kurzus nem állítja le a többit: a manifest a sikeres kurzusokat tartalmazza.
docker run --rm --user "$(id -u):$(id -g)" \
  -e ASSET_BASE=https://kapibari.prodet.org/api/v1/assets/ -e TYPST_TIMEOUT=1800 -e RENDER_JOBS=2 \
  -v "${WORK}/data:/data:ro" -v "${WORK}/out:/out" \
  kapibari-course-pdf --fixture /data/courses.json --out /out ${ARGS} || rc=$?

test -f "${WORK}/out/manifest.json"
rcp "${WORK}/out" "${PRIVATE_USER}@${PRIVATE_HOST}:${REMOTE_OUT}"
# az upload.sh az utolsó lépésként törli a ${REMOTE_OUT}-ot
rsh "bash ${REMOTE_SRC}/upload.sh ${REMOTE_OUT}"
[ "${rc}" -eq 0 ] || { echo "render finished with errors (exit ${rc}); the successful courses were uploaded" >&2; exit 1; }
