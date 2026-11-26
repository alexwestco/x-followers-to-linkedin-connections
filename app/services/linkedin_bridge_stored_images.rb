class LinkedinBridgeStoredImages
  def self.call(invitations)
    discovered = LinkedinBridgeFollower.where(linkedin_bridge_invitation_id: invitations.map(&:id)).index_by(&:linkedin_bridge_invitation_id)
    invitations.to_h do |invitation|
      follower = discovered[invitation.id]
      [invitation.id, {"x_image_url" => safe_url(follower&.profile&.fetch("image_url", nil)),
        "linkedin_image_url" => safe_url(follower&.linkedin_image_url)}]
    end
  end

  def self.safe_url(value)
    ProfileUrl.public_url(value) if value.is_a?(String) && value.start_with?("https://")
  end
end
