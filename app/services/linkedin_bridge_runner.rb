require "digest"
require "securerandom"

class LinkedinBridgeRunner
  class Conflict < StandardError; end
  FINAL_STATUSES = %w[sent skipped failed uncertain].freeze
  FAILURE_CODES = %w[already_connected invitation_pending login_required checkpoint account_mismatch identity_unavailable ui_changed recipient_unavailable rate_limited delivery_unknown tab_closed connection_lost api_changed session_permission_required].freeze

  def self.digest(value)
    Digest::SHA256.hexdigest(value.to_s)
  end

  def self.issue_pair_code(account)
    code = SecureRandom.urlsafe_base64(32)
    account.with_lock do
      account.update!(pair_code_digest: digest(code), pair_code_expires_at: 10.minutes.from_now)
    end
    code
  end

  def self.pair(code:, profile_url:, name:)
    account = LinkedinBridgeAccount.find_by(pair_code_digest: digest(code))
    return unless account
    account.with_lock do
      return unless account.pair_code_digest == digest(code) && account.pair_code_expires_at&.future?
      profile = LinkedinBridgeInvitation.new(linkedin_url: profile_url, discovered_on: Date.current)
      profile.valid?
      return if profile.errors[:linkedin_url].any?
      token = SecureRandom.urlsafe_base64(48)
      account.update!(runner_token_digest: digest(token), runner_token_expires_at: 30.days.from_now,
        pair_code_digest: nil, pair_code_expires_at: nil, linkedin_profile_url: profile.linkedin_url,
        linkedin_name: name.to_s.truncate(200), connection_status: "connected", sending_enabled: false,
        runner_last_seen_at: Time.current, runner_transport: "session")
      account.events.create!(kind: "linkedin_connected", details: { profile_url: account.linkedin_profile_url })
      { token: token, profile_url: account.linkedin_profile_url }
    end
  end

  def initialize(account)
    @account = account
  end

  def heartbeat(profile_url:, state: "connected", transport: "session", now: Time.current)
    @account.with_lock do
      matches = profile_url.to_s == @account.linkedin_profile_url
      status = matches && state == "connected" && transport == "session" ? "connected" : "reconnect_required"
      attributes = { connection_status: status, runner_last_seen_at: now, runner_transport: transport == "session" ? "session" : "legacy" }
      attributes[:sending_enabled] = false if status != "connected"
      @account.update!(attributes)
      status
    end
  end

  def claim(now: Time.current)
    @account.with_lock do
      expire_claims(now)
      return unless @account.sending_enabled? && @account.connection_status == "connected" && @account.runner_transport == "session"
      return if @account.invitations.where(status: %w[leased sending]).exists?
      if @account.invitations.queued.where("scheduled_at < ?", now - 2.minutes).exists?
        @account.invitations.queued.where("scheduled_at < ?", now - 2.minutes).update_all(manually_scheduled: false)
        LinkedinBridgeSchedule.call(@account, now: now, resume: true)
      end
      return if @account.next_dispatch_at && @account.next_dispatch_at > now
      return if used_today(now) >= limit_today(now)
      invitation = @account.invitations.queued.where("scheduled_at <= ?", now).order(:scheduled_at, :id).first
      return unless invitation && (invitation.manually_scheduled? || within_window?(now))
      token = SecureRandom.urlsafe_base64(32)
      invitation.update!(status: "leased", claim_digest: self.class.digest(token), lease_expires_at: now + 3.minutes)
      { id: invitation.id, linkedin_url: invitation.linkedin_url, profile_url: @account.linkedin_profile_url,
        claim_token: token, lease_expires_at: invitation.lease_expires_at }
    end
  end

  def start(id:, token:, now: Time.current)
    @account.with_lock do
      invitation = claimed(id, token)
      raise Conflict unless invitation.status == "leased" && invitation.lease_expires_at > now &&
        @account.sending_enabled? && @account.connection_status == "connected" && @account.runner_transport == "session" && (invitation.manually_scheduled? || within_window?(now)) &&
        used_today(now) < limit_today(now)
      limit = limit_today(now)
      invitation.update!(status: "sending", started_at: now, lease_expires_at: now + 3.minutes)
      span = minutes(@account.end_time) - minutes(@account.start_time)
      interval = [span * 60 / [limit - 1, 1].max, 60].max
      @account.update!(next_dispatch_at: now + interval)
      invitation
    end
  end

  def complete(id:, token:, status:, failure_code: nil, now: Time.current)
    raise Conflict unless FINAL_STATUSES.include?(status)
    @account.with_lock do
      invitation = claimed(id, token)
      # A repeated completion is idempotent; never send again because its response was lost.
      return invitation if invitation.status == status && FINAL_STATUSES.include?(invitation.status)
      raise Conflict unless %w[leased sending].include?(invitation.status) || (invitation.status == "uncertain" && status == "sent" && invitation.started_at.present?)
      raise Conflict if status == "sent" && !%w[sending uncertain].include?(invitation.status)
      code = FAILURE_CODES.include?(failure_code) ? failure_code : nil
      invitation.update!(status: status, sent_at: status == "sent" ? now : nil, failure_code: code, lease_expires_at: nil)
      if %w[login_required checkpoint account_mismatch identity_unavailable rate_limited ui_changed api_changed session_permission_required].include?(code) || status == "uncertain"
        @account.update!(sending_enabled: false, connection_status: %w[login_required checkpoint account_mismatch identity_unavailable session_permission_required].include?(code) ? "reconnect_required" : @account.connection_status)
      end
      invitation
    end
  end

  private

  def claimed(id, token)
    invitation = @account.invitations.find(id)
    unless token.present? && invitation.claim_digest.present? && ActiveSupport::SecurityUtils.secure_compare(invitation.claim_digest, self.class.digest(token))
      raise Conflict
    end
    invitation
  end

  def expire_claims(now)
    @account.invitations.where(status: "leased").where("lease_expires_at < ?", now).update_all(status: "queued", claim_digest: nil, lease_expires_at: nil, updated_at: now)
    expired = @account.invitations.where(status: "sending").where("lease_expires_at < ?", now)
    if expired.exists?
      expired.update_all(status: "uncertain", failure_code: "delivery_unknown", lease_expires_at: nil, updated_at: now)
      @account.update!(sending_enabled: false)
    end
  end

  def within_window?(now)
    local = now.in_time_zone(@account.timezone)
    return false if @account.weekdays_only? && (local.saturday? || local.sunday?)
    current = local.hour * 60 + local.min
    current >= minutes(@account.start_time) && current <= minutes(@account.end_time)
  end

  def used_today(now)
    local = now.in_time_zone(@account.timezone)
    @account.invitations.where(started_at: local.beginning_of_day...local.beginning_of_day.advance(days: 1)).count
  end

  def limit_today(now)
    @account.invite_limit(@account.invitations.queued.count + @account.invitations.where(status: "leased").count + used_today(now))
  end

  def minutes(value)
    hour, minute = value.split(":").map(&:to_i)
    hour * 60 + minute
  end
end
