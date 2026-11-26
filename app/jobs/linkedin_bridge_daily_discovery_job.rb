class LinkedinBridgeDailyDiscoveryJob < ActiveJob::Base
  queue_as :background
  limits_concurrency to: 1, key: ->(account_id) { "bridge-discovery:#{account_id}" }, duration: 15.minutes

  def perform(account_id)
    LinkedinBridgeDailyDiscovery.call(account_id)
  end
end
