class LinkedinBridgeFollower < ActiveRecord::Base
  belongs_to :linkedin_bridge_account
  belongs_to :linkedin_bridge_invitation, optional: true
  validates :status, inclusion: { in: %w[pending matched review unmatched baseline] }
  validates :x_username, :owner_x_username, format: { with: /\A[a-z0-9_]{1,15}\z/ }
end
