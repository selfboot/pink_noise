#!/usr/bin/env ruby

require "json"
require "net/http"
require "open3"
require "uri"

APP_ID = ENV.fetch("ASC_APP_ID", "6804721972")
ALTOOL = ENV.fetch(
  "ALTOOL_PATH",
  "/Applications/Xcode.app/Contents/SharedFrameworks/ContentDelivery.framework/Resources/altool"
)

def abort_with(message)
  warn "[builds] #{message}"
  exit 1
end

jwt_output, jwt_status = Open3.capture2e(
  ALTOOL,
  "--generate-jwt",
  "--api-key", ENV.fetch("ASC_KEY_ID"),
  "--api-issuer", ENV.fetch("ASC_ISSUER_ID"),
  "--p8-file-path", ENV.fetch("ASC_KEY_PATH"),
  "--output-format", "json"
)
abort_with("could not generate App Store Connect JWT") unless jwt_status.success?
token = jwt_output.scan(/[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/).max_by(&:length)
abort_with("altool did not return a JWT") unless token

def get_json(token, url)
  uri = URI(url)
  request = Net::HTTP::Get.new(uri)
  request["Authorization"] = "Bearer #{token}"
  request["Accept"] = "application/json"
  response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(request) }
  abort_with("App Store Connect API #{response.code}") unless response.is_a?(Net::HTTPSuccess)
  JSON.parse(response.body)
end

builds = []
next_url = "https://api.appstoreconnect.apple.com/v1/builds?filter[app]=#{APP_ID}&fields[builds]=version,uploadedDate,processingState,expired&sort=-uploadedDate&limit=200"
while next_url
  payload = get_json(token, next_url)
  builds.concat(payload.fetch("data"))
  next_url = payload.dig("links", "next")
end

case ARGV.first
when "max"
  puts builds.map { |build| Integer(build.dig("attributes", "version"), 10) }.max || 0
when "status"
  requested = ARGV.fetch(1)
  matches = builds.select { |build| build.dig("attributes", "version") == requested }
  if matches.empty?
    puts "build=#{requested} state=NOT_FOUND"
    exit 2
  end
  matches.each do |build|
    attributes = build.fetch("attributes")
    puts [
      "build=#{attributes.fetch("version")}",
      "state=#{attributes.fetch("processingState")}",
      "expired=#{attributes.fetch("expired")}",
      "uploaded_at=#{attributes.fetch("uploadedDate")}",
      "id=#{build.fetch("id")}"
    ].join(" ")
  end
else
  abort_with("usage: app-store-builds.rb max | status BUILD_NUMBER")
end
