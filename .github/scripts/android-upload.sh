#!/usr/bin/env bash
# Az APK és a version.json feltöltése az OCI Object Storage-ba (PAR URL-ekkel) — a privát
# build-android.yml feltöltő lépésének portja. Futtatás: src/kapibari-mobile mappából, run-logged alatt
# (a curl hibaüzenete URL-t tartalmazhat: a kimenet kizárólag a titkosított logba kerül).
# Env: OCI_OBJECT_STORAGE_PUT_URL, OCI_APKS_PAR_URL (opcionális), APP_VERSION, BUILD_NUMBER, SHA
set -euo pipefail
apk_file="$(find android/app/build/outputs/apk/release -maxdepth 1 -name '*.apk' | head -1)"
test -n "${apk_file}"
test -n "${OCI_OBJECT_STORAGE_PUT_URL:-}"
[[ "${SHA:-}" =~ ^[0-9a-f]{40}$ ]]
# Gyökér APK (backward compat — meglévő letöltő linkek).
curl --fail --show-error --silent --request PUT \
  --header "Cache-Control: no-cache, no-store, must-revalidate" \
  --upload-file "${apk_file}" "${OCI_OBJECT_STORAGE_PUT_URL}"
echo "root apk uploaded"

if ! PAR_BASE="$(bash ../scripts/ci/oci-par-put.sh resolve)"; then
  echo "no bucket-level PAR (OCI_APKS_PAR_URL): stable/ apk and version.json skipped"
  exit 0
fi
export PAR_BASE

node -e "const fs=require('fs');fs.writeFileSync('version.json',JSON.stringify({version:process.env.APP_VERSION,versionCode:Number(process.env.BUILD_NUMBER),buildNumber:Number(process.env.BUILD_NUMBER),commit:process.env.SHA,builtAt:new Date().toISOString(),channel:'stable',apk:'kapibari-mobile-android-preview.apk'},null,2)+'\n');"
if ! bash ../scripts/ci/oci-par-put.sh put "stable/kapibari-mobile-android-preview.apk" "${apk_file}" application/vnd.android.package-archive; then
  if [ -z "${OCI_APKS_PAR_URL:-}" ]; then
    echo "single-object PAR only: stable/ apk and version.json skipped (OCI_APKS_PAR_URL needed)"
    exit 0
  fi
  echo "stable/ apk upload FAILED"
  exit 1
fi
bash ../scripts/ci/oci-par-put.sh put "version.json" version.json application/json
bash ../scripts/ci/oci-par-put.sh put "stable/version.json" version.json application/json
echo "stable/ apk + version.json uploaded"
