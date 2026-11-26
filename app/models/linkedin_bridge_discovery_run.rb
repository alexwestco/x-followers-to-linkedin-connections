class LinkedinBridgeDiscoveryRun < ActiveRecord::Base
  belongs_to :linkedin_bridge_account
  validates :status, inclusion: { in: %w[pending running completed partial failed] }
end
