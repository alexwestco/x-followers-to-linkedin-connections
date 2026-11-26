require "uri"

class LinkedinBridgeInvitation < ActiveRecord::Base
  STATUSES = %w[queued removed leased sending sent skipped failed uncertain].freeze
  belongs_to :linkedin_bridge_account
  has_many :discovered_followers, class_name: "LinkedinBridgeFollower", dependent: :nullify
  before_validation :normalize_recipient
  validates :linkedin_url, presence: true, uniqueness: { scope: :linkedin_bridge_account_id }
  validates :status, inclusion: { in: STATUSES }
  validates :confidence, numericality: { only_integer: true, in: 0..100 }, allow_nil: true
  validates :discovered_on, presence: true
  validates :linkedin_name, length: { maximum: 200 }
  validates :x_username, format: { with: /\A[A-Za-z0-9_]{1,15}\z/ }, allow_blank: true
  validate :valid_recipient
  scope :queued, -> { where(status: "queued") }

  private

  def normalize_recipient
    uri = URI.parse(linkedin_url.to_s.strip)
    if %w[linkedin.com www.linkedin.com].include?(uri.host&.downcase) && uri.path.match?(%r{\A/in/[A-Za-z0-9_%\-]+/?\z})
      self.linkedin_url = "https://www.linkedin.com#{uri.path.delete_suffix('/').downcase}"
    end
  rescue URI::InvalidURIError
    # Validation below reports malformed URLs without making network requests.
  end

  def valid_recipient
    unless linkedin_url.to_s.match?(%r{\Ahttps://www\.linkedin\.com/in/[a-z0-9_%\-]+\z})
      errors.add(:linkedin_url, "must be a LinkedIn profile URL")
    end
  end
end
