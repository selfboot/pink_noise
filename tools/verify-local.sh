#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
DESTINATION=""
OUTPUT_DIR=""

usage() {
  cat <<'EOF'
Usage: tools/verify-local.sh --destination 'platform=iOS Simulator,id=DEVICE_ID' [--output-dir PATH]

Validates localization and audio assets, regenerates the Xcode project, then
runs every Debug unit and UI test. Logs and the xcresult remain in the output
directory. This command does not sign, archive, or upload a release.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --destination) DESTINATION="${2:?--destination requires a value}"; shift 2 ;;
    --output-dir) OUTPUT_DIR="${2:?--output-dir requires a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage; exit 64 ;;
  esac
done

[[ -n "${DESTINATION}" ]] || { usage; exit 64; }
if [[ -z "${OUTPUT_DIR}" ]]; then
  OUTPUT_DIR="${ROOT_DIR}/build/verification/$(date -u +%Y%m%dT%H%M%SZ)"
fi
mkdir -p "${OUTPUT_DIR}"
OUTPUT_DIR="$(cd "${OUTPUT_DIR}" && pwd -P)"
[[ ! -e "${OUTPUT_DIR}/Tests.xcresult" ]] || {
  printf 'Choose a fresh output directory; Tests.xcresult already exists.\n' >&2
  exit 73
}

cd "${ROOT_DIR}"
ruby tools/validate-localizations.rb | tee "${OUTPUT_DIR}/localization.log"
bash tools/validate_audio_manifest.sh | tee "${OUTPUT_DIR}/audio-manifest.log"
bash tools/validate_audio_quality.sh | tee "${OUTPUT_DIR}/audio-quality.log"
xcodegen generate

printf 'Running all tests; log: %s\n' "${OUTPUT_DIR}/tests.log"
if ! xcodebuild test \
  -project DriftNoise.xcodeproj \
  -scheme DriftNoise \
  -configuration Debug \
  -destination "${DESTINATION}" \
  -derivedDataPath "${ROOT_DIR}/build/verification/DerivedData" \
  -clonedSourcePackagesDirPath "${ROOT_DIR}/build/app-store-connect/SourcePackages" \
  -onlyUsePackageVersionsFromResolvedFile \
  -disableAutomaticPackageResolution \
  -parallel-testing-enabled NO \
  -resultBundlePath "${OUTPUT_DIR}/Tests.xcresult" \
  CODE_SIGNING_ALLOWED=NO > "${OUTPUT_DIR}/tests.log" 2>&1; then
  tail -n 80 "${OUTPUT_DIR}/tests.log"
  exit 1
fi
tail -n 22 "${OUTPUT_DIR}/tests.log"
printf 'Validation passed. Results: %s\n' "${OUTPUT_DIR}"
