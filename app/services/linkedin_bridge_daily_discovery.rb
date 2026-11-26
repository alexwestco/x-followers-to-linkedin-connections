require "securerandom"
require "set"

class LinkedinBridgeDailyDiscovery
  PAGE_LIMIT = 10 # Resume through background jobs until every page is read.
  PROFILE_LIMIT = 300
  MONTHLY_MATCH_LIMIT = 100
  LEASE = 10.minutes
  class AccountChanged < StandardError; end
  class EndUnconfirmed < OutboundHttp::Error; end

  def self.configured?
    ENV["TREG_TOKEN"].present?
  end

  def self.enabled?(account)
    configured? && account.discovery_enabled? && account.x_username.present?
  end

  def self.due?(account)
    enabled?(account) && (account.snapshot_username != account.x_username.downcase ||
      account.snapshot_completed_at.nil? || account.snapshot_completed_at <= 24.hours.ago ||
      account.discovery_runs.where(x_username: account.x_username.downcase).where(status: %w[pending partial running failed]).exists?)
  end

  def self.retry_delay(attempts)
    [30.seconds, 2.minutes, 10.minutes, 1.hour][(attempts - 1).clamp(0, 3)]
  end

  def self.call(account_id)
    new(account_id).call
  end

  def initialize(account_id)
    @account = LinkedinBridgeAccount.find_by(id: account_id)
  end

  def call
    return unless @account && self.class.due?(@account)
    @owner = @account.x_username.downcase
    @today = Time.current.in_time_zone(@account.timezone).to_date
    @run = @account.discovery_runs.where(x_username: @owner).where(status: %w[pending partial running failed]).order(:checked_on).first ||
      @account.discovery_runs.find_or_create_by!(x_username: @owner, checked_on: @today)
    @confirming_end = @run.error_code == "confirming_end"
    @confirmation_cursor = @run.snapshot_cursor
    return unless claim
    @source = LinkedinBridgeDiscoverySource.new(@run)
    unless @run.snapshot_complete?
      unless discover
        finish("partial")
        LinkedinBridgeDailyDiscoveryJob.set(wait: 2.seconds).perform_later(@account.id)
        return @run.reload
      end
    end
    match_pending unless @run.baseline?
    finish("completed")
    # Intermediate working data is needed for crash recovery, then can be discarded.
    @run.update!(snapshot_ids: [], candidate_profiles: {}, snapshot_cursor: nil)
    @run.reload
  rescue OutboundHttp::Error => error
    code = error.is_a?(EndUnconfirmed) ? "confirming_end" : (error.is_a?(LinkedinBridgeDiscoverySource::InvalidResponse) ? "invalid_response" : "source_unavailable")
    finish("failed", code)
    Rails.logger.warn("Daily follower discovery failed account_id=#{@account.id} error_class=#{error.class} reason=#{error.is_a?(LinkedinBridgeDiscoverySource::InvalidResponse) ? error.message : "source_unavailable"}")
    LinkedinBridgeDailyDiscoveryJob.set(wait: error.is_a?(EndUnconfirmed) ? 30.seconds : self.class.retry_delay(@run.reload.attempts)).perform_later(@account.id)
    @run.reload
  rescue AccountChanged
    finish("failed", "account_changed")
    @run.reload
  rescue StandardError
    finish("failed", "internal_error")
    raise
  end

  private

  def claim
    @run.with_lock do
      return false if @run.status == "completed"
      delay = @run.error_code == "confirming_end" ? 30.seconds : self.class.retry_delay(@run.attempts)
      return false if @run.status == "failed" && @run.completed_at && @run.completed_at + delay > Time.current
      return false if @run.status == "running" && @run.claimed_at && @run.claimed_at > LEASE.ago
      @token = SecureRandom.uuid
      @run.update!(status: "running", claim_token: @token, claimed_at: Time.current,
        attempts: @run.attempts + 1, error_code: nil,
        baseline: @run.pages_checked.zero? ? (@account.snapshot_username != @owner || @account.snapshot_completed_at.nil?) : @run.baseline)
    end
    true
  end

  def verify_account!
    @account.reload
    raise AccountChanged unless @account.x_username.to_s.downcase == @owner && @account.discovery_enabled? && @run.reload.claim_token == @token
    @run.update_column(:claimed_at, Time.current) if @run.claimed_at < 1.minute.ago
  end

  def month_scope
    start = Time.current.in_time_zone(@account.timezone).beginning_of_month
    start...start.advance(months: 1)
  end

  def research_budget
    [PROFILE_LIMIT - @account.followers.where(owner_x_username: @owner, checked_at: month_scope).count, 0].max
  end

  def discover
    previous = @account.snapshot_username == @owner ? @account.follower_snapshot_ids.to_set : Set.new
    collected = @run.snapshot_ids.to_set
    candidates = @run.candidate_profiles.dup
    budget = research_budget
    PAGE_LIMIT.times do
      verify_account!
      cursor = @run.snapshot_cursor
      page = @source.followers(cursor: cursor)
      found = @run.followers_found
      page[:items].each do |profile|
        id = profile.fetch("id").to_s
        raise LinkedinBridgeDiscoverySource::InvalidResponse, "Missing follower ID" unless id.match?(/\A\d+\z/)
        next unless collected.add?(id)
        next if @run.baseline? || previous.include?(id)
        found += 1
        candidates[id] = profile if candidates.size < budget && profile["handle"].present?
      end
      next_cursor = page[:cursor]
      raise LinkedinBridgeDiscoverySource::InvalidResponse, "Repeated follower cursor" if next_cursor.present? && next_cursor == cursor
      if next_cursor.blank? && page[:expected].to_i > 0 && collected.size < page[:expected] * 0.95
        raise LinkedinBridgeDiscoverySource::InvalidResponse, "Follower list ended before expected audience was covered"
      end
      confirm_end = next_cursor.blank? && page[:expected].to_i.positive? && !(@confirming_end && @confirmation_cursor == cursor)
      @account.with_lock do
        verify_account!
        @run.update!(expected_followers: page[:expected], snapshot_ids: collected.to_a, candidate_profiles: candidates, snapshot_cursor: confirm_end ? cursor : next_cursor,
          followers_found: found, pages_checked: @run.pages_checked + 1, claimed_at: Time.current, attempts: (next_cursor.present? ? 0 : @run.attempts))
        if next_cursor.blank? && !confirm_end
          # Never replace a complete snapshot with a failed/unfinished scan.
          @account.update!(follower_snapshot_ids: collected.to_a, snapshot_username: @owner, snapshot_completed_at: Time.current)
          @run.update!(snapshot_complete: true)
        end
      end
      raise EndUnconfirmed, "Confirming end of follower list" if confirm_end
      return true if next_cursor.blank?
    end
    false
  end

  def match_pending
    @run.candidate_profiles.each_value do |initial|
      break if research_budget <= 0
      break if @account.followers.where(owner_x_username: @owner, status: "matched", matched_at: month_scope).count >= MONTHLY_MATCH_LIMIT
      verify_account!
      follower = @account.followers.find_or_initialize_by(owner_x_username: @owner, x_username: initial.fetch("handle"))
      next if follower.checked_at.present?
      follower.assign_attributes(profile: initial, discovered_on: @run.checked_on, status: "pending")
      follower.save!
      # Count attempts before network calls so retries cannot exceed the monthly budget.
      follower.update!(checked_at: Time.current, status: "review", evidence: ["No unique, corroborated LinkedIn match found."])
      @run.increment!(:profiles_checked)
      existing = @account.invitations.find_by("LOWER(x_username) = ?", follower.x_username)
      if existing
        follower.update!(status: "matched", linkedin_bridge_invitation: existing, linkedin_url: existing.linkedin_url,
          linkedin_name: existing.linkedin_name, confidence: existing.confidence)
        next
      end
      profile = initial
      match = LinkedinBridgeFollowerMatch.direct(profile)
      unless match
        if profile["bio"].blank? || !LinkedinBridgeFollowerMatch.searchable?(profile)
          hydrated = @source.profile(follower.x_username)
          profile = profile.merge(hydrated) if hydrated
          follower.update!(profile: profile)
        end
        match = LinkedinBridgeFollowerMatch.direct(profile)
      end
      if !match && LinkedinBridgeFollowerMatch.searchable?(profile)
        match = LinkedinBridgeFollowerMatch.from_candidates(profile, @source.candidates(profile))
      end
      verify_account!
      save_match(follower, match) if match
    end
  end

  def save_match(follower, match)
    @account.with_lock do
      verify_account!
      invitation = @account.invitations.find_or_initialize_by(linkedin_url: match.fetch(:url))
      newly_created = invitation.new_record?
      if newly_created
        invitation.assign_attributes(x_username: follower.x_username, linkedin_name: match[:name].to_s.first(200),
          confidence: match[:confidence], discovered_on: follower.discovered_on)
        invitation.save!
      end
      follower.update!(status: "matched", linkedin_bridge_invitation: invitation, linkedin_url: invitation.linkedin_url,
        linkedin_name: invitation.linkedin_name, confidence: match[:confidence], evidence: match[:evidence], matched_at: Time.current)
      @run.increment!(:matches_found) if newly_created
      LinkedinBridgeSchedule.call(@account) if newly_created
    end
  end

  def finish(status, error_code = nil)
    return unless @run && @token
    @run.with_lock do
      @run.update!({status: status, error_code: error_code, completed_at: Time.current, claim_token: nil}.merge(status == "partial" ? {attempts: 0} : {})) if @run.claim_token == @token
    end
  end
end
