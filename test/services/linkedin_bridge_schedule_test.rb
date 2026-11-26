require "test_helper"

class LinkedinBridgeScheduleTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @account = LinkedinBridgeAccount.create!(user: create_test_user(email_address: "bridge-schedule@example.com"), timezone: "Asia/Nicosia")
    @now = Time.utc(2026, 11, 23, 8)
  end

  test "new accounts are disconnected and sending is paused" do
    assert_equal "disconnected", @account.connection_status
    assert_not @account.sending_enabled?
  end

  test "automatic rate includes boundaries and empty queues" do
    { 0 => 0, 1 => 1, 5 => 1, 6 => 2, 10 => 2, 11 => 3 }.each do |size, limit|
      assert_equal limit, @account.invite_limit(size)
    end
  end

  test "rate shrinks with the queue and sends are evenly spaced in the account timezone" do
    11.times { |i| create_invitation(i) }
    LinkedinBridgeSchedule.call(@account, now: @now)
    appointments = @account.invitations.order(:scheduled_at).map { |i| i.scheduled_at.in_time_zone(@account.timezone) }
    assert_equal [3, 2, 2, 1, 1, 1, 1], appointments.group_by(&:to_date).values.map(&:size)
    assert_equal %w[09:00 13:00 17:00], appointments.first(3).map { |time| time.strftime("%H:%M") }
    assert appointments.none? { |time| time.saturday? || time.sunday? }
    assert_equal Date.new(2026, 11, 24), appointments.first.to_date
  end

  test "removed or already sent invitations never enter a plan" do
    queued = create_invitation(1)
    removed = create_invitation(2, status: "removed")
    sent = create_invitation(3, status: "sent", sent_at: @now)
    LinkedinBridgeSchedule.call(@account, now: @now)
    assert queued.reload.scheduled_at
    assert_nil removed.reload.scheduled_at
    assert_nil sent.reload.scheduled_at
  end

  test "custom rate is honored" do
    @account.update!(invite_rate: "custom", daily_limit: 2)
    5.times { |i| create_invitation(i) }
    LinkedinBridgeSchedule.call(@account, now: @now)
    assert_equal [2, 2, 1], @account.invitations.order(:scheduled_at).group_by { |i| i.scheduled_at.in_time_zone(@account.timezone).to_date }.values.map(&:size)
  end

  test "URLs normalize and duplicate recipients are rejected" do
    first = @account.invitations.create!(linkedin_url: "https://linkedin.com/in/Test-Person/?trk=abc", discovered_on: Date.current)
    assert_equal "https://www.linkedin.com/in/test-person", first.linkedin_url
    duplicate = @account.invitations.new(linkedin_url: "https://www.linkedin.com/in/test-person/", discovered_on: Date.current)
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:linkedin_url], "has already been taken"
    invalid = @account.invitations.new(linkedin_url: "https://linkedin.com.evil.example/in/person", discovered_on: Date.current)
    assert_not invalid.valid?
  end

  test "invalid schedule values are rejected" do
    @account.assign_attributes(start_time: "25:00", end_time: "07:00", timezone: "Imaginary/City")
    assert_not @account.valid?
  end

  test "manual appointments survive replanning and reserve daily capacity" do
    fixed = create_invitation(20, manually_scheduled: true, scheduled_at: Time.utc(2026, 11, 24, 13))
    automatic = create_invitation(21)
    LinkedinBridgeSchedule.call(@account, now: @now)
    assert_equal Time.utc(2026, 11, 24, 13), fixed.reload.scheduled_at
    assert_equal Date.new(2026, 11, 25), automatic.reload.scheduled_at.in_time_zone(@account.timezone).to_date
  end

  private

  def create_invitation(index, **attributes)
    @account.invitations.create!({ linkedin_url: "https://www.linkedin.com/in/test-#{index}", discovered_on: Date.current }.merge(attributes))
  end
end
