require "test_helper"

class LinkedinBridgeRunnerTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @now = Time.utc(2026, 11, 24, 10)
    @account = LinkedinBridgeAccount.create!(user: create_test_user(email_address: "runner@example.com"), runner_transport: "session", connection_status: "connected", sending_enabled: true, linkedin_profile_url: "https://www.linkedin.com/in/sender")
    @runner = LinkedinBridgeRunner.new(@account)
  end

  test "pairing codes expire, are single use, and tokens are stored only as digests" do
    code = LinkedinBridgeRunner.issue_pair_code(@account)
    assert_not_equal code, @account.reload.pair_code_digest
    result = LinkedinBridgeRunner.pair(code: code, profile_url: "https://linkedin.com/in/sender/", name: "Sender")
    assert result[:token]
    assert_not_equal result[:token], @account.reload.runner_token_digest
    assert_not @account.sending_enabled?
    assert_nil LinkedinBridgeRunner.pair(code: code, profile_url: "https://www.linkedin.com/in/sender", name: "Sender")
    expired = LinkedinBridgeRunner.issue_pair_code(@account)
    travel 11.minutes do
      assert_nil LinkedinBridgeRunner.pair(code: expired, profile_url: "https://www.linkedin.com/in/sender", name: "Sender")
    end
  end

  test "only one worker can claim an invitation" do
    invitation = create_due(1)
    lease = @runner.claim(now: @now)
    assert_equal invitation.id, lease[:id]
    assert_equal "leased", invitation.reload.status
    assert_nil @runner.claim(now: @now)
    assert_not_equal lease[:claim_token], invitation.claim_digest
  end

  test "cancelled or expired leases cannot send" do
    invitation = create_due(1)
    lease = @runner.claim(now: @now)
    invitation.update!(status: "removed", claim_digest: nil)
    assert_raises(LinkedinBridgeRunner::Conflict) { @runner.start(id: invitation.id, token: lease[:claim_token], now: @now) }
    invitation.update!(status: "queued")
    lease = @runner.claim(now: @now)
    assert_raises(LinkedinBridgeRunner::Conflict) { @runner.start(id: invitation.id, token: lease[:claim_token], now: @now + 4.minutes) }
  end

  test "confirmed sends are idempotent and count toward daily capacity" do
    invitation = create_due(1)
    lease = @runner.claim(now: @now)
    @runner.start(id: invitation.id, token: lease[:claim_token], now: @now)
    @runner.complete(id: invitation.id, token: lease[:claim_token], status: "sent", now: @now)
    assert_equal "sent", invitation.reload.status
    assert_equal @now, invitation.sent_at
    @runner.complete(id: invitation.id, token: lease[:claim_token], status: "sent", now: @now + 1.minute)
    assert_equal @now, invitation.reload.sent_at
    create_due(2)
    assert_nil @runner.claim(now: @now + 1.minute)
  end

  test "an unknown delivery result pauses sending and is never requeued" do
    invitation = create_due(1)
    lease = @runner.claim(now: @now)
    @runner.start(id: invitation.id, token: lease[:claim_token], now: @now)
    @runner.claim(now: @now + 4.minutes)
    assert_equal "uncertain", invitation.reload.status
    assert_not @account.reload.sending_enabled?
    assert_equal "delivery_unknown", invitation.failure_code
  end

  test "a result arriving after lease expiration can still resolve the uncertain send" do
    invitation = create_due(1)
    lease = @runner.claim(now: @now)
    @runner.start(id: invitation.id, token: lease[:claim_token], now: @now)
    @runner.claim(now: @now + 4.minutes)
    assert_raises(LinkedinBridgeRunner::Conflict) { @runner.complete(id: invitation.id, token: "wrong", status: "sent", now: @now + 5.minutes) }
    assert_nil @runner.claim(now: @now + 5.minutes)
    @runner.complete(id: invitation.id, token: lease[:claim_token], status: "sent", now: @now + 5.minutes)
    assert_equal "sent", invitation.reload.status
    assert_not @account.reload.sending_enabled?
  end

  test "missed invitations are spaced into future slots rather than fired on resume" do
    @account.update!(invite_rate: "custom", daily_limit: 3)
    3.times { |i| create_due(i, at: @now - 1.day) }
    assert_nil @runner.claim(now: @now)
    planned = @account.invitations.order(:scheduled_at).pluck(:scheduled_at)
    assert planned.first >= @now + 2.minutes
    assert planned.each_cons(2).all? { |a,b| b-a >= 1.hour }
  end

  test "identity changes and checkpoints pause the account" do
    assert_equal "reconnect_required", @runner.heartbeat(profile_url: "https://www.linkedin.com/in/someone-else", now: @now)
    assert_not @account.reload.sending_enabled?
    assert_nil @runner.claim(now: @now)
  end

  test "paused accounts and weekends never dispatch" do
    create_due(1)
    @account.update!(sending_enabled: false)
    assert_nil @runner.claim(now: @now)
    @account.update!(sending_enabled: true)
    assert_nil @runner.claim(now: Time.utc(2026, 11, 28, 10))
  end

  test "manual appointments can run at the explicitly selected weekend time" do
    weekend = Time.utc(2026, 11, 28, 20)
    invite = create_due(40, at: weekend)
    invite.update!(manually_scheduled: true)
    lease = @runner.claim(now: weekend)
    assert_equal invite.id, lease[:id]
    @runner.start(id: invite.id, token: lease[:claim_token], now: weekend)
    assert_equal "sending", invite.reload.status
  end

  test "missed manual appointments do not cause a catch up send" do
    invite = create_due(41, at: @now - 2.hours)
    invite.update!(manually_scheduled: true)
    assert_nil @runner.claim(now: @now)
    assert_not invite.reload.manually_scheduled?
    assert invite.scheduled_at > @now
  end

  private

  def create_due(index, at: @now - 30.seconds)
    @account.invitations.create!(linkedin_url: "https://www.linkedin.com/in/recipient-#{index}", discovered_on: @now.to_date, scheduled_at: at)
  end
end
