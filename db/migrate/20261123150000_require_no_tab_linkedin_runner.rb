class RequireNoTabLinkedinRunner < ActiveRecord::Migration[8.1]
  def change
    add_column :linkedin_bridge_accounts, :runner_transport, :string
    reversible do |direction|
      direction.up { execute "UPDATE linkedin_bridge_accounts SET sending_enabled = FALSE" }
    end
  end
end
