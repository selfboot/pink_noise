#!/bin/sh

set -eu

# Compare each file with its own final digest. A field-source hash anywhere in
# the manifest must not be enough to accept a stale or swapped master.
cd "${SRCROOT:-$(pwd)}"
/usr/bin/ruby -rjson -rdigest - <<'RUBY'
manifest = JSON.parse(File.read("Product/Audio-Generation-Manifest.json"))
generators = manifest.fetch("generators")
unless generators.map { |g| g.fetch("id") }.sort == %w[blue brown green grey pink white] &&
       generators.all? { |g| g["family"] == "noise" && g["implementationVersion"] == 2 }
  abort "error: Incomplete noise generator registration"
end

expected = %w[rain thunder ocean wind summer_night forest_stream campfire forest_morning
              fan train cabin air_conditioner quiet_cafe warm_laundry]
assets = manifest.fetch("recordedAssets")
abort "error: Incorrect scene list" unless assets.map { |a| a.fetch("id") }.sort == expected.sort
assets.each do |a|
  path = "DriftNoise/AudioSamples/#{a.fetch('id')}.m4a"
  unless a["file"] == path && File.file?(path) && Digest::SHA256.file(path).hexdigest == a["processedSHA256"]
    abort "error: Missing or changed scene master: #{path}"
  end
  unless a["fieldRecordingLicense"] == "CC0-1.0" && a["sourceURL"].to_s.start_with?("https://freesound.org/") &&
         %w[fieldRecordingSHA256 generatedWAVSHA256 sourcePreviewSHA256].all? { |key| /\A[a-f0-9]{64}\z/.match?(a[key].to_s) }
    abort "error: Incomplete audio provenance: #{path}"
  end
end

files = Dir.glob("DriftNoise/**/*", File::FNM_DOTMATCH).grep(/\.(wav|caf|aiff?|mp3|m4a|aac|flac|ogg)$/i)
abort "error: Undeclared audio resource" unless files.sort == assets.map { |a| a["file"] }.sort
puts "Validated 6 procedural generators and 14 field recording + Sound mixes."
RUBY
