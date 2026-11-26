class LinkedinBridgeEvent < ActiveRecord::Base
  KINDS = %w[extension_download_clicked x_username_added linkedin_connected linkedin_disconnected sending_enabled sending_paused].freeze
  belongs_to :linkedin_bridge_account
  validates :kind, inclusion: { in: KINDS }
end
