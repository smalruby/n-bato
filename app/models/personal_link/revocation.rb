# 本人専用の URL を止めた(イベント。日時は revoked_at)。docs/adr/0039
class PersonalLink::Revocation < ApplicationRecord
  include EventRecord

  event_of :revoked_at, entry: :revoke!

  belongs_to :personal_link
  belongs_to :revoker, class_name: "User", optional: true

  def self.revoke!(link, by:, at: Time.current)
    raise ArgumentError, "この URL はもう止めてあります" if link.revoked?

    transaction do
      revocation = create!(personal_link: link, revoker: by, revoked_at: at)
      Audit.final!("#{link.person.name}さんの本人専用の URL を止めた")
      revocation
    end
  end
end
