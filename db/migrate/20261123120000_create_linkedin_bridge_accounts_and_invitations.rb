class CreateLinkedinBridgeAccountsAndInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :linkedin_bridge_accounts do |t|
      t.references :user, null: false, foreign_key: true, index: { unique: true }
      t.string :x_username
      t.string :linkedin_name
      t.string :connection_status, null: false, default: "disconnected"
      t.boolean :sending_enabled, null: false, default: false
      t.string :timezone, null: false, default: "UTC"
      t.string :invite_rate, null: false, default: "automatic"
      t.integer :daily_limit, null: false, default: 5
      t.string :start_time, null: false, default: "09:00"
      t.string :end_time, null: false, default: "17:00"
      t.boolean :weekdays_only, null: false, default: true
      t.timestamps
    end

    create_table :linkedin_bridge_invitations do |t|
      t.references :linkedin_bridge_account, null: false, foreign_key: true, index: { name: "index_bridge_invitations_on_account" }
      t.string :linkedin_url, null: false
      t.string :linkedin_name
      t.string :x_username
      t.integer :confidence
      t.date :discovered_on, null: false
      t.string :status, null: false, default: "queued"
      t.datetime :scheduled_at
      t.datetime :started_at
      t.datetime :sent_at
      t.string :failure_code
      t.timestamps
    end
    add_index :linkedin_bridge_invitations, [:linkedin_bridge_account_id, :linkedin_url], unique: true, name: "index_bridge_invites_unique_recipient"
    add_index :linkedin_bridge_invitations, [:status, :scheduled_at], name: "index_bridge_invites_due"
  end
end
