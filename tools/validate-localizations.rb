#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "pathname"

root = Pathname.new(__dir__).parent
locales = {
  "en" => root.join("DriftNoise/en.lproj/Localizable.strings"),
  "zh-Hans" => root.join("DriftNoise/zh-Hans.lproj/Localizable.strings")
}

def decoded_strings_key(raw)
  JSON.parse(%("#{raw}"))
rescue JSON::ParserError
  raw
end

def table_keys(path)
  path.read.scan(/^"((?:\\.|[^"])*)"\s*=/).flatten.map { |raw| decoded_strings_key(raw) }
end

tables = locales.transform_values { |path| table_keys(path) }
errors = []

reference = tables.fetch("en").sort
tables.each do |locale, keys|
  duplicates = keys.tally.select { |_key, count| count > 1 }.keys
  errors << "#{locale}: duplicate keys: #{duplicates.join(', ')}" unless duplicates.empty?

  missing = reference - keys
  extra = keys - reference
  errors << "#{locale}: missing keys: #{missing.join(', ')}" unless missing.empty?
  errors << "#{locale}: extra keys: #{extra.join(', ')}" unless extra.empty?
end

swift_files = root.glob("DriftNoise/**/*.swift")
source_keys = []
literal_call = /(?:Text|Label|Button|Section|Picker|Link|navigationTitle|accessibilityLabel|accessibilityHint|alert|confirmationDialog)\(\s*"((?:\\.|[^"])*)"/
app_localized = /AppLocalization\.string\(\s*"((?:\\.|[^"])*)"/

swift_files.each do |path|
  source = path.read
  (source.scan(literal_call).flatten + source.scan(app_localized).flatten).each do |raw|
    next if raw.include?("\\(")
    source_keys << decoded_strings_key(raw)
  end

  next if path.basename.to_s == "SoundModels.swift"

  source.each_line.with_index(1) do |line, line_number|
    if line.include?("String(localized:")
      errors << "#{path.relative_path_from(root)}:#{line_number}: use AppLocalization.string so the in-app language is respected"
    end
  end
end

source_keys.uniq.sort.each do |key|
  locales.each_key do |locale|
    errors << "#{locale}: UI key missing from table: #{key}" unless tables.fetch(locale).include?(key)
  end
end

if errors.empty?
  puts "Localization validation passed: #{reference.count} matched keys across #{locales.keys.join(' and ')}."
  exit 0
end

warn errors.join("\n")
exit 1
