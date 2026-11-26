class AddManualLinkedinInvitationSchedule < ActiveRecord::Migration[8.1]
  def change
    add_column :linkedin_bridge_invitations, :manually_scheduled, :boolean, default: false, null: false
  end
end
