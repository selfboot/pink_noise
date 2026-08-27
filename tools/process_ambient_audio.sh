#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if [[ $# -ne 2 ]]; then
  printf 'Usage: %s SOURCE_DIR OUTPUT_DIR\n' "$0" >&2
  exit 64
fi

SOURCE_DIR="$(cd "$1" && pwd -P)"
OUTPUT_DIR="$2"
TARGET_LUFS="-20"
TARGET_TRUE_PEAK="-3"
TARGET_BITRATE="${DRIFT_AUDIO_BITRATE:-160k}"

command -v ffmpeg >/dev/null || { printf 'ffmpeg is required\n' >&2; exit 69; }
mkdir -p "${OUTPUT_DIR}"

render() {
  local input_name="$1"
  local output_name="$2"
  local start_seconds="$3"
  local duration_seconds="$4"
  local pre_filter="$5"
  local bitrate="${6:-${TARGET_BITRATE}}"
  local input_path="${SOURCE_DIR}/${input_name}"
  local output_path="${OUTPUT_DIR}/${output_name}.m4a"

  [[ -f "${input_path}" ]] || { printf 'Missing source: %s\n' "${input_path}" >&2; exit 66; }
  printf '[audio] %s -> %s\n' "${input_name}" "${output_name}.m4a"

  ffmpeg -y -hide_banner -loglevel error \
    -ss "${start_seconds}" \
    -i "${input_path}" \
    -t "${duration_seconds}" \
    -af "${pre_filter},loudnorm=I=${TARGET_LUFS}:TP=${TARGET_TRUE_PEAK}:LRA=9" \
    -ar 48000 \
    -ac 2 \
    -c:a aac \
    -b:a "${bitrate}" \
    -movflags +faststart \
    "${output_path}"
}

render_campfire() {
  local input_path="${SOURCE_DIR}/spandau_campfire.mp3"
  local output_path="${OUTPUT_DIR}/campfire.m4a"
  [[ -f "${input_path}" ]] || { printf 'Missing source: %s\n' "${input_path}" >&2; exit 66; }
  printf '[audio] spandau_campfire.mp3 -> campfire.m4a\n'

  # Keep the stable middle of this long stereo recording. The previous short
  # source contained hundreds of hard, closely spaced crackles that sounded
  # like playback stalls after runtime gain. This source has a continuous
  # ember bed and needs only high-pass filtering plus loudness normalization.
  ffmpeg -y -hide_banner -loglevel error \
    -ss 30 \
    -i "${input_path}" \
    -t 180 \
    -af "highpass=f=35,loudnorm=I=-20:TP=-4:LRA=9" \
    -ar 48000 \
    -ac 2 \
    -c:a aac \
    -b:a "${TARGET_BITRATE}" \
    -movflags +faststart \
    "${output_path}"
}

# Existing CC0 recordings. The trims retain the previously reviewed stable
# sections while the common loudness target removes the 8–12 dB mismatch that
# made these scenes difficult to hear beside procedural noise colours.
render source_rain.mp3 rain 0 105 "highpass=f=35"
# The 235–335 s section opens with a clear rumble within a few seconds and
# contains five distinct storm events, avoiding the old 30-second rain-only
# opening while retaining natural quiet between strikes.
render source_thunder.mp3 thunder 235 100 "highpass=f=25,equalizer=f=100:t=q:w=8:g=-18,equalizer=f=300:t=q:w=8:g=-12"
render source_ocean.mp3 ocean 0 60 "highpass=f=25"
render source_wind.mp3 wind 0 60 "highpass=f=30"
render source_fan.mp3 fan 40 240 "highpass=f=25"
render source_train.mp3 train 10 190 "highpass=f=20"
render source_cabin.mp3 cabin 5 140 "highpass=f=25"
render source_air_conditioner.mp3 air_conditioner 4 185 "highpass=f=25"
render source_quiet_cafe.mp3 quiet_cafe 3 130 "highpass=f=35"
render source_warm_laundry.mp3 warm_laundry 4 130 "highpass=f=25"

# Additional real-world nature recordings selected from repeated categories in
# the leading sleep-sound apps. Longer stable excerpts reduce repetition; the
# runtime renderer applies an equal-power overlap at the loop boundary.
render summer_night.mp3 summer_night 0 150 "highpass=f=40"
render stream.mp3 forest_stream 0 60 "highpass=f=25"
render_campfire
render forest_birds.mp3 forest_morning 30 150 "highpass=f=40"

printf '[audio] rendered 14 recordings at %s / %s LUFS / %s dBTP\n' \
  "${TARGET_BITRATE}" "${TARGET_LUFS}" "${TARGET_TRUE_PEAK}"
