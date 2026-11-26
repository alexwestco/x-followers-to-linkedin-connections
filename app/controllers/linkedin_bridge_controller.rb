class LinkedinBridgeController < ApplicationController
  before_action :authenticate_bridge_user
  before_action :load_account

  def show
    invitations = @account.invitations.order(discovered_on: :desc, created_at: :asc).to_a
    @stored_images = LinkedinBridgeStoredImages.call(invitations)
    run = @account.discovery_runs.where(x_username: @account.x_username.to_s.downcase).order(checked_on: :desc).first
    followers = @account.followers.where(owner_x_username: @account.x_username.to_s.downcase, status: %w[pending review unmatched])
      .where.not(x_username: invitations.filter_map(&:x_username).map(&:downcase))
      .order(discovered_on: :desc, id: :asc).limit(300)
    render json: { account: account_json, invitations: invitations.map { |invitation| invitation_json(invitation) },
      discovered_followers: followers.map { |follower| { id: follower.id, x_username: follower.x_username,
        name: follower.profile["name"], x_image_url: follower.profile["image_url"], status: follower.status,
        discovered_on: follower.discovered_on } },
      discovery: { enabled: LinkedinBridgeDailyDiscovery.enabled?(@account), status: run&.status,
        checked_at: run&.completed_at, baseline: run&.baseline, pages_checked: run&.pages_checked,
        snapshot_size: @account.follower_snapshot_ids.size, snapshot_completed_at: @account.snapshot_completed_at, followers_found: run&.followers_found, profiles_checked: run&.profiles_checked,
        matches_found: run&.matches_found, error_code: run&.error_code } }
  end

  def update
    # Connection and sending state are deliberately not mass-assignable.
    @account.with_lock do
      previous_username = @account.x_username
      @account.update!(params.require(:account).permit(:x_username, :timezone, :invite_rate, :daily_limit, :start_time, :end_time, :weekdays_only))
      if @account.x_username.present? && @account.x_username != previous_username
        @account.events.create!(kind: "x_username_added", details: { x_username: @account.x_username })
      end
      LinkedinBridgeSchedule.call(@account)
    end
    render json: { account: account_json }
  rescue ActiveRecord::RecordInvalid => error
    render json: { errors: error.record.errors.full_messages }, status: :unprocessable_entity
  end

  def create_invitation
    attributes = params.require(:invitation).permit(:linkedin_url, :linkedin_name, :x_username, :confidence)
    @account.with_lock do
      @invitation = @account.invitations.create!(attributes.merge(discovered_on: Time.current.in_time_zone(@account.timezone).to_date))
      LinkedinBridgeSchedule.call(@account)
    end
    render json: invitation_json(@invitation), status: :created
  rescue ActiveRecord::RecordInvalid => error
    render json: { errors: error.record.errors.full_messages }, status: :unprocessable_entity
  end

  def update_invitation
    @account.with_lock do
      @invitation = @account.invitations.find(params[:id])
      attributes = params.require(:invitation)
      if attributes.key?(:scheduled_at)
        unless @invitation.status == "queued"
          return render json: { error: "Only queued invitations can be rescheduled." }, status: :conflict
        end
        begin
          scheduled = Time.iso8601(attributes[:scheduled_at].to_s)
        rescue ArgumentError
          return render json: { error: "Choose a valid date and time." }, status: :unprocessable_entity
        end
        if scheduled <= Time.current
          return render json: { error: "Choose a future date and time." }, status: :unprocessable_entity
        end
        zone = ActiveSupport::TimeZone[@account.timezone]
        day = scheduled.in_time_zone(zone).beginning_of_day
        others = @account.invitations.where.not(id: @invitation.id)
        reserved = others.where(manually_scheduled: true, status: %w[queued leased sending]).where(scheduled_at: day...day.advance(days: 1)).count
        used = others.where(started_at: day...day.advance(days: 1)).count
        if reserved + used >= @account.invite_limit(@account.invitations.queued.count + used)
          return render json: { error: "This day has reached your daily invite limit." }, status: :unprocessable_entity
        end
        @invitation.update!(scheduled_at: scheduled, manually_scheduled: true)
        LinkedinBridgeSchedule.call(@account)
        return render json: invitation_json(@invitation)
      end
      requested = attributes.require(:status)
      safe_retry = requested == "queued" && @invitation.status == "failed" && @invitation.started_at.nil?
      unless safe_retry || (%w[queued removed].include?(requested) && %w[queued removed leased].include?(@invitation.status))
        return render json: { error: "This invitation can no longer be changed." }, status: :conflict
      end
      @invitation.update!(status: requested, failure_code: nil, scheduled_at: nil, manually_scheduled: false, claim_digest: nil, lease_expires_at: nil)
      LinkedinBridgeSchedule.call(@account)
    end
    render json: invitation_json(@invitation)
  end

  def pairing
    render json: { pair_code: LinkedinBridgeRunner.issue_pair_code(@account), expires_in: 600 }
  end

  def disconnect
    @account.with_lock do
      was_connected = @account.connection_status != "disconnected"
      @account.update!(runner_token_digest: nil, runner_token_expires_at: nil, pair_code_digest: nil,
        pair_code_expires_at: nil, sending_enabled: false, connection_status: "disconnected")
      @account.events.create!(kind: "linkedin_disconnected") if was_connected
    end
    render json: { account: account_json }
  end

  def sending
    enabled = ActiveModel::Type::Boolean.new.cast(params.fetch(:enabled, false))
    @account.with_lock do
      if enabled && (@account.runner_transport != "session" || @account.connection_status != "connected" || @account.runner_token_digest.blank? || !@account.runner_token_expires_at&.future? || !@account.runner_last_seen_at || @account.runner_last_seen_at < 3.minutes.ago)
        return render json: { error: "Connect the no-tab LinkedIn extension first." }, status: :conflict
      end
      changed = @account.sending_enabled? != enabled
      @account.update!(sending_enabled: enabled)
      @account.events.create!(kind: enabled ? "sending_enabled" : "sending_paused") if changed
      LinkedinBridgeSchedule.call(@account, resume: true) if enabled
    end
    render json: { account: account_json }
  end

  def extension_download
    event = @account.events.create!(kind: "extension_download_clicked")
    head :ok
  end

  private

  def authenticate_bridge_user
    @bridge_user = dashboard_user
    render json: { error: "Sign in to continue." }, status: :unauthorized unless @bridge_user
  end

  def load_account
    response.headers["Cache-Control"] = "no-store"
    @account = LinkedinBridgeAccount.find_or_create_by!(user: @bridge_user) do |account|
      account.discovery_enabled = true
      requested_zone = request.headers["X-Bridge-Timezone"]
      account.timezone = requested_zone if requested_zone.present? && ActiveSupport::TimeZone[requested_zone]
    end
  end

  def account_json
    @account.as_json(only: %i[id x_username linkedin_name linkedin_profile_url connection_status sending_enabled runner_last_seen_at runner_transport timezone invite_rate daily_limit start_time end_time weekdays_only])
  end

  def invitation_json(invitation)
    invitation.as_json(only: %i[id linkedin_url linkedin_name x_username confidence discovered_on status scheduled_at started_at sent_at failure_code])
      .merge((@stored_images || {}).fetch(invitation.id, {}))
  end
end
