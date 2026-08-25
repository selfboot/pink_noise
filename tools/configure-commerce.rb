#!/usr/bin/env ruby

require "bigdecimal"
require "digest"
require "json"
require "net/http"
require "open3"
require "uri"

$stdout.sync = true

APP_ID = ENV.fetch("ASC_APP_ID", "6804721972")
PRODUCT_ID = "com.daemonzhao.driftnoise.pro.lifetime"
USA_PRICE = BigDecimal("6.99")
CHINA_PRICE = BigDecimal("38.00")
APPLY = ARGV.include?("--apply")
REVIEW_SCREENSHOT_PATH = ENV.fetch(
  "DRIFT_REVIEW_SCREENSHOT_PATH",
  File.expand_path("../Product/Implementation-QA/paywall.png", __dir__)
)
ALTOOL = ENV.fetch(
  "ALTOOL_PATH",
  "/Applications/Xcode.app/Contents/SharedFrameworks/ContentDelivery.framework/Resources/altool"
)

def abort_with(message)
  warn "[commerce] #{message}"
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
TOKEN = jwt_output.scan(/[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/).max_by(&:length)
abort_with("altool did not return a JWT") unless TOKEN

def request_json(method, path, params: {}, payload: nil, allow_not_found: false)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  uri.query = URI.encode_www_form(params) unless params.empty?
  request = method.new(uri)
  request["Authorization"] = "Bearer #{TOKEN}"
  request["Accept"] = "application/json"
  if payload
    request["Content-Type"] = "application/json"
    request.body = JSON.generate(payload)
  end
  response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(request) }
  return nil if allow_not_found && response.is_a?(Net::HTTPNotFound)
  return {} if response.body.to_s.empty? && response.is_a?(Net::HTTPSuccess)

  body = JSON.parse(response.body)
  return body if response.is_a?(Net::HTTPSuccess)

  abort_with("App Store Connect API #{response.code} for #{path}: #{JSON.pretty_generate(body)}")
end

def get_json(path, params = {})
  request_json(Net::HTTP::Get, path, params: params)
end

def get_json_or_nil(path, params = {})
  request_json(Net::HTTP::Get, path, params: params, allow_not_found: true)
end

def post_json(path, payload)
  request_json(Net::HTTP::Post, path, payload: payload)
end

def patch_json(path, payload)
  request_json(Net::HTTP::Patch, path, payload: payload)
end

def upload_asset_part(operation, file_data)
  uri = URI(operation.fetch("url"))
  offset = operation.fetch("offset")
  length = operation.fetch("length")
  part = file_data.byteslice(offset, length)
  abort_with("invalid review screenshot upload range") unless part&.bytesize == length

  request = Net::HTTPGenericRequest.new(operation.fetch("method"), true, true, uri.request_uri)
  operation.fetch("requestHeaders", []).each do |header|
    request[header.fetch("name")] = header.fetch("value")
  end
  request.body = part
  response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https") { |http| http.request(request) }
  return if response.is_a?(Net::HTTPSuccess)

  abort_with("review screenshot upload failed: HTTP #{response.code} #{response.body}")
end

def all_pages(path, params = {})
  output = []
  next_path = path
  next_params = params
  while next_path
    body = get_json(next_path, next_params)
    output.concat(body.fetch("data", []))
    link = body.dig("links", "next")
    next_path = link && URI(link).request_uri
    next_params = {}
  end
  output
end

def product
  all_pages("/v1/apps/#{APP_ID}/inAppPurchasesV2", "limit" => 200).find do |item|
    item.dig("attributes", "productId") == PRODUCT_ID
  end
end

def matching_price_point(product_id, territory, target)
  all_pages(
    "/v2/inAppPurchases/#{product_id}/pricePoints",
    "filter[territory]" => territory,
    "fields[inAppPurchasePricePoints]" => "customerPrice,territory",
    "limit" => 8000
  ).find do |item|
    raw = item.dig("attributes", "customerPrice")
    raw && BigDecimal(raw.to_s) == target
  rescue ArgumentError
    false
  end
end

item = product
unless item
  puts "CREATE product=#{PRODUCT_ID} type=NON_CONSUMABLE"
  if APPLY
    item = post_json(
      "/v2/inAppPurchases",
      data: {
        type: "inAppPurchases",
        attributes: {
          name: "Drift Pro Lifetime",
          productId: PRODUCT_ID,
          inAppPurchaseType: "NON_CONSUMABLE",
          familySharable: false,
          reviewNote: "One-time purchase that permanently unlocks all Drift Pro sounds, mixing controls, saved scenes, timers and Shortcuts. The app also retains a free offline noise experience."
        },
        relationships: { app: { data: { type: "apps", id: APP_ID } } }
      }
    ).fetch("data")
  end
end

if item
  product_id = item.fetch("id")
  puts "product_id=#{product_id} state=#{item.dig("attributes", "state") || "unknown"}"

  localizations = all_pages(
    "/v2/inAppPurchases/#{product_id}/inAppPurchaseLocalizations",
    "limit" => 200
  )
  [
    { locale: "en-US", name: "Drift Pro Lifetime", description: "Unlock every Pro sound, mix and saved scene forever." },
    { locale: "zh-Hans", name: "Drift Pro 永久版", description: "永久解锁全部 Pro 声音、混音和场景。" }
  ].each do |metadata|
    next if localizations.any? { |current| current.dig("attributes", "locale") == metadata.fetch(:locale) }
    puts "CREATE localization=#{metadata.fetch(:locale)}"
    next unless APPLY
    post_json(
      "/v1/inAppPurchaseLocalizations",
      data: {
        type: "inAppPurchaseLocalizations",
        attributes: metadata,
        relationships: { inAppPurchaseV2: { data: { type: "inAppPurchases", id: product_id } } }
      }
    )
  end

  schedule = get_json_or_nil("/v2/inAppPurchases/#{product_id}/relationships/iapPriceSchedule")&.fetch("data", nil)
  unless schedule
    usa_point = matching_price_point(product_id, "USA", USA_PRICE)
    china_point = matching_price_point(product_id, "CHN", CHINA_PRICE)
    abort_with("could not find USA USD #{USA_PRICE.to_s("F")} price point") unless usa_point
    abort_with("could not find China CNY #{CHINA_PRICE.to_s("F")} price point") unless china_point
    puts "CREATE price_schedule USA=#{USA_PRICE.to_s("F")} CHN=#{CHINA_PRICE.to_s("F")}"
    if APPLY
      usa_price_id = "${drift-lifetime-usa-initial-price}"
      china_price_id = "${drift-lifetime-china-initial-price}"
      post_json(
        "/v1/inAppPurchasePriceSchedules",
        data: {
          type: "inAppPurchasePriceSchedules",
          relationships: {
            inAppPurchase: { data: { type: "inAppPurchases", id: product_id } },
            manualPrices: {
              data: [
                { type: "inAppPurchasePrices", id: usa_price_id },
                { type: "inAppPurchasePrices", id: china_price_id }
              ]
            },
            baseTerritory: { data: { type: "territories", id: "USA" } }
          }
        },
        included: [
          {
            type: "inAppPurchasePrices",
            id: usa_price_id,
            attributes: { startDate: nil },
            relationships: {
              inAppPurchaseV2: { data: { type: "inAppPurchases", id: product_id } },
              inAppPurchasePricePoint: { data: { type: "inAppPurchasePricePoints", id: usa_point.fetch("id") } }
            }
          },
          {
            type: "inAppPurchasePrices",
            id: china_price_id,
            attributes: { startDate: nil },
            relationships: {
              inAppPurchaseV2: { data: { type: "inAppPurchases", id: product_id } },
              inAppPurchasePricePoint: { data: { type: "inAppPurchasePricePoints", id: china_point.fetch("id") } }
            }
          }
        ]
      )
    end
  end

  availability = get_json_or_nil("/v2/inAppPurchases/#{product_id}/inAppPurchaseAvailability")
  unless availability&.dig("data", "id")
    territories = all_pages("/v1/territories", "limit" => 200).map { |territory| territory.fetch("id") }
    puts "CREATE availability=#{territories.length}_territories"
    if APPLY
      post_json(
        "/v1/inAppPurchaseAvailabilities",
        data: {
          type: "inAppPurchaseAvailabilities",
          attributes: { availableInNewTerritories: true },
          relationships: {
            availableTerritories: { data: territories.map { |id| { type: "territories", id: id } } },
            inAppPurchase: { data: { type: "inAppPurchases", id: product_id } }
          }
        }
      )
    end
  end

  review_screenshot = get_json_or_nil("/v2/inAppPurchases/#{product_id}/appStoreReviewScreenshot")
  unless review_screenshot&.dig("data", "id")
    abort_with("review screenshot not found: #{REVIEW_SCREENSHOT_PATH}") unless File.file?(REVIEW_SCREENSHOT_PATH)
    puts "CREATE review_screenshot=#{File.basename(REVIEW_SCREENSHOT_PATH)}"
    if APPLY
      file_data = File.binread(REVIEW_SCREENSHOT_PATH)
      screenshot = post_json(
        "/v1/inAppPurchaseAppStoreReviewScreenshots",
        data: {
          type: "inAppPurchaseAppStoreReviewScreenshots",
          attributes: {
            fileName: File.basename(REVIEW_SCREENSHOT_PATH),
            fileSize: file_data.bytesize
          },
          relationships: {
            inAppPurchaseV2: { data: { type: "inAppPurchases", id: product_id } }
          }
        }
      ).fetch("data")
      screenshot.fetch("attributes").fetch("uploadOperations").each do |operation|
        upload_asset_part(operation, file_data)
      end
      screenshot_id = screenshot.fetch("id")
      patch_json(
        "/v1/inAppPurchaseAppStoreReviewScreenshots/#{screenshot_id}",
        data: {
          type: "inAppPurchaseAppStoreReviewScreenshots",
          id: screenshot_id,
          attributes: {
            uploaded: true,
            sourceFileChecksum: Digest::MD5.hexdigest(file_data)
          }
        }
      )

      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 120
      loop do
        current = get_json("/v1/inAppPurchaseAppStoreReviewScreenshots/#{screenshot_id}").fetch("data")
        state = current.dig("attributes", "assetDeliveryState", "state")
        break if state == "COMPLETE"
        abort_with("review screenshot processing failed") if state == "FAILED"
        abort_with("review screenshot processing timed out: #{state}") if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
        sleep 2
      end
    end
  end

  refreshed = product
  puts "final_product_id=#{refreshed.fetch("id")} final_state=#{refreshed.dig("attributes", "state") || "unknown"} localizations=#{localizations.map { |current| current.dig("attributes", "locale") }.sort.join(",")} price_schedule=#{schedule ? "yes" : "no"} availability=#{availability&.dig("data", "id") ? "yes" : "no"} review_screenshot=#{review_screenshot&.dig("data", "id") ? "yes" : "no"}"
end
