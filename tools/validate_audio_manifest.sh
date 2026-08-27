#!/bin/sh

set -eu

project_root=${SRCROOT:-$(pwd)}
manifest="$project_root/Product/Audio-Generation-Manifest.json"
audio_root="$project_root/DriftNoise/AudioSamples"

if [ ! -f "$manifest" ]; then
  echo "error: Missing audio provenance manifest: $manifest"
  exit 1
fi

/usr/bin/plutil -convert xml1 -o /dev/null "$manifest"

for generator in white pink brown green grey blue; do
  if ! /usr/bin/grep -q "\"$generator\"" "$manifest"; then
    echo "error: Audio manifest is missing procedural generator '$generator'"
    exit 1
  fi
done

expected_files="rain.m4a thunder.m4a ocean.m4a wind.m4a summer_night.m4a forest_stream.m4a campfire.m4a forest_morning.m4a fan.m4a train.m4a cabin.m4a air_conditioner.m4a quiet_cafe.m4a warm_laundry.m4a"
for filename in $expected_files; do
  path="$audio_root/$filename"
  if [ ! -f "$path" ]; then
    echo "error: Missing registered ambient audio: $path"
    exit 1
  fi
  digest=$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}')
  if ! /usr/bin/grep -q "$digest" "$manifest"; then
    echo "error: Ambient audio hash is not registered or changed: $filename ($digest)"
    exit 1
  fi
done

audio_count=$(/usr/bin/find "$project_root/DriftNoise" -type f \( \
  -iname '*.wav' -o -iname '*.caf' -o -iname '*.aif' -o -iname '*.aiff' \
  -o -iname '*.mp3' -o -iname '*.m4a' -o -iname '*.aac' \
\) -print | /usr/bin/wc -l | /usr/bin/tr -d ' ')

if [ "$audio_count" -ne 14 ]; then
  echo "error: Expected exactly 14 registered ambient files; found $audio_count"
  exit 1
fi

echo "Validated 6 procedural generators and 14 hash-registered CC0 ambient recordings."
