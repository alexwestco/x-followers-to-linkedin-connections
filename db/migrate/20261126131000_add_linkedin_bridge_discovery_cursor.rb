class AddLinkedinBridgeDiscoveryCursor < ActiveRecord::Migration[8.1]
  def change
    add_column :linkedin_bridge_accounts, :discovery_cursor, :text
    add_column :linkedin_bridge_accounts, :discovery_cursor_username, :string
  end
end
