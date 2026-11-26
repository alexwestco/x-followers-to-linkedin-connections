require "uri"
require "ipaddr"
class ProfileUrl
  def self.public_url(value)
    uri = URI.parse(value.to_s.strip)
    return unless %w[http https].include?(uri.scheme) && uri.host.present? && uri.userinfo.nil?
    return if uri.host == "localhost" || uri.host.end_with?(".local", ".localhost")
    begin
      ip = IPAddr.new(uri.host.delete_prefix("[").delete_suffix("]"))
      return if ip.private? || ip.loopback? || ip.link_local?
    rescue IPAddr::InvalidAddressError
      # DNS hosts are used only as links/images, never fetched by the server.
    end
    uri.to_s
  rescue URI::InvalidURIError
    nil
  end

  def self.linkedin(value)
    value = "https://#{value}" unless value.to_s.match?(%r{\Ahttps?://}i)
    url = public_url(value)
    return unless url
    uri = URI(url)
    return unless uri.host.match?(/\A(?:[a-z]{2}\.|www\.)?linkedin\.com\z/i)
    segment = uri.path[%r{\A/in/([^/]+)/?\z}i, 1]
    return unless segment
    slug = URI.decode_uri_component(segment)
    return unless slug.valid_encoding? && slug.match?(/\A[\p{L}\p{M}\p{N}_-]+\z/)
    "https://www.linkedin.com/in/#{URI.encode_uri_component(slug)}"
  end
end
