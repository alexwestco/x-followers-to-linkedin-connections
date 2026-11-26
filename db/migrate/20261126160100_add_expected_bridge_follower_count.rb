class AddExpectedBridgeFollowerCount < ActiveRecord::Migration[8.1]
  def change
    add_column :linkedin_bridge_discovery_runs, :expected_followers, :integer
  end
end
