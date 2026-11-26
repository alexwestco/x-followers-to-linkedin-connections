class CreateLinkedinBridgeDiscovery < ActiveRecord::Migration[8.1]
  def change
    create_table :linkedin_bridge_discovery_runs do |t|
      t.references :linkedin_bridge_account, null: false, foreign_key: true
      t.string :x_username, null: false
      t.date :checked_on, null: false
      t.string :status, null: false, default: "pending"
      t.string :claim_token
      t.datetime :claimed_at
      t.datetime :completed_at
      t.integer :attempts, null: false, default: 0
      t.integer :followers_found, null: false, default: 0
      t.integer :profiles_checked, null: false, default: 0
      t.integer :matches_found, null: false, default: 0
      t.decimal :cost_usd, precision: 12, scale: 6, null: false, default: 0
      t.string :error_code
      t.timestamps
    end
    add_index :linkedin_bridge_discovery_runs, [:linkedin_bridge_account_id, :x_username, :checked_on], unique: true, name: "index_bridge_discovery_per_day"

    create_table :linkedin_bridge_followers do |t|
      t.references :linkedin_bridge_account, null: false, foreign_key: true
      t.references :linkedin_bridge_invitation, foreign_key: true
      t.string :owner_x_username, null: false
      t.string :x_username, null: false
      t.jsonb :profile, null: false, default: {}
      t.string :status, null: false, default: "pending"
      t.date :discovered_on, null: false
      t.datetime :checked_at
      t.datetime :matched_at
      t.string :linkedin_url
      t.string :linkedin_name
      t.string :linkedin_image_url, limit: 2048
      t.integer :confidence
      t.jsonb :evidence, null: false, default: []
      t.timestamps
    end
    add_index :linkedin_bridge_followers, [:linkedin_bridge_account_id, :owner_x_username, :x_username], unique: true, name: "index_bridge_followers_unique_identity"
  end
end
