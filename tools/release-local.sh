#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
umask 077

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
ORIGINAL_ARGUMENTS=("$@")
PROJECT_PATH="${ROOT_DIR}/DriftNoise.xcodeproj"
SCHEME="DriftNoise"
TEAM_ID="4Z5Z5TE9EX"
EXPORT_OPTIONS="${ROOT_DIR}/.github/export-options/app-store-connect-ios.plist"
PACKAGE_CACHE_DIR="${ROOT_DIR}/build/app-store-connect/SourcePackages"
DEFAULT_ASC_ENV_FILE="${HOME}/.config/apple-release/teams/${TEAM_ID}/asc.env.sh"
SHARED_SIGNING_WRAPPER="${APPLE_RELEASE_SIGNING_WRAPPER:-${HOME}/Documents/apple-release-tools/bin/with-apple-signing}"

MARKETING_VERSION=""
BUILD_NUMBER=""
UPLOAD=false
ASSUME_YES=false
OUTPUT_DIR=""

info() { printf '[release] %s\n' "$*"; }
die() { printf '[release] error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: tools/release-local.sh --version VERSION --build NUMBER [--upload] [--yes]

Archives DriftNoise with the same local App Store Connect flow as puzzle_ios:
validate build number, archive, export an IPA, then explicitly upload it.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) MARKETING_VERSION="${2:?--version requires a value}"; shift 2 ;;
    --build) BUILD_NUMBER="${2:?--build requires a value}"; shift 2 ;;
    --output-dir) OUTPUT_DIR="${2:?--output-dir requires a value}"; shift 2 ;;
    --upload) UPLOAD=true; shift ;;
    --archive-only) UPLOAD=false; shift ;;
    --yes) ASSUME_YES=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

[[ "${MARKETING_VERSION}" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] \
  || die "--version must contain two or three numeric components"
[[ "${BUILD_NUMBER}" =~ ^[1-9][0-9]*$ ]] || die "--build must be a positive integer"

if [[ "${APPLE_RELEASE_SIGNING_ACTIVE:-}" != "1" \
      && -x "${SHARED_SIGNING_WRAPPER}" ]] \
      && "${SHARED_SIGNING_WRAPPER}" --team "${TEAM_ID}" --configured; then
  exec "${SHARED_SIGNING_WRAPPER}" \
    --team "${TEAM_ID}" \
    --require both \
    -- "$0" "${ORIGINAL_ARGUMENTS[@]}"
fi

if [[ -z "${ASC_KEY_PATH:-}" && -f "${DEFAULT_ASC_ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  source "${DEFAULT_ASC_ENV_FILE}"
fi

for required_name in ASC_KEY_PATH ASC_KEY_ID ASC_ISSUER_ID; do
  [[ -n "${!required_name:-}" ]] || die "${required_name} is not configured"
done
[[ -f "${ASC_KEY_PATH}" ]] || die "App Store Connect key file was not found"
[[ -f "${EXPORT_OPTIONS}" ]] || die "missing ExportOptions plist"
plutil -lint "${EXPORT_OPTIONS}" >/dev/null

if [[ -z "${OUTPUT_DIR}" ]]; then
  RELEASE_TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
  OUTPUT_DIR="${ROOT_DIR}/build/app-store-connect/${MARKETING_VERSION}-${BUILD_NUMBER}-${RELEASE_TIMESTAMP}"
fi

ARCHIVE_PATH="${OUTPUT_DIR}/archives/DriftNoise-iOS.xcarchive"
EXPORT_PATH="${OUTPUT_DIR}/export/ios"
DERIVED_DATA_PATH="${OUTPUT_DIR}/DerivedData"

if [[ "${UPLOAD}" == true ]]; then
  ASC_APP_ID=6804721972 ruby "${ROOT_DIR}/tools/app-store-builds.rb" max \
    | { read -r current_max; [[ "${current_max}" =~ ^[0-9]+$ ]] || die "invalid App Store build response"; \
        (( BUILD_NUMBER > current_max )) || die "build ${BUILD_NUMBER} is not greater than App Store maximum ${current_max}"; \
        info "App Store Connect maximum iOS build: ${current_max}"; }
fi

info "release plan"
printf '  version: %s\n  build:   %s\n  action:  %s\n  output:  %s\n' \
  "${MARKETING_VERSION}" "${BUILD_NUMBER}" \
  "$([[ "${UPLOAD}" == true ]] && printf 'archive + upload' || printf 'archive only')" \
  "${OUTPUT_DIR}"

if [[ "${UPLOAD}" == true && "${ASSUME_YES}" != true ]]; then
  [[ -t 0 ]] || die "--upload requires an interactive terminal or --yes"
  read -r -p "Type UPLOAD to continue: " confirmation
  [[ "${confirmation}" == "UPLOAD" ]] || die "upload cancelled"
fi

info "generating Xcode project"
(cd "${ROOT_DIR}" && xcodegen generate)

info "validating release resources"
(cd "${ROOT_DIR}" && ruby tools/validate-localizations.rb && bash tools/validate_audio_manifest.sh)

mkdir -p "$(dirname "${ARCHIVE_PATH}")" "${EXPORT_PATH}" "${DERIVED_DATA_PATH}" "${PACKAGE_CACHE_DIR}"

AUTH_ARGS=(
  -allowProvisioningUpdates
  -authenticationKeyPath "${ASC_KEY_PATH}"
  -authenticationKeyID "${ASC_KEY_ID}"
  -authenticationKeyIssuerID "${ASC_ISSUER_ID}"
)

info "archiving iOS"
xcodebuild -quiet archive \
  -project "${PROJECT_PATH}" \
  -scheme "${SCHEME}" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "${ARCHIVE_PATH}" \
  -derivedDataPath "${DERIVED_DATA_PATH}" \
  -clonedSourcePackagesDirPath "${PACKAGE_CACHE_DIR}" \
  -onlyUsePackageVersionsFromResolvedFile \
  "${AUTH_ARGS[@]}" \
  "CURRENT_PROJECT_VERSION=${BUILD_NUMBER}" \
  "MARKETING_VERSION=${MARKETING_VERSION}"
[[ -d "${ARCHIVE_PATH}" ]] || die "archive was not produced"

if [[ "${UPLOAD}" != true ]]; then
  info "archive complete"
  exit 0
fi

info "exporting IPA"
xcodebuild -quiet -exportArchive \
  -archivePath "${ARCHIVE_PATH}" \
  -exportPath "${EXPORT_PATH}" \
  -exportOptionsPlist "${EXPORT_OPTIONS}" \
  "${AUTH_ARGS[@]}"

shopt -s nullglob
IPA_FILES=("${EXPORT_PATH}"/*.ipa)
shopt -u nullglob
[[ "${#IPA_FILES[@]}" -eq 1 ]] || die "expected exactly one IPA"

ALTOOL="$(xcode-select -p)/../SharedFrameworks/ContentDelivery.framework/Resources/altool"
[[ -x "${ALTOOL}" ]] || ALTOOL="$(xcrun --find altool)"
info "uploading $(basename "${IPA_FILES[0]}")"
"${ALTOOL}" \
  --upload-package "${IPA_FILES[0]}" \
  --platform ios \
  --api-key "${ASC_KEY_ID}" \
  --api-issuer "${ASC_ISSUER_ID}" \
  --p8-file-path "${ASC_KEY_PATH}" \
  --show-progress

info "upload complete; Apple is processing build ${BUILD_NUMBER}"
