#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "pathname"

root = Pathname.new(__dir__).parent
locales = %w[en de es fr ja ko zh-Hans zh-Hant]

def decoded_strings_key(raw)
  JSON.parse(%("#{raw}"))
rescue JSON::ParserError
  raw
end

def read_table(path, errors)
  unless path.file?
    errors << "#{path}: missing table"
    return {}
  end

  # plutil checks the actual Apple strings syntax but silently merges duplicate keys.
  keys = path.read.scan(/^\s*"((?:\\.|[^"])*)"\s*=/).flatten.map { |raw| decoded_strings_key(raw) }
  duplicates = keys.tally.select { |_key, count| count > 1 }.keys
  errors << "#{path}: duplicate keys: #{duplicates.join(', ')}" unless duplicates.empty?
  json, error, status = Open3.capture3("plutil", "-convert", "json", "-o", "-", path.to_s)
  unless status.success?
    errors << "#{path}: invalid strings file: #{error}#{json}"
    return {}
  end
  JSON.parse(json)
end

def placeholders(value)
  # Include the Siri token and allow numbered arguments to change order.
  value.scan(/\$\{[^}]+\}|%(?:\d+\$)?(?:lld|ld|.?)/).each_with_index.map do |token, i|
    token.match?(/\A%(?!\d+\$)/) ? token.sub("%", "%#{i + 1}$") : token
  end.sort
end

errors = []
def required_localizable_keys(paths, root, errors)
  keys = []
  literal_call = /(?:Text|TextField|Label|Button|Section|Picker|Link|ProgressView|navigationTitle|accessibilityLabel|accessibilityHint|alert|confirmationDialog|displayName|description|IntentDescription|TypeDisplayRepresentation|Parameter|SettingsRowLabel|SettingsActionLabel|SettingsPickerRow|jumpButton|sectionTitle|DriftEditorHeader)\(\s*(?:(?:name|title):\s*)?"((?:\\.|[^"])*)"/
  app_localized = /AppLocalization\.string\(\s*"((?:\\.|[^"])*)"/
  system_resource = /(?:LocalizedStringResource\s*=|shortTitle:)\s*"((?:\\.|[^"])*)"/

  paths.each do |path|
    source = path.read
    literals = [literal_call, app_localized, system_resource].flat_map { |pattern| source.scan(pattern).flatten }
    source.scan(/caseDisplayRepresentations[^=]*=\s*\[(.*?)\]/m).each do |body|
      literals.concat(body.first.scan(/\.\w+:\s*"((?:\\.|[^"])*)"/).flatten)
    end
    literals.each do |raw|
      next if raw.include?("\\(")
      key = decoded_strings_key(raw)
      # Layout-only whitespace is not user-facing copy.
      keys << key unless key.strip.empty?
    end
    source.scan(/\.result\(\s*dialog:\s*"((?:\\.|[^"])*)"/).flatten.each do |raw|
      keys << decoded_strings_key(raw.gsub(/\\\([^)]*\)/, "%@"))
    end

    # AppIntents are rendered by the system and intentionally use system locale.
    next if path.basename.to_s == "SoundModels.swift" || source.include?("import AppIntents")

    source.each_line.with_index(1) do |line, line_number|
      if line.include?("String(localized:")
        errors << "#{path.relative_path_from(root)}:#{line_number}: use AppLocalization.string so the in-app language is respected"
      end
    end
  end
  keys.uniq.sort
end

shared_intent = root.join("DriftControlsExtension/DriftControlIntent.swift")
app_files = root.glob("DriftNoise/**/*.swift") + [shared_intent]
extension_files = root.glob("DriftControlsExtension/**/*.swift")
shortcuts_source = root.join("DriftNoise/Shortcuts/DriftShortcuts.swift").read
shortcut_keys = shortcuts_source.scan(/phrases:\s*\[(.*?)\]/m).flat_map do |body|
  body.first.scan(/"((?:\\.|[^"])*)"/).flatten.map do |raw|
    decoded_strings_key(raw.gsub("\\(.applicationName)", '$' + '{applicationName}'))
  end
end

groups = {
  "App Localizable" => ["DriftNoise", "Localizable", required_localizable_keys(app_files, root, errors)],
  "Controls Localizable" => ["DriftControlsExtension", "Localizable", required_localizable_keys(extension_files, root, errors)],
  "App Shortcuts" => ["DriftNoise", "AppShortcuts", shortcut_keys],
  "App InfoPlist" => ["DriftNoise", "InfoPlist", %w[CFBundleDisplayName]],
  "Controls InfoPlist" => ["DriftControlsExtension", "InfoPlist", %w[CFBundleDisplayName]]
}

total_keys = 0
app_tables = {}
groups.each do |group, (directory, table, required_keys)|
  tables = locales.to_h do |locale|
    path = root.join(directory, "#{locale}.lproj", "#{table}.strings")
    [locale, read_table(path, errors)]
  end
  app_tables = tables if group == "App Localizable"
  reference = tables.fetch("en")
  total_keys += reference.count
  tables.each do |locale, entries|
    keys = entries.keys
    missing = reference.keys - keys
    extra = keys - reference.keys
    errors << "#{group}/#{locale}: missing keys: #{missing.join(', ')}" unless missing.empty?
    errors << "#{group}/#{locale}: extra keys: #{extra.join(', ')}" unless extra.empty?
    (required_keys - keys).each do |key|
      errors << "#{group}/#{locale}: UI key missing from table: #{key}"
    end
    entries.each do |key, value|
      if !value.is_a?(String) || value.strip.empty?
        errors << "#{group}/#{locale}: empty or invalid translation for #{key}"
      elsif placeholders(value) != placeholders(key)
        errors << "#{group}/#{locale}: placeholders do not match for #{key}"
      elsif group == "Controls Localizable" && app_tables[locale].key?(key) && app_tables[locale][key] != value
        errors << "#{group}/#{locale}: inconsistent with app for #{key}"
      end
    end
  end
end

if errors.empty?
  puts "Localization validation passed: #{total_keys} keys across #{locales.join(', ')} in app, controls and App Shortcuts."
  exit 0
end

warn errors.join("\n")
exit 1
