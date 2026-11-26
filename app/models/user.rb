class User < ActiveRecord::Base
  has_one :linkedin_bridge_account, dependent: :destroy
  validates :email_address, presence: true, uniqueness: true
  def admin? = true
end
