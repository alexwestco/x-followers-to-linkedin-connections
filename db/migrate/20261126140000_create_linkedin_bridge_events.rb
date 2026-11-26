class CreateLinkedinBridgeEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :linkedin_bridge_events do |t|
      t.references :linkedin_bridge_account, null: false, foreign_key: true
      t.string :kind, null: false
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end
    add_index :linkedin_bridge_events, [:linkedin_bridge_account_id, :kind, :created_at], name: "index_bridge_events_by_account_and_kind"
  end
end
