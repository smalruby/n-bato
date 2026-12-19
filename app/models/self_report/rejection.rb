# 本人の届けを認めなかった(イベント。日時は rejected_at)。理由は必ず書く。docs/adr/0039
class SelfReport::Rejection < ApplicationRecord
  include EventRecord

  event_of :rejected_at, entry: :reject!

  belongs_to :self_report
  belongs_to :rejecter, class_name: "User", optional: true
  validates :reason, presence: true

  def self.reject!(report, reason:, by:, at: Time.current)
    reason = reason.to_s.strip
    raise ArgumentError, "認めない理由を書いてください" if reason.empty?
    raise ArgumentError, "届いた届けではありません" unless report.received?

    transaction do
      rejection = create!(self_report: report, rejecter: by, reason:, rejected_at: at)
      report.update!(status: "rejected")
      Audit.final!("#{report.person.name}さんの届けを認めないことにした")
      rejection
    end
  end
end
