# 年度の締めを解いた(イベント。日時は reopened_at)。どの締めを解いたかと理由を持つ。docs/adr/0043
# 締めの記録は消さない。解くと、手続きの手順「この年度を締める」は「締め直しが要る」に戻る(ProcedureStep#status)。元に戻せない操作。
class FiscalPeriod::Reopening < ApplicationRecord
  include EventRecord

  event_of :reopened_at, entry: :reopen!

  belongs_to :closing, class_name: "FiscalPeriod::Closing"
  belongs_to :reopener, class_name: "User", optional: true

  validates :reason, presence: true

  def audit_fiscal_year = closing&.fiscal_period&.year

  # 締めを解く(作る入口)。理由は必ず書く。新しい年度が締めてあると解けない。
  def self.reopen!(period, reason:, by:, at: Time.current)
    reason = reason.to_s.strip
    Audit.operation do
      transaction(requires_new: true) do
        period.reload
        raise ArgumentError, "理由を書いてください" if reason.empty?
        raise ArgumentError, "#{period.label}は締めていません" unless period.closed?
        raise ArgumentError, period.reopen_blocked_reason.message if period.reopen_blocked_reason

        reopening = create!(closing: period.closing, reopener: by, reason:, reopened_at: at)
        period.reload
        Audit.reason!(reason)
        Audit.final!("#{period.label}の締めを解いた")
        reopening
      end
    end
  end
end
