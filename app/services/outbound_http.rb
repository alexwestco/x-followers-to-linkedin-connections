require "net/http"
require "json"

class OutboundHttp
  class Error < StandardError; end

  def self.call(url:, headers:, payload: nil)
    uri = URI(url)
    raise Error, "Research source must use HTTPS." unless uri.is_a?(URI::HTTPS)
    request = payload ? Net::HTTP::Post.new(uri) : Net::HTTP::Get.new(uri)
    headers.each { |key, value| request[key] = value }
    if payload
      request["Content-Type"] = "application/json"
      request.body = JSON.generate(payload)
    end
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = 5
    http.read_timeout = 20
    http.write_timeout = 10
    # Never follow redirects with credentials. Bound the complete operation too.
    response = Timeout.timeout(28) { http.request(request) }
    unless response.code == "200"
      message = case response.code
      when "400", "422" then "Research source rejected the search filters."
      when "401", "403" then "Research source authentication failed. Check the server API key."
      when "402" then "Research source has insufficient credit."
      when "429" then "Research source is rate limited. Please retry shortly."
      else "Research source is unavailable. Please retry."
      end
      raise Error, message
    end
    body = JSON.parse(response.body)
    raise Error, "Research source returned an unreadable response." unless body.is_a?(Hash)
    { body: body, cost_usd: response["X-Treg-Cost-Micro"].to_f / 1_000_000, call_id: response["X-Treg-Call-Id"] }
  rescue JSON::ParserError
    raise Error, "Research source returned invalid JSON. Please retry."
  rescue Timeout::Error, IOError, SystemCallError, OpenSSL::SSL::SSLError, SocketError
    raise Error, "Research source connection timed out or failed. Please retry."
  end
end
