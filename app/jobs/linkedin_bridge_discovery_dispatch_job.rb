class LinkedinBridgeDiscoveryDispatchJob < ActiveJob::Base
  queue_as :background

  def perform
    return unless LinkedinBridgeDailyDiscovery.configured?
    LinkedinBridgeAccount.where(discovery_enabled: true).where.not(x_username: [nil, ""]).find_each do |account|
      LinkedinBridgeDailyDiscoveryJob.perform_later(account.id) if LinkedinBridgeDailyDiscovery.due?(account)
    end
  end
end
