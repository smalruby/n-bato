# 年度を締めた(イベント。日時は closed_at、人が入れる締めた日は closed_on)。docs/adr/0043
# 締めたときのデータがその年度の正になり、次の年度の期首の残高を、この年度の期末の残高で作り直す。
# 締めた年度を解くのは FiscalPeriod::Reopening。解いたあとに締め直すと、もう 1 つ足す(前の記録は残る)。元に戻せない操作。
class FiscalPeriod::Closing < ApplicationRecord
  include EventRecord

  event_of :closed_at, entry: :close!

  belongs_to :fiscal_period
  belongs_to :closer, class_name: "User", optional: true
  has_one :reopening, class_name: "FiscalPeriod::Reopening", dependent: :restrict_with_error

  validates :closed_on, presence: true

  # いま効いている締め(解いていないもの)
  scope :active, -> { where.not(id: FiscalPeriod::Reopening.select(:closing_id)) }

  def audit_fiscal_year = fiscal_period&.year

  # 締める(作る入口)。手続きの手順と、会計(年度)の締め直しから呼ぶ。
  # 提出を記録したかは、画面が FiscalPeriod#close_blocked_reason で確かめる(手順を済みにするときと同じ)。
  def self.close!(period, by: Current.user, on: Date.current, at: Time.current)
    Audit.operation do
      transaction(requires_new: true) do
        period.reload # 二度押しで、もう一方が先に締めていないか
        raise ArgumentError, "#{period.label}はもう締めてあります" if period.closed?
        raise ArgumentError, "#{period.previous.label}を先に締めてください" if period.previous && !period.previous.closed?

        last_reopening = period.last_reopening
        closing = create!(fiscal_period: period, closer: by, closed_on: on, closed_at: at)
        period.reload
        period.rebuild_next_opening_balances!
        # 提出したあとに締めを解いて直したのなら、締めた年度を直したのと同じに、出し直しの印を付ける
        FiscalPeriod.changed_after_close!(period.year) if last_reopening && period.changed_since?(last_reopening.reopened_at)
        Audit.final!("#{period.label}を締め#{"直し" if last_reopening}た")
        closing
      end
    end
  end
end
