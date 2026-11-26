require "digest"

class LinkedinBridgeDiscoverySource
  class InvalidResponse < OutboundHttp::Error; end

  def initialize(run)
    @run = run
  end

  def followers(cursor: nil)
    params = { screen_name: @run.x_username }
    params[:cursor] = cursor if cursor.present?
    body = request("tikhub.x.twitter-web-fetch-user-followers", params, "0.001", query: true)
    data = body["data"]
    raise InvalidResponse, "Invalid follower response" unless body["code"].to_i == 200 && data.is_a?(Hash) && data["status"] == "ok" && data["followers"].is_a?(Array)
    items = data["followers"]
    raise InvalidResponse, "Invalid follower page" unless items.length <= 500 && items.all? { |item| item.is_a?(Hash) && (item["user_id"] || item["id"]).to_s.match?(/\A\d+\z/) }
    cursor = data["next_cursor"].presence
    raise InvalidResponse, "Invalid follower cursor" unless cursor.nil? || (cursor.is_a?(String) && cursor.length < 10_000)
    raise InvalidResponse, "Missing follower cursor" if data["more_users"] == true && cursor.nil?
    expected = Integer((data["followers_count"] || @run.expected_followers || owner_follower_count).to_s, exception: false)
    raise InvalidResponse, "Missing follower count" unless expected.is_a?(Integer) && expected >= 0
    { items: items.map { |item| normalize_profile(item) }, cursor: cursor, expected: expected }
  end

  def profile(handle)
    body = request("anyapi.x.user.profile", { handle: handle }, "0.0005")
    output = body["output"]
    data = output["data"] if output.is_a?(Hash) && output["found"] != false
    return unless data.is_a?(Hash) && self.handle(data) == handle

    normalize_profile(data)
  end

  def candidates(profile)
    name = profile.fetch("name").to_s.gsub('"', " ").strip
    query = "site:linkedin.com/in/ \"#{name}\""
    body = request("anyapi.google.serp.organic", { query: query, limit: 10 }, "0.0009")
    output = body["output"]
    data = output.is_a?(Hash) ? (output["data"] || output) : nil
    rows = data.is_a?(Hash) ? (data["organic"] || data["organicResults"] || data["results"]) : nil
    raise InvalidResponse, "Invalid Google search response" unless rows.is_a?(Array) && rows.all? { |row| row.is_a?(Hash) }

    rows.first(10).filter_map do |row|
      url = ProfileUrl.linkedin(row["link"] || row["url"])
      next unless url
      { "linkedinUrl" => url, "name" => row["title"].to_s.split(/\s+[–—|\-]\s+/).first.to_s,
        "description" => [row["title"], row["snippet"], row["description"]].compact.join(" "), "source" => "google" }
    end
  end

  private

  def owner_follower_count
    body = request("anyapi.x.user.profile", {handle: @run.x_username}, "0.0005")
    output = body["output"]
    profile = output["data"] if output.is_a?(Hash) && output["found"] != false
    return unless profile.is_a?(Hash) && handle(profile) == @run.x_username
    count = Integer((profile["followersCount"] || profile["followers_count"] || profile["followerCount"]).to_s, exception: false)
    @run.update!(expected_followers: count) if count && count >= 0
    count
  end

  def request(endpoint, params, ceiling, query: false)
    digest = Digest::SHA256.hexdigest(JSON.generate(params))
    headers = { "X-Treg-Token" => ENV.fetch("TREG_TOKEN"), "X-Treg-Route-Max-Cost" => ceiling,
      "Idempotency-Key" => "bridge-discovery-#{@run.id}-#{endpoint}-#{digest}-attempt#{@run.attempts}" }
    headers["X-Treg-Org"] = ENV["TREG_ORG"] if ENV["TREG_ORG"].present?
    url = "https://treg.to/call/#{endpoint}"
    url += "?#{URI.encode_www_form(params)}" if query
    result = OutboundHttp.call(url: url, headers: headers, payload: (params unless query))
    @run.increment!(:cost_usd, result[:cost_usd].to_f)
    result.fetch(:body)
  end

  def handle(profile)
    value = (profile["username"] || profile["handle"] || profile["screen_name"]).to_s.downcase
    value if value.match?(/\A[a-z0-9_]{1,15}\z/)
  end

  def normalize_profile(profile)
    {
      "id" => (profile["id"] || profile["user_id"] || profile["id_str"] || profile["rest_id"]).to_s, "handle" => handle(profile), "name" => (profile["name"] || profile["displayName"]).to_s.first(200),
      "bio" => (profile["bio"] || profile["description"]).to_s.first(2000),
      "website" => profile["website"].to_s.first(2048), "location" => profile["location"].to_s.first(300),
      "image_url" => safe_image(profile["avatarUrl"] || profile["profile_image"])
    }
  end

  def safe_image(value)
    ProfileUrl.public_url(value) if value.is_a?(String) && value.start_with?("https://")
  end
end
