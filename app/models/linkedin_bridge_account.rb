class LinkedinBridgeAccount < ActiveRecord::Base
  belongs_to :user
  has_many :invitations, class_name: "LinkedinBridgeInvitation", dependent: :destroy
  has_many :followers, class_name: "LinkedinBridgeFollower", dependent: :destroy
  has_many :discovery_runs, class_name: "LinkedinBridgeDiscoveryRun", dependent: :destroy
  has_many :events, class_name: "LinkedinBridgeEvent", dependent: :destroy

  validates :user_id, uniqueness: true
  validates :invite_rate, inclusion: { in: %w[automatic custom] }
  validates :connection_status, inclusion: { in: %w[disconnected connected reconnect_required] }
  validates :daily_limit, numericality: { only_integer: true, in: 1..100 }
  validates :x_username, format: { with: /\A[A-Za-z0-9_]{1,15}\z/ }, allow_blank: true
  validates :start_time, :end_time, format: { with: /\A(?:[01]\d|2[0-3]):[0-5]\d\z/ }
  validate :valid_schedule

  def invite_limit(queue_size)
    return 0 if queue_size.zero?
    invite_rate == "automatic" ? (queue_size / 5.0).ceil : daily_limit
  end

  private

  def valid_schedule
    errors.add(:timezone, "is invalid") unless ActiveSupport::TimeZone[timezone]
    if start_time.present? && end_time.present? && end_time <= start_time
      errors.add(:end_time, "must be after start time")
    end
  end
end
