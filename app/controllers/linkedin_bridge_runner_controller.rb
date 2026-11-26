class LinkedinBridgeRunnerController < ApplicationController
  # This API never uses browser sessions. Every action uses a one-time pairing code or bearer token.
  skip_forgery_protection
  before_action :set_runner_headers
  before_action :authenticate_runner, except: %i[pair preflight]
  around_action :lock_authorized_account, except: %i[pair preflight]
  rate_limit to: 10, within: 5.minutes, only: :pair

  def preflight
    head :no_content
  end

  def pair
    unless params[:transport] == "session"
      return render json: { error: "Update the extension to the no-tab version." }, status: :conflict
    end
    result = LinkedinBridgeRunner.pair(code: params[:pair_code], profile_url: params[:profile_url], name: params[:name])
    result ? render(json: result) : render(json: { error: "Pairing code is invalid or expired." }, status: :unauthorized)
  end

  def heartbeat
    state = LinkedinBridgeRunner.new(@account).heartbeat(profile_url: params[:profile_url], state: params[:state], transport: params[:transport].to_s)
    render json: { state: state, sending_enabled: @account.sending_enabled? }
  end

  def work
    render json: { invitation: LinkedinBridgeRunner.new(@account).claim }
  end

  def start
    LinkedinBridgeRunner.new(@account).start(id: params[:id], token: params[:claim_token])
    render json: { started: true }
  rescue LinkedinBridgeRunner::Conflict
    render json: { error: "Invitation is no longer available." }, status: :conflict
  end

  def complete
    invitation = LinkedinBridgeRunner.new(@account).complete(id: params[:id], token: params[:claim_token], status: params[:status], failure_code: params[:failure_code])
    render json: { status: invitation.status }
  rescue LinkedinBridgeRunner::Conflict
    render json: { error: "Invitation state changed." }, status: :conflict
  end

  private

  def authenticate_runner
    token = request.headers["Authorization"].to_s.delete_prefix("Bearer ")
    @account = token.present? && LinkedinBridgeAccount.find_by(runner_token_digest: LinkedinBridgeRunner.digest(token))
    unless @account && @account.runner_token_expires_at&.future?
      render json: { error: "Reconnect the extension." }, status: :unauthorized
    end
  end

  def lock_authorized_account
    return unless @account
    digest = @account.runner_token_digest
    @account.with_lock do
      unless @account.runner_token_digest == digest && @account.runner_token_expires_at&.future?
        return render json: { error: "Reconnect the extension." }, status: :unauthorized
      end
      yield
    end
  end

  def set_runner_headers
    response.headers["Cache-Control"] = "no-store"
    origin = request.headers["Origin"].to_s
    if origin.match?(%r{\Achrome-extension://[a-p]{32}\z})
      response.headers["Access-Control-Allow-Origin"] = origin
      response.headers["Vary"] = "Origin"
      response.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type"
      response.headers["Access-Control-Allow-Methods"] = "POST, OPTIONS"
    end
  end
end
