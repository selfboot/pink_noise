#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
AUDIO_DIR="${ROOT_DIR}/DriftNoise/AudioSamples"

for tool in ffmpeg ffprobe; do
  command -v "${tool}" >/dev/null || { printf '%s is required\n' "${tool}" >&2; exit 69; }
done

files=(
  rain thunder ocean wind summer_night forest_stream campfire forest_morning
  fan train cabin air_conditioner quiet_cafe warm_laundry
)

for name in "${files[@]}"; do
  path="${AUDIO_DIR}/${name}.m4a"
  [[ -f "${path}" ]] || { printf 'Missing %s\n' "${path}" >&2; exit 66; }

  sample_rate="$(ffprobe -v error -select_streams a:0 -show_entries stream=sample_rate -of csv=p=0 "${path}")"
  channels="$(ffprobe -v error -select_streams a:0 -show_entries stream=channels -of csv=p=0 "${path}")"
  codec="$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "${path}")"
  profile="$(ffprobe -v error -select_streams a:0 -show_entries stream=profile -of csv=p=0 "${path}")"
  bitrate="$(ffprobe -v error -select_streams a:0 -show_entries stream=bit_rate -of csv=p=0 "${path}")"
  duration="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "${path}")"
  [[ "${sample_rate}" == "48000" ]] || { printf '%s sample rate is %s\n' "${name}" "${sample_rate}" >&2; exit 1; }
  [[ "${channels}" == "2" ]] || { printf '%s is not stereo\n' "${name}" >&2; exit 1; }
  [[ "${codec}" == "aac" && "${profile}" == "LC" ]] \
    || { printf '%s is not AAC-LC (%s/%s)\n' "${name}" "${codec}" "${profile}" >&2; exit 1; }
  awk -v value="${bitrate}" 'BEGIN { exit !(value >= 155000 && value <= 175000) }' \
    || { printf '%s bitrate is outside the conservative 160 kbps band: %s\n' "${name}" "${bitrate}" >&2; exit 1; }

  minimum=55
  case "${name}" in fan|train|cabin|air_conditioner|quiet_cafe|warm_laundry) minimum=120 ;; esac
  awk -v value="${duration}" -v minimum="${minimum}" 'BEGIN { exit !(value >= minimum) }' \
    || { printf '%s is too short: %ss\n' "${name}" "${duration}" >&2; exit 1; }

  summary="$(ffmpeg -hide_banner -nostats -i "${path}" -filter_complex ebur128=peak=true -f null - 2>&1 | tail -n 14)"
  loudness="$(printf '%s\n' "${summary}" | awk '/I:/{value=$2} END{print value}')"
  true_peak="$(printf '%s\n' "${summary}" | awk '/Peak:/{value=$2} END{print value}')"

  awk -v value="${loudness}" 'BEGIN { exit !(value >= -22.1 && value <= -18.0) }' \
    || { printf '%s loudness is outside -22.1…-18.0 LUFS: %s\n' "${name}" "${loudness}" >&2; exit 1; }
  awk -v value="${true_peak}" 'BEGIN { exit !(value <= -2.0) }' \
    || { printf '%s true peak is above -2.0 dBTP: %s\n' "${name}" "${true_peak}" >&2; exit 1; }

  printf '%-16s duration=%7.2fs bitrate=%6.1fkbps loudness=%6.1f LUFS peak=%5.1f dBTP\n' \
    "${name}" "${duration}" "$(awk -v value="${bitrate}" 'BEGIN { print value / 1000 }')" \
    "${loudness}" "${true_peak}"
done

campfire_zero_crossing="$(
  ffmpeg -hide_banner -nostats -i "${AUDIO_DIR}/campfire.m4a" \
    -af 'astats=metadata=0:reset=0' -f null - 2>&1 \
    | awk '/Zero crossings rate:/{value=$NF} END{print value}'
)"
awk -v value="${campfire_zero_crossing}" 'BEGIN { exit !(value <= 0.08) }' \
  || { printf 'campfire transient density regressed: zero-crossing rate %s\n' "${campfire_zero_crossing}" >&2; exit 1; }
if ffmpeg -hide_banner -nostats -i "${AUDIO_DIR}/campfire.m4a" \
  -af 'silencedetect=noise=-50dB:d=0.12' -f null - 2>&1 \
  | grep -q 'silence_start'; then
  printf 'campfire contains a perceptible short dropout\n' >&2
  exit 1
fi

thunder_early_low_band_peak="$(
  ffmpeg -hide_banner -nostats -ss 2 -t 7 -i "${AUDIO_DIR}/thunder.m4a" \
    -af 'lowpass=f=220,asetnsamples=n=48000:p=1,astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.RMS_level' \
    -f null - 2>&1 \
    | awk -F= '/RMS_level=/{if (!seen || $2 > peak) peak=$2; seen=1} END{print peak}'
)"
awk -v value="${thunder_early_low_band_peak}" 'BEGIN { exit !(value >= -17.5) }' \
  || { printf 'thunder has no clear low-frequency rumble in seconds 2–9: %s dBFS\n' "${thunder_early_low_band_peak}" >&2; exit 1; }

# A continuous bass rumble alone can pass the low-band checks. The first
# clap also needs an audible rise above the rain on small speakers.
ffmpeg -hide_banner -nostats -t 8 -i "${AUDIO_DIR}/thunder.m4a" \
  -af 'highpass=f=280,highpass=f=280,lowpass=f=1200,asetnsamples=n=48000:p=1,astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.RMS_level' \
  -f null - 2>&1 \
  | awk -F= '/RMS_level=/ {
      if (!count++) first = peak = $2
      if ($2 > peak) peak = $2
    } END { exit !(count >= 2 && peak - first >= 4) }' \
  || { printf 'thunder opening lacks a distinct midrange clap\n' >&2; exit 1; }

for start_second in 0 25 50 75; do
  thunder_quarter_peak="$(
    ffmpeg -hide_banner -nostats -ss "${start_second}" -t 25 \
      -i "${AUDIO_DIR}/thunder.m4a" \
      -af 'lowpass=f=220,asetnsamples=n=240000:p=1,astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.RMS_level' \
      -f null - 2>&1 \
      | awk -F= '/RMS_level=/{if (!seen || $2 > peak) peak=$2; seen=1} END{print peak}'
  )"
  awk -v value="${thunder_quarter_peak}" 'BEGIN { exit !(value >= -22.5) }' \
    || { printf 'thunder has a rain-only 25-second quarter starting at %ss: %s dBFS\n' \
      "${start_second}" "${thunder_quarter_peak}" >&2; exit 1; }
done

printf 'Campfire smoothness/dropout and thunder-rumble cadence checks passed.\n'
for name in "${files[@]}"; do
  silence="$(ffmpeg -hide_banner -nostats -i "${AUDIO_DIR}/${name}.m4a" \
    -af 'silencedetect=noise=-48dB:d=0.15' -f null - 2>&1)"
  if [[ "$silence" == *silence_start* ]]; then
    printf '%s contains a perceptible short dropout\n' "${name}" >&2
    exit 1
  fi

  duration="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "${AUDIO_DIR}/${name}.m4a")"
  tail_start="$(awk -v value="${duration}" 'BEGIN { print value - 3 }')"
  head_rms="$({
    ffmpeg -hide_banner -nostats -t 3 -i "${AUDIO_DIR}/${name}.m4a" \
      -af 'astats=metadata=0:reset=0' -f null - 2>&1
  } | awk '/RMS level dB:/{value=$NF} END{print value}')"
  tail_rms="$({
    ffmpeg -hide_banner -nostats -ss "${tail_start}" -t 3 -i "${AUDIO_DIR}/${name}.m4a" \
      -af 'astats=metadata=0:reset=0' -f null - 2>&1
  } | awk '/RMS level dB:/{value=$NF} END{print value}')"
  awk -v first="${head_rms}" -v last="${tail_rms}" \
    'BEGIN { delta=first-last; if (delta<0) delta=-delta; exit !(delta <= 6) }' \
    || { printf '%s loop endpoints differ by more than 6 dB (%s vs %s)\n' \
      "${name}" "${head_rms}" "${tail_rms}" >&2; exit 1; }
  printf '%-16s loop endpoint RMS=%6.1f/%6.1f dBFS\n' \
    "${name}" "${head_rms}" "${tail_rms}"
done

printf 'Scene masters contain no perceptible short dropouts and have compatible loop endpoints.\n'
printf 'Validated 14 offline 48 kHz stereo AAC-LC masters for bitrate, duration, loudness and true peak.\n'
