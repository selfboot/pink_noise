#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "open3"
require "rubygems"
require "shellwords"
require "uri"

APP_ID = ENV.fetch("ASC_APP_ID", "6804721972")
EXPECTED_APP_ID = "6804721972"
PRIVACY_URL = "https://github.com/selfboot/pink_noise/blob/main/PRIVACY.md"
SUPPORT_URL = "https://github.com/selfboot/pink_noise/issues"
ENV_FILE = ENV.fetch(
  "ASC_ENV_FILE",
  "/Users/daemonzhao/.config/apple-release/teams/4Z5Z5TE9EX/asc.env.sh"
)
ALTOOL = "/Applications/Xcode.app/Contents/SharedFrameworks/ContentDelivery.framework/Resources/altool"

abort "refusing to operate on unexpected app ID #{APP_ID}" unless APP_ID == EXPECTED_APP_ID

if File.file?(ENV_FILE)
  File.foreach(ENV_FILE) do |line|
    match = line.match(/\A\s*(?:export\s+)?(ASC_KEY_PATH|ASC_KEY_ID|ASC_ISSUER_ID)=(.+?)\s*\z/)
    ENV[match[1]] ||= Shellwords.split(match[2]).first if match
  end
end

jwt_output, jwt_status = Open3.capture2e(
  ALTOOL,
  "--generate-jwt",
  "--api-key", ENV.fetch("ASC_KEY_ID"),
  "--api-issuer", ENV.fetch("ASC_ISSUER_ID"),
  "--p8-file-path", ENV.fetch("ASC_KEY_PATH"),
  "--output-format", "json"
)
abort "could not generate App Store Connect JWT" unless jwt_status.success?
token = jwt_output.scan(/[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/).max_by(&:length)
abort "altool did not return a JWT" unless token

def request_json(token, method, path, payload: nil)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  request = method.new(uri)
  request["Authorization"] = "Bearer #{token}"
  request["Accept"] = "application/json"
  if payload
    request["Content-Type"] = "application/json"
    request.body = JSON.generate(payload)
  end
  response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(request) }
  body = response.body.to_s.empty? ? {} : JSON.parse(response.body)
  abort "App Store Connect #{response.code}: #{JSON.pretty_generate(body)}" unless response.is_a?(Net::HTTPSuccess)
  body
end

versions = request_json(
  token,
  Net::HTTP::Get,
  "/v1/apps/#{APP_ID}/appStoreVersions?filter%5Bplatform%5D=IOS&limit=200"
).fetch("data")
version = versions.max_by { |item| Gem::Version.new(item.dig("attributes", "versionString")) }
abort "no iOS App Store version found" unless version

localizations = request_json(
  token,
  Net::HTTP::Get,
  "/v1/appStoreVersions/#{version.fetch("id")}/appStoreVersionLocalizations?limit=200"
).fetch("data")
abort "no App Store localizations found" if localizations.empty?

localizations.each do |localization|
  id = localization.fetch("id")
  request_json(
    token,
    Net::HTTP::Patch,
    "/v1/appStoreVersionLocalizations/#{id}",
    payload: {
      data: {
        type: "appStoreVersionLocalizations",
        id: id,
        attributes: {
          supportUrl: SUPPORT_URL
        }
      }
    }
  )
end

app_infos = request_json(
  token,
  Net::HTTP::Get,
  "/v1/apps/#{APP_ID}/appInfos?limit=200"
).fetch("data")
app_info = app_infos.first
abort "no App Store app info found" unless app_info

info_localizations = request_json(
  token,
  Net::HTTP::Get,
  "/v1/appInfos/#{app_info.fetch("id")}/appInfoLocalizations?limit=200"
).fetch("data")
abort "no App Store app-info localizations found" if info_localizations.empty?

info_localizations.each do |localization|
  id = localization.fetch("id")
  request_json(
    token,
    Net::HTTP::Patch,
    "/v1/appInfoLocalizations/#{id}",
    payload: {
      data: {
        type: "appInfoLocalizations",
        id: id,
        attributes: { privacyPolicyUrl: PRIVACY_URL }
      }
    }
  )
end

verified = request_json(
  token,
  Net::HTTP::Get,
  "/v1/appStoreVersions/#{version.fetch("id")}/appStoreVersionLocalizations?limit=200"
).fetch("data")
verified_info = request_json(
  token,
  Net::HTTP::Get,
  "/v1/appInfos/#{app_info.fetch("id")}/appInfoLocalizations?limit=200"
).fetch("data")

puts JSON.pretty_generate(
  version: version.dig("attributes", "versionString"),
  versionLocalizations: verified.map do |item|
    {
      locale: item.dig("attributes", "locale"),
      supportUrl: item.dig("attributes", "supportUrl")
    }
  end,
  appInfoLocalizations: verified_info.map do |item|
    {
      locale: item.dig("attributes", "locale"),
      privacyPolicyUrl: item.dig("attributes", "privacyPolicyUrl")
    }
  end
)
