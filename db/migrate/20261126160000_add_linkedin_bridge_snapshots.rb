class AddLinkedinBridgeSnapshots < ActiveRecord::Migration[8.1]
  def change
    add_column :linkedin_bridge_accounts, :discovery_enabled, :boolean, default: false, null: false
    add_column :linkedin_bridge_accounts, :follower_snapshot_ids, :jsonb, default: [], null: false
    add_column :linkedin_bridge_accounts, :snapshot_username, :string
    add_column :linkedin_bridge_accounts, :snapshot_completed_at, :datetime
    add_column :linkedin_bridge_discovery_runs, :snapshot_ids, :jsonb, default: [], null: false
    add_column :linkedin_bridge_discovery_runs, :candidate_profiles, :jsonb, default: {}, null: false
    add_column :linkedin_bridge_discovery_runs, :snapshot_cursor, :text
    add_column :linkedin_bridge_discovery_runs, :snapshot_complete, :boolean, default: false, null: false
    add_column :linkedin_bridge_discovery_runs, :baseline, :boolean, default: false, null: false
    add_column :linkedin_bridge_discovery_runs, :pages_checked, :integer, default: 0, null: false
  end
end
