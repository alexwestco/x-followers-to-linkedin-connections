class LinkedinBridgeFollowerMatch
  def self.direct(profile)
    links = [profile["bio"], profile["website"]].flat_map do |text|
      text.to_s.scan(%r{(?:https?://)?(?:www\.)?linkedin\.com/in/[a-z0-9_%\-]+}i)
    end.filter_map { |url| ProfileUrl.linkedin(url) }.uniq
    return unless links.one?

    { url: links.first, name: profile["name"], confidence: 100, evidence: ["LinkedIn profile linked directly from this X profile."] }
  end

  def self.from_candidates(profile, candidates)
    source_name = normalize(profile["name"])
    return unless source_name.split.length >= 2

    matches = candidates.filter_map do |candidate|
      next if candidate["hidden"] == true
      next unless normalize(candidate["name"]) == source_name
      url = ProfileUrl.linkedin(candidate["linkedinUrl"])
      next unless url
      if candidate["source"] == "google"
        description = normalize(candidate["description"]).delete(" ")
        brands = profile["bio"].to_s.scan(/@([a-zA-Z][a-zA-Z0-9_]{3,})/).flatten
        brands.concat(profile["bio"].to_s.scan(/(?:at|building|founder of|founder at)\s+([A-Z][A-Za-z0-9]*(?: [A-Z][A-Za-z0-9]*){0,2})/).flatten)
        begin
          host = URI.parse(profile["website"].to_s).host.to_s.sub(/\Awww\./, "")
          brands << host.split(".").first if host.present? && !%w[t.co linktr.ee linkedin.com twitter.com x.com youtube.com github.com].include?(host)
        rescue URI::InvalidURIError
          nil
        end
        brand = brands.find do |value|
          token = normalize(value).delete(" ")
          token.length >= 4 && !%w[building founder entrepreneur freelance stealth software linkedin twitter].include?(token) && description.include?(token)
        end
        next unless brand
        evidence = ["Full name matches the Google result title.", "X profile and Google result both identify #{brand.to_s.first(200)}."]
      else
        companies = Array(candidate["currentPositions"] || candidate["currentPosition"] || candidate["experience"]).filter_map do |position|
          next unless position.is_a?(Hash)
          company = position["company"]
          position["companyName"] || (company.is_a?(Hash) ? company["name"] : company)
        end
        companies << candidate["companyName"]
        company = companies.compact.find do |value|
          text = normalize(value)
          text.length >= 4 && !%w[selfemployed freelance stealth].include?(text.delete(" ")) &&
            " #{normalize(profile["bio"])} ".include?(" #{text} ")
        end
        next unless company
        evidence = ["Full name matches exactly.", "X bio and LinkedIn both identify #{company.to_s.first(200)}."]
      end
      { url: url, name: candidate["name"], confidence: 95,
        image_url: candidate["pictureUrl"] || candidate["photoUrl"], evidence: evidence }
    end.uniq { |match| match[:url] }
    matches.first if matches.one?
  end

  def self.searchable?(profile)
    normalize(profile["name"]).split.length >= 2
  end

  def self.normalize(value)
    value.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^\p{L}\p{N}\s]/, " ").split.join(" ")
  end
end
