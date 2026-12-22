# 書類を見た記録(イベント。日時は viewed_at)。押印者が本人専用の URL で見たときと、機密の書類を開いたときに残す。#117
class Document::View < ApplicationRecord
  include EventRecord

  # 閲覧そのものが記録なので、操作履歴には重ねて残さない
  self.audited = false

  event_of :viewed_at, entry: :record!

  belongs_to :document
  belongs_to :person, optional: true
  belongs_to :viewer, class_name: "User", optional: true
  belongs_to :personal_link, optional: true

  def self.record!(document, person: nil, viewer: nil, personal_link: nil, at: Time.current)
    raise ArgumentError, "見た人(本人専用の URL か利用者)が要ります" if person.nil? && viewer.nil?

    create!(document:, person:, viewer:, personal_link:, viewed_at: at)
  end
end
