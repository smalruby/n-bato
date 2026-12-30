# 年度の状態(デザインシステム「年度」)。
# 締めた・締めを解いたはイベント(FiscalPeriod::Closing・Reopening。docs/adr/0043)。いまの状態は、解いていない締めがあるかで決まる(列は持たない)。
# - 締めた(解いていない締めがある): 直すには理由を書く。
# - 締める前: ふつうに直せる。
# - 仮: 前の年度を締める前の次の年度。仕訳は入れられるが、期首の残高などは前の年度を締めると決まる。
class FiscalPeriod < ApplicationRecord
  has_many :closings, -> { order(:id) }, class_name: "FiscalPeriod::Closing", dependent: :restrict_with_error
  has_many :reopenings, through: :closings, source: :reopening
  # いま効いている締め(解いていないもの)。締めていなければ nil
  has_one :closing, -> { active }, class_name: "FiscalPeriod::Closing"
  validates :year, presence: true, uniqueness: true

  scope :ordered, -> { order(:year) }

  # 年度の記録を用意する。はじめて使うときは設立年度から今年度まで作る。
  # そのあとは、記録のある最後の年度より先は作らない(次の年度は「次の年度を始める」で作る)。
  # 古いデータを取り込んだときは、その年度までさかのぼって作る。
  def self.ensure!
    first = [Organization.first&.first_fiscal_year, JournalEntry.minimum(:fiscal_year), Account.minimum(:fiscal_year)].compact.min || FiscalYear.current.year
    existing = pluck(:year)
    last = existing.max || FiscalYear.current.year
    (first..last).each { |y| existing.include?(y) ? next : create!(year: y) }
    ordered.each(&:ensure_dataset!)
  end

  def self.latest = ordered.last
  def self.next_year = (maximum(:year) || FiscalYear.current.year - 1) + 1

  # 次の年度を始める(会計王の次年度更新と同じ)。前の年度のデータセットを写す。
  def self.start_next!(by: Current.user)
    transaction do
      prev = latest
      Audit.final!("#{next_year}年度を始めた")
      period = create!(year: next_year, note: "#{Date.current} に#{by&.name.presence || "人"}が始めた")
      period.ensure_dataset!
      Person.includes(:person_years).find_each do |person|
        source = prev && person.record_for(prev.year)
        person.person_years.create!(source.slice(*Person.year_attrs).merge("fiscal_year" => period.year)) if source
      end
      Organization.includes(:organization_years).find_each do |org|
        source = prev && org.at(prev.year)
        org.organization_years.create!(source.slice(*Organization.year_attrs).merge("fiscal_year" => period.year)) if source
      end
      period
    end
  end

  # 締められないときの理由(BlockedReason)。締められるなら nil。手続きの手順と、会計(年度)の締め直しで使う。
  # 一度締めた年度の締め直しでは、提出の記録を求めない(導入時に締めた古い年度には、提出の記録が無いため)。
  def close_blocked_reason
    unless reopened? || AnnualReport.find_by(fiscal_year: year)&.submitted_on
      return BlockedReason.new(title: "まだ締められません", reason: "年度を締めるのは、事業報告書等を所轄庁に提出したあとです。", what: "提出した日がまだ記録されていません",
        alternative: "代わりに: 先に「提出した日を記録する」の手順を済ませてください。")
    end
    return unless previous && !previous.closed?

    BlockedReason.new(title: "まだ締められません", reason: "年度は古い順に締めます。", what: "#{previous.label}をまだ締めていません",
      alternative: "代わりに: 先に#{previous.label}を締めてください。")
  end

  # 締めを解けないときの理由(BlockedReason)。解ける・締めていないなら nil。
  def reopen_blocked_reason
    return unless closed? && (nxt = self.class.for(year + 1))&.closed?

    BlockedReason.new(title: "この年度の締めは解けません", reason: "締めは新しい年度から解きます(次の年度の期首の残高が、この年度の締めから決まるため)。",
      what: "#{nxt.label}が締めてあります", alternative: "代わりに: 先に#{nxt.label}の締めを解いてください。")
  end

  # 会計王へ新規分を書き出せないときの理由(BlockedReason)。書き出せるなら nil。
  def siwake_export_blocked_reason
    return unless provisional?

    BlockedReason.new(title: "まだ書き出せません", reason: "会計王へ書き出せるのは、前の年度を締めたあとです(締める前の仕訳は仮のため)。",
      what: "#{previous.label}をまだ締めていません", alternative: "代わりに: 手続き「事業報告書等の提出」で#{previous.label}を締めてください。")
  end

  # 次の年度の期首の残高を、この年度の期末の残高で作り直す(締めたとき)
  def rebuild_next_opening_balances!
    return unless self.class.for(year + 1)

    closing = Ledger::Book.new.statement(year).closing_balances
    accounts = Account.in_year(year + 1).index_by(&:code)
    OpeningBalance.where(fiscal_year: year + 1).destroy_all
    closing.each do |account, amount|
      target = accounts[account.code] or next
      OpeningBalance.create!(fiscal_year: year + 1, account: target, amount:)
    end
  end

  # 締めた年度のデータを直したら、提出済みの事業報告に「再提出が要る」と印を付ける(決まりで付ける節目。docs/adr/0038)。
  # 印は直した操作とは別の操作にし、範囲も分ける(AnnualReport::AUTO_SCOPE。Todo.refresh_auto! と同じ)。
  # 同じ操作に入れると、別の範囲の直した操作を元に戻したときに、まだ残っている直しの分の印まで外れるため。
  # 残った印は害が無い(出し直すか、人が確かめて済ませる)。
  def self.changed_after_close!(years)
    Array(years).uniq.each do |y|
      next unless self.for(y)&.closed?

      report = AnnualReport.find_by(fiscal_year: y)
      next unless report&.submitted_on

      if report.resubmit_needed_on.nil? || (report.resubmitted_on && report.resubmitted_on >= report.resubmit_needed_on)
        Audit.separate_operation(scope: AnnualReport::AUTO_SCOPE, label: "決まりで、#{y}年度の事業報告に「出し直しが要る」を付けた") do
          AnnualReport::Milestone.record!(report, "resubmit_needed", on: Date.current, automatic: true)
        end
      end
    end
  end

  # 前の年度にあって、締めていない後の年度に無い科目・部門を写す(会計王から取り込んだ科目を後の年度でも使えるように)
  def self.propagate_datasets!
    ordered.each_cons(2) do |prev, period|
      next if period.closed?

      Account.copy_year!(prev.year, period.year)
      Department.copy_year!(prev.year, period.year)
    end
  end

  # 年度のデータセット(科目と部門)が無ければ、前の年度から写して作る
  def ensure_dataset!
    prev = self.class.where(year: ...year).maximum(:year)
    return unless prev

    Account.copy_year!(prev, year) unless Account.in_year(year).exists?
    Department.copy_year!(prev, year) unless Department.in_year(year).exists?
  end

  # 締めた年度の記録を足す・直すときに、理由を操作履歴に残す。締めた年度でなければ何もしない。理由が無ければ断る
  def self.require_reason!(year, reason, what)
    period = self.for(year)
    return unless period&.closed?
    raise ArgumentError, "#{period.label}は締めた年度です。#{what}理由を書いてください" if reason.to_s.strip.empty?

    Audit.reason!(reason.to_s.strip)
    changed_after_close!(year)
  end

  # その日付の年度。始めていない・締めた年度なら断る(返金・引き出しの記帳)
  def self.open_year_for!(date)
    year = FiscalYear.for(date).year
    period = self.for(year) or raise ArgumentError, "#{year}年度はまだ始めていません。日付を直してください"
    raise ArgumentError, "#{year}年度は締めた年度です。日付を直すか、年度の締めを解いてください" if period.closed?

    year
  end

  def self.for(year) = find_by(year:)
  def self.years = ordered.pluck(:year)

  def self.state_of(year)
    period = self.for(year)
    return :unknown unless period
    period.state
  end

  def closed? = closing.present?
  def closed_on = closing&.closed_on
  def last_reopening = reopenings.max_by(&:id)
  # 締めを解いたままか(締め直しが要る)
  def reopened? = !closed? && last_reopening.present?

  # その日時より後に、この年度の会計か、会員・役員・法人情報の記録が変わったか(締め直すときに、出し直しの印を付けるかを決める)
  FILED_RECORDS = %w[JournalEntry OpeningBalance Account Department PersonYear Membership OfficerTerm OrganizationYear].freeze
  def changed_since?(time)
    AuditChange.in_fiscal_year(year).where(auditable_type: FILED_RECORDS, created_at: time..).exists? ||
      JournalEntry::Cancellation.joins(:journal_entry).where(journal_entries: {fiscal_year: year}, cancelled_at: time..).exists?
  end

  def previous = self.class.for(year - 1)
  def provisional? = !closed? && previous.present? && !previous.closed?

  def state
    return :closed if closed?
    provisional? ? :provisional : :open
  end

  STATE_LABELS = {closed: "締めた", open: "締める前", provisional: "仮", unknown: ""}.freeze
  def state_label = STATE_LABELS[state]

  def fiscal_year = FiscalYear.new(year)
  def label = "#{year}年度(#{fiscal_year.wareki_label})"

  # 年度の色(5 色で巡回)。デザインシステムのトークン year-1〜5。
  def self.hue(year) = ((year - 2015) % 5) + 1
end
