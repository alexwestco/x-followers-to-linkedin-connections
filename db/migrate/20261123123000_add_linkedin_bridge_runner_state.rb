class AddLinkedinBridgeRunnerState < ActiveRecord::Migration[8.1]
  def change
    change_table :linkedin_bridge_accounts do |t|
      t.string :linkedin_profile_url
      t.string :pair_code_digest
      t.datetime :pair_code_expires_at
      t.string :runner_token_digest
      t.datetime :runner_token_expires_at
      t.datetime :runner_last_seen_at
      t.datetime :next_dispatch_at
    end
    add_index :linkedin_bridge_accounts, :pair_code_digest, unique: true
    add_index :linkedin_bridge_accounts, :runner_token_digest, unique: true
    change_table :linkedin_bridge_invitations do |t|
      t.string :claim_digest
      t.datetime :lease_expires_at
    end
  end
end
